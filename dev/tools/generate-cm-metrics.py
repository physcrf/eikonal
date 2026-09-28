#!/usr/bin/env python3
"""Generate the Computer Modern char metrics the typesetting engine lacks.

``typesetting`` carries real cmr/cmmi/cmsy/cmex metrics, but only for the glyphs
its own tests use: its cmsy10 table has codes 0-18, 49, 112 and 126, so most of
the symbols a formula needs (<= is cmsy 20, in is cmsy 50, -> is cmsy 33, ...)
have no metrics and the engine silently typesets nothing for them.

The metrics come from the real TFMs, through tftopl, so nothing here is guessed:

    CHARWD R 0.777781  ->  round(0.777781 * design-size-in-sp)

with the design sizes plain TeX uses (10pt = 655360sp, 7pt = 458752sp,
5pt = 327680sp).  That is exactly the convention of the engine's own tables
(cmr7 char 0: 0.706353 * 458752 = 324040, which is what mock-font.lisp says).

Usage:  python3 generate-cm-metrics.py --out ../eikonal/code/extensions/math/cm-metrics.lisp
"""

import argparse
import os
import re
import subprocess
import sys
import tempfile

# (font name, size code, TFM, design size in sp) -> font vector slot
# slot = family + 4 * size-code, with cmr 0, cmmi 1, cmsy 2, cmex 3.
FONTS = [
    ("cmr", 0, "cmr10", 655360),
    ("cmmi", 0, "cmmi10", 655360),
    ("cmsy", 0, "cmsy10", 655360),
    ("cmex", 0, "cmex10", 655360),
    ("cmr", 1, "cmr7", 458752),
    ("cmmi", 1, "cmmi7", 458752),
    ("cmsy", 1, "cmsy7", 458752),
    ("cmex", 1, "cmex10", 655360),      # plain TeX: scriptfont3 = textfont3
    ("cmr", 2, "cmr5", 327680),
    ("cmmi", 2, "cmmi5", 327680),
    ("cmsy", 2, "cmsy5", 327680),
    ("cmex", 2, "cmex10", 655360),
]

FAMILY = {"cmr": 0, "cmmi": 1, "cmsy": 2, "cmex": 3}


def to_pl(tfm):
    path = subprocess.run(["kpsewhich", tfm + ".tfm"], check=True,
                          capture_output=True, text=True).stdout.strip()
    handle, name = tempfile.mkstemp(suffix=".pl")
    os.close(handle)
    try:
        subprocess.run(["tftopl", path, name], check=True)
        return open(name, encoding="utf-8", errors="replace").read()
    finally:
        os.unlink(name)


def parse_characters(pl):
    """-> [(code, width, height, depth, italic, next_larger, ext_parts)] in pl
    units (reals); next_larger and ext_parts are None where the char has none.

    tftopl writes a character code as an ascii `C x', an octal `O nn' or a
    decimal `D nn', and does the same for every character code *inside* a
    character -- NEXTLARGER O 150 is octal 150 = 104, not 150.  Reading those as
    decimal walks the variant chain into codes that do not exist."""
    characters = []
    for chunk in pl.split("(CHARACTER")[1:]:
        code_match = re.match(r"\s+(?:C\s+(\S)|O\s+([0-7]+)|D\s+(\d+))", chunk)
        if not code_match:
            continue
        ascii_char, octal, decimal = code_match.groups()
        if ascii_char is not None:
            code = ord(ascii_char)
        elif octal is not None:
            code = int(octal, 8)
        else:
            code = int(decimal)
        values = {}
        for key in ("CHARWD", "CHARHT", "CHARDP", "CHARIC"):
            match = re.search(key + r"\s+R\s+(-?[0-9.]+)", chunk)
            values[key] = float(match.group(1)) if match else 0.0
        next_larger = re.search(r"NEXTLARGER\s+O\s+([0-7]+)", chunk)
        parts = []
        for key in ("TOP", "MID", "BOT", "REP"):
            match = re.search(key + r"\s+O\s+([0-7]+)", chunk)
            parts.append(int(match.group(1), 8) if match else 0)
        extensible = "(VARCHAR" in chunk and any(parts)
        characters.append((code, values["CHARWD"], values["CHARHT"],
                           values["CHARDP"], values["CHARIC"],
                           int(next_larger.group(1), 8) if next_larger else None,
                           tuple(parts) if extensible else None))
    return characters


def build():
    slots = {}
    for name, size_code, tfm, design in FONTS:
        slot = FAMILY[name] + 4 * size_code
        characters = parse_characters(to_pl(tfm))
        entries = [(code, round(width * design), round(height * design),
                    round(depth * design), round(italic * design))
                   for code, width, height, depth, italic, _, _ in characters]
        slots.setdefault(slot, {"name": name, "tfm": tfm, "design": design,
                                "entries": [], "larger": [], "extensible": []})
        slots[slot]["entries"].extend(entries)
        slots[slot]["larger"].extend(
            [(code, next_larger) for code, _, _, _, _, next_larger, _ in characters
             if next_larger is not None and next_larger != 0])
        slots[slot]["extensible"].extend(
            [(code, parts) for code, _, _, _, _, _, parts in characters
             if parts is not None])
    return slots


def emit(slots, out):
    out.write(";;;; cm-metrics.lisp -- GENERATED, do not edit by hand.\n")
    out.write(";;;;\n")
    out.write(";;;; Real Computer Modern char metrics, per font-vector slot\n")
    out.write(";;;; (slot = family + 4*size-code; family 0=cmr 1=cmmi 2=cmsy 3=cmex).\n")
    out.write(";;;;\n")
    out.write(";;;; Generated by eikonal/dev/tools/generate-cm-metrics.py from the\n")
    out.write(";;;; real TFMs through tftopl (round(R * design-size), the same\n")
    out.write(";;;; convention as typesetting's own tables).  INSTALL-CM-METRICS adds\n")
    out.write(";;;; only the codes the engine does not already have, so the engine's\n")
    out.write(";;;; data still wins wherever it exists.\n")
    out.write(";;;;\n")
    out.write(";;;; (code width height depth italic), all in scaled points.\n")
    out.write(";;;;\n")
    out.write(";;;; Two more tables carry the rest of a character's TFM entry, since\n")
    out.write(";;;; the engine needs it to *pick* a character: *CM-LARGER-VARIANTS*\n")
    out.write(";;;; (the NEXTLARGER chain -- one design of a delimiter at several\n")
    out.write(";;;; sizes) and *CM-EXTENSIBLE* (the pieces an extensible delimiter is\n")
    out.write(";;;; assembled from).  Both are (slot -> entries), like *CM-METRICS*.\n\n")
    out.write("(cl:in-package #:eikonal.math)\n\n")
    out.write("(defparameter *cm-metrics*\n  '(\n")
    for slot in sorted(slots):
        info = slots[slot]
        out.write('    ;; slot %d: %s (%s, design size %d sp)\n'
                  % (slot, info["name"], info["tfm"], info["design"]))
        out.write("    (%d\n" % slot)
        entries = sorted(info["entries"])
        for index, (code, width, height, depth, italic) in enumerate(entries):
            out.write("     (%d %d %d %d %d)%s\n"
                      % (code, width, height, depth, italic,
                         ")" if index == len(entries) - 1 else ""))
    out.write("    ))\n\n")
    emit_variants(out, slots)


def emit_wrapped(out, slot, items, width=78):
    """`    (<slot> item item ...)', wrapped at WIDTH with the items hanging
    under the slot number."""
    head = "    (%d" % slot
    line = head
    for item in items:
        piece = " " + item
        if len(line) + len(piece) + 1 > width and line != head:
            out.write(line + "\n")
            line = "       "
        line += piece
    out.write(line + ")\n")


def emit_variants(out, slots):
    out.write("(defparameter *cm-larger-variants*\n")
    out.write("  ;; slot -> (code . the next larger design of the same glyph).\n")
    out.write("  '(\n")
    for slot in sorted(slots):
        links = ["(%d . %d)" % link for link in sorted(slots[slot]["larger"])]
        if links:
            emit_wrapped(out, slot, links)
    out.write("    ))\n\n")
    out.write("(defparameter *cm-extensible*\n")
    out.write("  ;; slot -> (code top mid bottom repeat), the pieces of an extensible\n")
    out.write("  ;; delimiter (a zero means the piece is not used).\n")
    out.write("  '(\n")
    for slot in sorted(slots):
        recipes = sorted(slots[slot]["extensible"])
        for code, parts in recipes:
            out.write("    (%d %d %d %d %d %d)\n"
                      % (slot, code, parts[0], parts[1], parts[2], parts[3]))
    out.write("    ))\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=None)
    args = parser.parse_args()
    slots = build()
    stream = open(args.out, "w", encoding="utf-8") if args.out else sys.stdout
    emit(slots, stream)
    if args.out:
        stream.close()


if __name__ == "__main__":
    main()
