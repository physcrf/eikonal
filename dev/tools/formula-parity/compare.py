#!/usr/bin/env python3
"""Compare the editor's formula drawing with pdflatex, one formula at a time.

1. dev/tools/formula-parity/export-formulas.lisp writes output/eikonal/<name>.svg
   through the same DRAW-TEX-BOX path the panel uses.
2. This script compiles the same formula with pdflatex at 26pt and rasterizes
   both at 600 dpi.
3. Width/height are normalized by the plain "x" width (optical size differs
   between CM10 scaled and lmroman17), then the masks are compared by IoU.

Usage (from the eikonal checkout):
    sbcl --non-interactive --load dev/tools/formula-parity/export-formulas.lisp
    python3 dev/tools/formula-parity/compare.py
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

try:
    from PIL import Image
    import numpy as np
except ImportError:  # pragma: no cover
    sys.exit("需要 Pillow 与 numpy")

HERE = Path(__file__).resolve().parent
EIKON = HERE / "output" / "eikonal"
WORK = HERE / "output" / "work"
DPI = 600
PT = 72.0 / DPI

FORMULAS = {
    "x": r"x",
    "x2": r"x^2",
    "x_2": r"x_2",
    "frac": r"\frac{1}{2}",
    "sqrt": r"\sqrt{x}",
    "fracsqrt": r"\frac{\sqrt{x}}{2}",
    "nested": r"x^{y^2}",
    "int": r"\int_0^1",
    "sum": r"\sum_{k}^{n}",
    "parenfrac": r"\left(\frac{a}{b}\right)",
    "hat": r"\hat{x}",
    "prime": r"f'",
    "greek": r"\alpha+\beta=\gamma",
    "rel": r"a \leq b",
    "sin": r"\sin x",
    "matrix": r"\begin{pmatrix}1&2\\3&4\end{pmatrix}",
    "intfrac": r"\int_0^1 \frac{x}{2}\mathrm{d}x",
}


def run(cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, check=True, capture_output=True)


def tex_png(name, formula):
    WORK.mkdir(parents=True, exist_ok=True)
    tex = WORK / f"{name}.tex"
    tex.write_text(
        r"""\documentclass{article}
\usepackage{amsmath,amssymb}
\pagestyle{empty}
\DeclareMathSizes{26}{26}{18}{12}
\begin{document}
\fontsize{26}{30}\selectfont
\noindent$\displaystyle """ + formula + r"""$
\end{document}
""",
        encoding="utf-8",
    )
    run(["pdflatex", "-interaction=nonstopmode", "-halt-on-error", f"{name}.tex"], cwd=WORK)
    run(["pdftoppm", "-png", "-r", str(DPI), "-singlefile", f"{name}.pdf", name], cwd=WORK)
    return WORK / f"{name}.png"


def eikon_png(name):
    run(["rsvg-convert", "-f", "pdf", "-o", str(WORK / f"{name}-eikon.pdf"),
         str(EIKON / f"{name}.svg")], cwd=WORK)
    run(["pdftoppm", "-png", "-r", str(DPI), "-singlefile",
         f"{name}-eikon.pdf", f"{name}-eikon"], cwd=WORK)
    return WORK / f"{name}-eikon.png"


def bbox(path):
    a = np.asarray(Image.open(path).convert("L")) < 170
    cols = np.where(a.any(axis=0))[0]
    rows = np.where(a.any(axis=1))[0]
    if not len(cols):
        return None
    return (int(cols[0]), int(rows[0]), int(cols[-1]) + 1, int(rows[-1]) + 1)


def crop(path, box):
    return Image.open(path).convert("L").crop(box)


def iou(a, b, max_shift=20):
    total = a.sum() + b.sum()
    best, best_shift = 0.0, (0, 0)
    for dy in range(-max_shift, max_shift + 1):
        for dx in range(-max_shift, max_shift + 1):
            ay, by = max(0, dy), max(0, -dy)
            ax, bx = max(0, dx), max(0, -dx)
            h = min(a.shape[0] - ay, b.shape[0] - by)
            w = min(a.shape[1] - ax, b.shape[1] - bx)
            if h <= 0 or w <= 0:
                continue
            sa, sb = a[ay:ay + h, ax:ax + w], b[by:by + h, bx:bx + w]
            inter = np.logical_and(sa, sb).sum()
            union = total - inter
            if union and inter / union > best:
                best, best_shift = inter / union, (dx, dy)
    return best, best_shift


def main():
    for tool in ("pdflatex", "pdftoppm", "rsvg-convert"):
        if not shutil.which(tool):
            sys.exit(f"缺少 {tool}")
    if not EIKON.exists():
        sys.exit(f"先跑 export-formulas.lisp（没有 {EIKON}）")
    rows = []
    for name, formula in FORMULAS.items():
        try:
            tp, ep = tex_png(name, formula), eikon_png(name)
        except subprocess.CalledProcessError as error:
            print(f"{name:12s} FAILED {error}")
            continue
        tb, eb = bbox(tp), bbox(ep)
        if not tb or not eb:
            print(f"{name:12s} no ink")
            continue
        rows.append({"name": name, "tp": tp, "ep": ep, "tb": tb, "eb": eb,
                     "tw": (tb[2] - tb[0]) * PT, "th": (tb[3] - tb[1]) * PT,
                     "ew": (eb[2] - eb[0]) * PT, "eh": (eb[3] - eb[1]) * PT})
    base = next(row for row in rows if row["name"] == "x")
    scale = base["tw"] / base["ew"]
    print(f"scale eikonal->latex (x width) = {scale:.4f}")
    print(f"{'formula':12s} {'w_rel':>7s} {'h_rel':>7s} {'IoU':>6s} {'shift':>8s}")
    report = []
    for row in rows:
        wrel = row["ew"] * scale / row["tw"]
        hrel = row["eh"] * scale / row["th"]
        e = crop(row["ep"], row["eb"])
        t = crop(row["tp"], row["tb"])
        e = e.resize((max(1, round(e.width * scale)), max(1, round(e.height * scale))),
                     Image.LANCZOS)
        a, b = np.asarray(e) < 170, np.asarray(t) < 170
        aa = np.zeros((max(a.shape[0], b.shape[0]), max(a.shape[1], b.shape[1])), bool)
        bb = np.zeros_like(aa)
        aa[:a.shape[0], :a.shape[1]] = a
        bb[:b.shape[0], :b.shape[1]] = b
        score, (dx, dy) = iou(aa, bb)
        print(f"{row['name']:12s} {wrel:7.3f} {hrel:7.3f} {score:6.3f} {dx:3d},{dy:<3d}")
        report.append({"name": row["name"], "width_ratio": round(wrel, 4),
                       "height_ratio": round(hrel, 4), "iou": round(score, 4),
                       "shift": [dx, dy]})
    (HERE / "output" / "report.json").write_text(
        json.dumps({"scale": scale, "formulas": report}, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
