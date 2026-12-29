#!/usr/bin/env python3
"""Generate the TeXmacs symbols Computer Modern has no glyph for.

TeXmacs spells blackboard bold <bbb-R>, and its own fonts (AMS) have the glyph;
Computer Modern does not, so the typesetting engine cannot typeset it at all and
the symbol would come out as its name ("bbb-R").  The display stack's text fonts
provide many of those characters -- CLIM maps (:serif :roman) to DejaVuSerif.ttf
first, with FreeSerif.ttf as the :free-serif fallback -- and this script reads
their cmaps with fontTools, so the extension can draw the Unicode glyph with the
metrics of the plain letter it stands for.

The table is therefore *curated by what the display fonts can actually draw*: a
name is kept only when DejaVuSerif.ttf (the primary display font) or FreeSerif.ttf
(the :free-serif fallback) has its codepoint.  Fraktur and script letters
(U+1D504..., U+1D49C...) are absent from DejaVuSerif.ttf, so they are kept only
through FreeSerif or stay out and keep the plain-text fallback instead of turning
into .notdef boxes.

Each row is (name codepoint source-letter font):
  ("bbb-R" #x211D #\\R NIL)   a letter variant: use this cmr letter's metrics
  ("cent"  #x00A2 NIL NIL)    anything else: a neutral half-em width
  ("less"  #x003C NIL NIL)    ASCII: the converter just reads the character
  ("multimap" #x22B8 NIL :FREE-SERIF)  the glyph is only in FreeSerif
FONT is NIL for DejaVuSerif and :FREE-SERIF for FreeSerif.  A name may have more
than one row when a Greek-block spelling is added beside its historical TeXmacs
codepoint (mu: U+00B5 and U+03BC).

Sources: TeXmacs's tmuniversaltounicode.scm and its alias tables (name ->
codepoint), and the cmaps of the two display fonts (which one has the glyph).

Usage:  python3 generate-symbols-unicode.py --out ../code/math/symbols-unicode.lisp
"""

import argparse
import os
import re
import sys
import unicodedata

from fontTools.ttLib import TTFont

DEFAULT_MOGAN = os.environ.get("MOGAN_SOURCE", "")
TMUNI = "TeXmacs/langs/encoding/tmuniversaltounicode.scm"
# TeXmacs' alias tables: the canonical table above is the dictionary, these add
# the spellings TeXmacs also accepts for the same glyph (\<to\> for
# \<rightarrow\>, \<notin\> for \<nin\>, \<perp\>, \<Re\>, \<dag\> ...).
# Read in this order so that the canonical name wins when both have an entry.
TM_ALIASES = ["TeXmacs/langs/encoding/symbol-unicode-oneway.scm",
              "TeXmacs/langs/encoding/symbol-unicode-math.scm",
              "TeXmacs/langs/encoding/symbol-unicode-fallback.scm"]
# The fonts the display can draw with: (:serif :roman) is what CLIM's
# fontconfig extension resolves first, and the extension registers FreeSerif as
# the :FREE-SERIF family for the codepoints DejaVu Serif does not have (it has
# Fraktur, script and bold math letters, and a lot of AMS symbols).
DISPLAY_FONTS = [("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", None),
                 ("/usr/share/fonts/truetype/freefont/FreeSerif.ttf", ":free-serif")]

# The Computer Modern designs that carry their own size: the big delimiters, the
# radical variants and the big operators.  Their TeX metric box is taller than
# the font's design size, so the display scales the glyph to fill it -- and for
# that it needs the glyph's *ink* box (a DejaVu "(" does not fill its em, and a
# radical's ink sits at the top of its box, not in the middle).
SCALED_CODEPOINTS = [
    0x0028, 0x0029, 0x005B, 0x005D, 0x007B, 0x007D, 0x007C, 0x2016,
    0x27E8, 0x27E9, 0x2308, 0x2309, 0x230A, 0x230B, 0x2211, 0x220F,
    0x222B, 0x222E, 0x22C0, 0x22C1, 0x22C2, 0x22C3, 0x2A00, 0x2A01,
    0x2A02, 0x2A04, 0x2A06, 0x2210, 0x221A, 0x23B7, 0x2502, 0x2191,
    0x2193, 0x2195, 0x21D1, 0x21D3, 0x21D5, 0x29F8, 0x2216, 0x2A3F,
    0x2225, 0x2223, 0x2300, 0x2312, 0x2320, 0x2321, 0x23AE, 0x239B,
]


def parse_texmacs_unicode(path):
    """-> {texmacs symbol name: unicode codepoint}."""
    text = open(path, encoding="utf-8").read()
    table = {}
    for match in re.finditer(r'\("(<[^">]+>)"\s+"#([0-9A-Fa-f]*)"\)', text):
        name, code = match.groups()
        if code:
            table.setdefault(name[1:-1], int(code, 16))
    return table


def letter_variant(name):
    """The letter a name like bbb-R or cal-Z is built from, else None."""
    match = re.match(r"^[A-Za-z]+-([A-Za-z])$", name)
    return match.group(1) if match else None


def greek_block_code(name):
    """The Greek-block codepoint for a plain Greek letter name, else None.

    TeXmacs spells mu with the micro sign U+00B5; the Greek letter is
    U+03BC.  Variant names such as varepsilon are not found by unicodedata
    and keep their existing codepoint.
    """
    upper = name.upper()
    for case in ("SMALL", "CAPITAL"):
        try:
            return ord(unicodedata.lookup("GREEK %s LETTER %s" % (case, upper)))
        except KeyError:
            continue
    return None


def ink_boxes(path, codepoints):
    """{codepoint: (top bottom)} in 1/1000 em, from the font's glyf table."""
    font = TTFont(path)
    cmap = font.getBestCmap()
    units = font["head"].unitsPerEm
    glyf = font["glyf"]
    boxes = {}
    for code in codepoints:
        name = cmap.get(code)
        if name is None:
            continue
        glyph = glyf[name]
        if glyph.numberOfContours == 0:
            continue
        boxes[code] = (round(1000 * glyph.yMax / units),
                       round(1000 * glyph.yMin / units))
    return boxes


def build(mogan_dir):
    names = parse_texmacs_unicode(os.path.join(mogan_dir, TMUNI))
    for alias in TM_ALIASES:
        for name, code in parse_texmacs_unicode(
                os.path.join(mogan_dir, alias)).items():
            names.setdefault(name, code)
    cmaps = [(TTFont(path).getBestCmap(), tag) for path, tag in DISPLAY_FONTS]
    boxes = {}
    for path, tag in DISPLAY_FONTS:
        for code, box in ink_boxes(path, SCALED_CODEPOINTS).items():
            boxes.setdefault(code, box)

    rows = []
    for name, code in sorted(names.items()):
        if code < 0x20:
            continue
        font = next((tag for cmap, tag in cmaps if code in cmap), "missing")
        if font == "missing":
            continue
        rows.append((name, code, letter_variant(name), font))
    # TeXmacs spells mu with the micro sign U+00B5; keep that row for the
    # glyph table and add the Greek-block spelling so direct Unicode input
    # accepts #\μ as well.  Sort by (name, code) so the Greek row comes last
    # and stays the canonical codepoint for the symbol name.
    for name, code in sorted(names.items()):
        greek = greek_block_code(name)
        if greek is None or greek == code:
            continue
        font = next((tag for cmap, tag in cmaps if greek in cmap), "missing")
        if font != "missing":
            rows.append((name, greek, letter_variant(name), font))
    rows.sort(key=lambda row: (row[0], row[1]))
    return rows, boxes


def emit(rows, boxes, out):
    out.write(";;;; symbols-unicode.lisp -- GENERATED, do not edit by hand.\n")
    out.write(";;;;\n")
    out.write(";;;; TeXmacs symbol name -> (name unicode source-letter font), for the names\n")
    out.write(";;;; Computer Modern has no glyph for.\n")
    out.write(";;;;\n")
    out.write(";;;; Generated by eikonal/dev/tools/generate-symbols-unicode.py from\n")
    out.write(";;;;   * tmuniversaltounicode.scm (GNU TeXmacs): name -> codepoint\n")
    out.write(";;;;   * DejaVuSerif.ttf (what CLIM maps :serif to): drawable codepoints\n")
    out.write(";;;;   * FreeSerif.ttf (the :free-serif fallback): glyphs DejaVuSerif lacks\n")
    out.write(";;;; Only drawable codepoints are kept, so nothing here can turn into a\n")
    out.write(";;;; .notdef box.  SOURCE-LETTER, when given, is the plain letter whose cmr\n")
    out.write(";;;; metrics the glyph borrows (blackboard bold is as wide as the letter);\n")
    out.write(";;;; NIL means the neutral half-em width of UNICODE-FALLBACK-WIDTH.\n")
    out.write(";;;; FONT is NIL for the primary display font (DejaVuSerif) and\n")
    out.write(";;;; :FREE-SERIF when only FreeSerif has the glyph.\n\n")
    out.write("(cl:in-package #:eikonal.math)\n\n")
    out.write("(defparameter *symbols-unicode*\n")
    out.write("  ;; (name unicode source-letter font)\n")
    out.write("  '(\n")
    for name, code, letter, font in rows:
        if letter:
            out.write('    ("%s" #x%04X #\\%s %s)\n'
                      % (name, code, letter, font or "nil"))
        else:
            out.write('    ("%s" #x%04X nil %s)\n' % (name, code, font or "nil"))
    out.write("    ))\n\n")
    out.write("(defparameter *glyph-ink-box*\n")
    out.write("  ;; The ink box of the glyphs that are drawn scaled to fill a TeX\n")
    out.write("  ;; metric box: unicode -> (top . bottom), in 1/1000 em (y up).\n")
    out.write("  ;; Measured from the display fonts' glyf tables, per SCALED-CODEPOINTS.\n")
    out.write("  '(")
    # 一条一行会把这张表拉成 800+ 列 ✗（style check 的上限是 120），
    # 所以按 100 列折行 ✓ —— 折行处不留行尾空白 ✗，条目间靠分隔符的空格 ✓。
    line = ""
    for code in sorted(boxes):
        top, bottom = boxes[code]
        entry = "(#x%04X %d %d)" % (code, top, bottom)
        candidate = line + " " + entry if line else entry
        if line and 4 + len(candidate) > 100:
            out.write(line + "\n    ")
            line = entry
        else:
            line = candidate
    out.write(line + "))\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mogan", default=DEFAULT_MOGAN)
    parser.add_argument("--out", default=None)
    args = parser.parse_args()
    if not args.mogan:
        parser.error("--mogan <TeXmacs checkout> (or MOGAN_SOURCE) is required")
    stream = open(args.out, "w", encoding="utf-8") if args.out else sys.stdout
    emit(*build(args.mogan), stream)
    if args.out:
        stream.close()


if __name__ == "__main__":
    main()
