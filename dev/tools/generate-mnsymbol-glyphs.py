#!/usr/bin/env python3
"""Generate MnSymbol outline paths and TFM metrics for the used glyphs.

Reads documentation/tasks/MF1-mnsymbol-usage.json (the inventory of every
MnSymbol glyph drawn by main_v1.pdf) and the TeX Live MnSymbol OTF/TFM files,
and writes code/math/typesetting/mnsymbol-data.lisp:

  * *MNSYMBOL-GLYPH-PATHS*: (name advance (x0 y0 x1 y1) . "svg-path") in font
    units, upm 1000, one entry per used glyph at each 5/6/7/8/9/10 optical
    design.  Names are "mn<SIZE>-<FAMILY-LETTER>-<SLOT>-<GLYPH>".
  * *MNSYMBOL-METRICS*: ((FAMILY-LETTER . SIZE) ((SLOT W H D I) ...)) in
    scaled points, from the split MnSymbolA..S TFM files.

The TFM is the layout authority (including negative depths); the OTF is the
outline/ink source.  Do not substitute OTF hmtx for the TFM advance.

Run from the repository root:
    python3 dev/tools/generate-mnsymbol-glyphs.py
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import subprocess
import tempfile

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.ttLib import TTFont

ROOT = pathlib.Path(__file__).resolve().parents[2]
INVENTORY = ROOT / "documentation/tasks/MF1-mnsymbol-usage.json"
OUT = ROOT / "code/math/typesetting/mnsymbol-data.lisp"
OTF_DIR = pathlib.Path("/usr/share/texlive/texmf-dist/fonts/opentype/public/mnsymbol")
TFM_DIR = pathlib.Path("/usr/share/texlive/texmf-dist/fonts/tfm/public/mnsymbol")
SIZES = (5, 6, 7, 8, 9, 10)
DESIGN_SP = {10: 655360, 9: 589824, 8: 524288, 7: 458752,
             6: 393216, 5: 327680}


def tfm_metrics(tfm_path: pathlib.Path):
    """{slot: (advance height depth italic)} in em units from tftopl."""
    fd, temp_name = tempfile.mkstemp(suffix=".pl")
    os.close(fd)
    try:
        subprocess.run(["tftopl", str(tfm_path), temp_name], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        text = pathlib.Path(temp_name).read_text(encoding="utf-8",
                                                 errors="replace")
    finally:
        try:
            os.unlink(temp_name)
        except OSError:
            pass
    result = {}
    for chunk in text.split("(CHARACTER")[1:]:
        match = re.match(r"\s+(?:C\s+(\S)|O\s+([0-7]+)|D\s+(\d+))", chunk)
        if not match:
            continue
        ascii_char, octal, decimal = match.groups()
        code = (ord(ascii_char) if ascii_char is not None else
                int(octal, 8) if octal is not None else int(decimal))
        values = {}
        for key in ("CHARWD", "CHARHT", "CHARDP", "CHARIC"):
            found = re.search(key + r"\s+R\s+(-?[0-9.]+)", chunk)
            values[key] = float(found.group(1)) if found else 0.0
        result[code] = (values["CHARWD"], values["CHARHT"],
                        values["CHARDP"], values["CHARIC"])
    return result


def family_letter(family: str) -> str:
    # MnSymbolA -> A ... MnSymbolS -> S
    return family[-1]


def path_name(size: int, family: str, slot: int, glyph: str) -> str:
    return f"mn{size}-{family_letter(family)}-{slot}-{glyph}"


def otf_metrics(font: TTFont, glyph: str):
    glyph_set = font.getGlyphSet()
    if glyph not in glyph_set:
        return None
    g = glyph_set[glyph]
    pen = SVGPathPen(glyph_set, ntos=lambda v: format(v, "g"))
    g.draw(pen)
    bounds = BoundsPen(glyph_set)
    g.draw(bounds)
    if bounds.bounds is None:
        return None
    x0, y0, x1, y1 = bounds.bounds
    return (round(g.width),
            (round(x0), round(y0), round(x1), round(y1)),
            pen.getCommands())


def main():
    inventory = json.loads(INVENTORY.read_text(encoding="utf-8"))
    glyphs = inventory["glyphs"]
    families = sorted({g["family"] for g in glyphs})
    family_slots = {
        family: sorted({g["slot"] for g in glyphs if g["family"] == family})
        for family in families
    }

    # TFM metrics for every used family/slot at every 5..10 optical design.
    metrics = {}
    for family in families:
        for size in SIZES:
            tfm = TFM_DIR / f"{family}{size}.tfm"
            if not tfm.exists():
                print(f"warning: missing TFM {tfm}")
                continue
            all_metrics = tfm_metrics(tfm)
            entries = []
            missing = []
            for slot in family_slots[family]:
                values = all_metrics.get(slot)
                if values is None:
                    missing.append(slot)
                    continue
                adv, ht, dp, ic = values
                scale = DESIGN_SP[size]
                entries.append((slot,
                                round(adv * scale),
                                round(ht * scale),
                                round(dp * scale),
                                round(ic * scale)))
            metrics[(family, size)] = entries
            if missing:
                print(f"warning: {family}{size} missing TFM slots {missing}")

    # OTF outlines for every used glyph at every 5..10 optical design.
    fonts = {size: TTFont(OTF_DIR / f"MnSymbol{size}.otf") for size in SIZES}
    paths = []
    missing_paths = []
    for glyph_entry in glyphs:
        family = glyph_entry["family"]
        slot = glyph_entry["slot"]
        glyph = glyph_entry["glyph"]
        for size in SIZES:
            got = otf_metrics(fonts[size], glyph)
            if got is None:
                missing_paths.append((size, family, slot, glyph))
                continue
            adv, bbox, d = got
            paths.append((path_name(size, family, slot, glyph), adv,
                          bbox, d))
    if missing_paths:
        print(f"warning: {len(missing_paths)} missing OTF glyphs:")
        for item in missing_paths[:20]:
            print("  ", item)

    # Verify generated data against the inventory's recorded metrics for the
    # sizes where the PDF actually drew each glyph.
    problems = 0
    for glyph_entry in glyphs:
        family = glyph_entry["family"]
        slot = glyph_entry["slot"]
        glyph = glyph_entry["glyph"]
        for size_text, size_info in glyph_entry["sizes"].items():
            size = int(size_text)
            tfm = metrics.get((family, size))
            row = next((r for r in (tfm or []) if r[0] == slot), None)
            tfm_json = size_info.get("tfm")
            if tfm_json and row:
                scale = DESIGN_SP[size]
                expected = (
                    round(tfm_json["advance"] * scale),
                    round(tfm_json["height"] * scale),
                    round(tfm_json["depth"] * scale),
                    round(tfm_json["italic"] * scale),
                )
                if expected != row[1:]:
                    problems += 1
                    if problems <= 10:
                        print(f"warning: TFM mismatch {family} {size} {glyph}: "
                              f"{row[1:]} vs {expected}")
            otf_json = size_info.get("otf")
            got = otf_metrics(fonts[size], glyph)
            if otf_json and got:
                adv = round(otf_json["advance"])
                bbox = tuple(round(v) for v in otf_json["bbox"])
                if (adv, bbox) != (got[0], got[1]):
                    problems += 1
                    if problems <= 10:
                        print(f"warning: OTF mismatch {family} {size} {glyph}: "
                              f"{(got[0], got[1])} vs {(adv, bbox)}")

    # Write the generated Lisp data file.
    paths.sort(key=lambda item: item[0])
    with OUT.open("w", encoding="utf-8") as out:
        out.write(";;;; mnsymbol-data.lisp — generated by dev/tools/generate-mnsymbol-glyphs.py\n")
        out.write(";;;; MnSymbol outline paths and TFM metrics for the glyphs used by\n")
        out.write(";;;; main_v1.pdf, at the 5-10pt optical designs (upm 1000, y up).\n")
        out.write(";;;; Do not edit by hand.\n\n")
        out.write("(in-package :eikonal.math.typesetting)\n\n")
        out.write("(defun mnsymbol-family-letter (family)\n")
        out.write("  (let ((name (string family)))\n")
        out.write("    (subseq name (1- (length name)))))\n\n")
        out.write("(defun mnsymbol-path-name (size family slot glyph)\n")
        out.write("  (format nil \"mn~a-~a-~a-~a\" size (mnsymbol-family-letter family)\n")
        out.write("          slot glyph))\n\n")
        out.write("(defparameter *mnsymbol-glyph-paths*\n  '(\n")
        for name, adv, (x0, y0, x1, y1), d in paths:
            out.write('    ("%s" %d (%d %d %d %d) . "%s")\n'
                      % (name, adv, x0, y0, x1, y1, d))
        out.write("    ))\n\n")
        out.write("(defparameter *mnsymbol-glyph-path-table*\n")
        out.write("  (let ((table (make-hash-table :test #'equal)))\n")
        out.write("    (dolist (entry *mnsymbol-glyph-paths* table)\n")
        out.write("      (setf (gethash (first entry) table) entry))))\n\n")
        out.write("(defparameter *mnsymbol-metrics*\n  '(\n")
        for family in families:
            for size in SIZES:
                if (family, size) not in metrics:
                    continue
                out.write('    (("%s" . %d)\n' % (family_letter(family), size))
                out.write("     (")
                line = "     "
                for (slot, w, h, d, i) in metrics[(family, size)]:
                    piece = " (%d %d %d %d %d)" % (slot, w, h, d, i)
                    if len(line) + len(piece) > 100 and line.strip():
                        out.write(line + "\n")
                        line = "      "
                    line += piece
                out.write(line + "))\n")
        out.write("    ))\n\n")
        out.write("(defparameter *mnsymbol-metrics-table*\n")
        out.write("  (let ((table (make-hash-table :test #'equal)))\n")
        out.write("    (dolist (entry *mnsymbol-metrics* table)\n")
        out.write("      (setf (gethash (first entry) table) (second entry)))))\n")

    print(f"wrote {OUT.relative_to(ROOT)}")
    print(f"  {len(paths)} outline paths, {sum(len(v) for v in metrics.values())} metric rows")
    print(f"  verification mismatches: {problems}")


if __name__ == "__main__":
    main()
