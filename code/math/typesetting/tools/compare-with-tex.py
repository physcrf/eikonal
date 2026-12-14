#!/usr/bin/env python3
"""compare-with-tex.py — rasterize our SVG and a real TeX rendering of the
same formula, then compare the ink masks.

For each formula we
  1. compile a plain-TeX page containing $\\displaystyle <formula>$,
  2. rasterize our examples/output/<name>.svg via rsvg,
  3. rasterize both with pdftoppm at the same DPI,
  4. crop to the ink bounding box and report the size ratio and IoU.

Requirements: pdftex, rsvg-convert, pdftoppm (poppler), Pillow.
Run from the repository root:  python3 tools/compare-with-tex.py
"""
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "examples", "output")
FONTS_CONF = os.path.join(ROOT, "tools", "fonts.conf")
DPI = 600

# name -> display-math source (plain TeX)
FORMULAS = {
    "char-x": r"x",
    "superscript": r"x^2",
    "subscript": r"x_2",
    "both-scripts": r"x^2_1",
    "fraction": r"{1\over2}",
    "radical": r"\sqrt{x}",
    "frac-sqrt": r"{\sqrt{x}\over2}",
    "nested-superscript": r"x^{y^2}",
    "overline": r"\overline{x}",
    "accent": r"\tilde{x}",
    "delimited": r"(x)",
    "binomial": r"{n\choose k}",
    "spacing-ord-bin-ord": r"a-b",
}


def run(cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True, **kw)


def tex_png(formula, workdir, tag):
    tex = os.path.join(workdir, tag + ".tex")
    with open(tex, "w") as f:
        f.write(
            "\\nopagenumbers\n\\hsize=200pt\n"
            "\\centerline{$\\displaystyle " + formula + "$}\n\\bye\n"
        )
    run(["pdftex", "-interaction=nonstopmode", "-halt-on-error", tag + ".tex"],
        cwd=workdir)
    run(["pdftoppm", "-png", "-r", str(DPI), "-f", "1", "-l", "1",
         tag + ".pdf", tag], cwd=workdir)
    return os.path.join(workdir, tag + "-1.png")


def svg_pdf_png(name, workdir, tag):
    svg = os.path.join(OUT, name + ".svg")
    env = dict(os.environ, FONTCONFIG_FILE=FONTS_CONF)
    run(["rsvg-convert", "-f", "pdf", "-o",
         os.path.join(workdir, tag + ".pdf"), svg], env=env)
    run(["pdftoppm", "-png", "-r", str(DPI), "-f", "1", "-l", "1",
         tag + ".pdf", tag], cwd=workdir)
    return os.path.join(workdir, tag + "-1.png")


def ink_mask(path):
    im = Image.open(path).convert("L")
    w, h = im.size
    a = np.asarray(im) < 160
    cols = np.where(a.any(axis=0))[0]
    rows = np.where(a.any(axis=1))[0]
    if len(cols) == 0:
        return None, None
    x0, x1 = int(cols[0]), int(cols[-1]) + 1
    y0, y1 = int(rows[0]), int(rows[-1]) + 1
    return a[y0:y1, x0:x1], (x0, y0, x1, y1)


def pad_to(a, shape):
    out = np.zeros(shape, dtype=bool)
    out[: a.shape[0], : a.shape[1]] = a
    return out


def iou_aligned(a, b, max_shift=25):
    """Best IoU over small relative translations, at native scale.

    Both masks keep their own pixel scale (same DPI), so this compares real
    geometry. The search is two-sided so a systematic offset in either
    direction is found.
    """
    total = a.sum() + b.sum()
    best, bestdxy = 0.0, (0, 0)
    for dy in range(-max_shift, max_shift + 1):
        for dx in range(-max_shift, max_shift + 1):
            ay, by = max(0, dy), max(0, -dy)
            ax, bx = max(0, dx), max(0, -dx)
            h = min(a.shape[0] - ay, b.shape[0] - by)
            w = min(a.shape[1] - ax, b.shape[1] - bx)
            if h <= 0 or w <= 0:
                continue
            sa = a[ay:ay + h, ax:ax + w]
            sb = b[by:by + h, bx:bx + w]
            inter = int(np.logical_and(sa, sb).sum())
            union = total - inter
            if union and inter / union > best:
                best, bestdxy = inter / union, (dx, dy)
    return best, bestdxy


def main():
    if not shutil.which("pdftex") or not shutil.which("rsvg-convert") \
            or not shutil.which("pdftoppm"):
        sys.exit("need pdftex, rsvg-convert and pdftoppm on PATH")
    print(f"{'formula':22s} {'w_tex(pt)':>9s} {'w_our(pt)':>9s} "
          f"{'h_tex(pt)':>9s} {'h_our(pt)':>9s} {'IoU':>6s} {'dx,dy':>7s}")
    with tempfile.TemporaryDirectory() as wd:
        for name, formula in FORMULAS.items():
            try:
                tp = tex_png(formula, wd, "tex_" + name)
                op = svg_pdf_png(name, wd, "our_" + name)
            except subprocess.CalledProcessError as e:
                print(f"{name:22s}  FAILED: {e}")
                continue
            t, tbox = ink_mask(tp)
            o, obox = ink_mask(op)
            if t is None or o is None:
                print(f"{name:22s}  no ink")
                continue
            th, tw = t.shape
            oh, ow = o.shape
            score, (dx, dy) = iou_aligned(o, t)
            pt = 72.0 / DPI
            print(f"{name:22s} {tw*pt:9.2f} {ow*pt:9.2f} "
                  f"{th*pt:9.2f} {oh*pt:9.2f} {score:6.3f} {dx:3d},{dy:<3d}")


if __name__ == "__main__":
    main()
