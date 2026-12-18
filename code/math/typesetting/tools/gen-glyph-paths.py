#!/usr/bin/env python3
"""gen-glyph-paths.py — extract glyph outlines (as SVG path data) for the
Latin Modern Math glyphs that have no Unicode codepoint: the MATH-table size
variants and extensible assembly parts of summations, products, integrals,
radicals and big delimiters; plus the Computer Modern calligraphic capitals
(cal-A .. cal-Z) from cmsy10.pfb.  Those are the \\mathcal letters LaTeX
draws: Latin Modern Math's Unicode script alphabet is a different hand (its
U+2110 I is a cursive J-shape, CM's cmsy10 I has a bar above and below).

Writes glyph-paths.lisp:

    (defparameter *math-glyph-paths*
      '(("summation" 1001 . "M…") ...))

The path is in font units (upm 1000, y up); the renderer scales/translates it
like a normal glyph. Run from the repository root:

    python3 tools/gen-glyph-paths.py
"""
import os
import re
import sys

from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.boundsPen import BoundsPen

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = os.path.join(ROOT, "tools", "fonts", "latinmodern-math.otf")
OUT = os.path.join(ROOT, "glyph-paths.lisp")
# Computer Modern's cmsy10 (Type1): the \mathcal alphabet of LaTeX.  The
# outline is converted to the same per-mille em units as the LM Math paths.
CMSY_CANDIDATES = [
    "/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy10.pfb",
    "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy10.pfb",
]
# Computer Modern cmsy arrows/braces, at the three optical designs.  The
# ordinary cmsy text fallback is Latin Modern Math's *single* design (the tall
# thin \uparrow); LaTeX's default uses the short cmsy glyphs, and the script
# design is cmsy7, scriptscript cmsy5.  Suffix = "" (10pt), "7", "5".
CMSY_ARROW_FONTS = [
    ("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy10.pfb",
          "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy10.pfb"]),
    ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy7.pfb",
           "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy7.pfb"]),
    ("5", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy5.pfb",
           "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy5.pfb"]),
]
CMSY_ARROW_GLYPHS = ["arrowup", "arrowdown", "arrowboth",
                     "arrowdblup", "arrowdbldown", "arrowdblboth",
                     "braceleft", "braceright"]

# Computer Modern math italic letters and upright digits, at the three optical
# designs.  These are the bulk of the ink in a formula; LaTeX's default draws
# them from cmmi/cmmr, not from Latin Modern Math's single design.
def afm_pairs(font):
    """C code -> glyph name pairs from the font's AFM (all encoded glyphs)."""
    import re
    path = next((p for p in [
        "/usr/share/texlive/texmf-dist/fonts/afm/public/amsfonts/cm/%s.afm" % font,
        "/usr/share/texmf/fonts/afm/public/amsfonts/cm/%s.afm" % font,
    ] if os.path.exists(p)), None)
    if not path:
        return []
    pairs = []
    for line in open(path):
        m = re.match(r"C\s+(\d+)\s+;.*?\bN\s+(\S+)\s+;", line)
        if m and m.group(2) != ".notdef":
            pairs.append((int(m.group(1)), m.group(2)))
    return pairs



def pfb_pairs(path):
    """C code -> glyph name pairs from a Type1 PFB's 256-entry Encoding.

    cmex7 has no AFM in TeX Live (the design lives in cmextra), while every
    CM PFB carries the same `dup CODE /NAME put` encoding TeX's TFMs index.
    """
    data = open(path, "rb").read().decode("latin1")
    start = data.find("/Encoding")
    if start < 0:
        return []
    seg = data[start:]
    end = seg.find("readonly def")
    if end >= 0:
        seg = seg[:end]
    pairs = []
    for m in re.finditer(r"dup\s+(\d+)\s+/([^\s]+)\s+put", seg):
        code, glyph = int(m.group(1)), m.group(2)
        if glyph != ".notdef":
            pairs.append((code, glyph))
    return pairs


CM_TEXT_FONTS = [
    ("cmmi", [("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmmi10.pfb",
                      "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmmi10.pfb"]),
              ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmmi7.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmmi7.pfb"]),
              ("5", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmmi5.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmmi5.pfb"])],
     afm_pairs("cmmi10")),
    ("cmr", [("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmr10.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmr10.pfb"]),
             ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmr7.pfb",
                    "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmr7.pfb"]),
             ("5", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmr5.pfb",
                    "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmr5.pfb"])],
     afm_pairs("cmr10")),
    # cmsy: every relation, arrow, symbol and calligraphic capital at the three
    # optical designs.  cmex: every big operator, fence design and extensible
    # assembly piece.  cmex7 (cmextra) is the only script design TeX has; the
    # scriptscript size uses the same cmex7 outlines scaled to 5pt, so there is
    # no "cmex5" design.
    ("cmsy", [("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy10.pfb",
                      "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy10.pfb"]),
              ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy7.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy7.pfb"]),
              ("5", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy5.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmsy5.pfb"])],
     pfb_pairs("/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmsy10.pfb")),
    ("cmex", [("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmex10.pfb",
                      "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmex10.pfb"]),
              ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cmextra/cmex7.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cmextra/cmex7.pfb"])],
     pfb_pairs("/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmex10.pfb")),
    # CMMIB (bold math italic) and CMBX (bold upright): the two CM designs
    # \bm/\boldsymbol use.  cmmib7/5 live in cmextra, like cmex7.  Their
    # metrics were already installed for the b-* Unicode fallbacks; these are
    # the matching outlines.
    ("cmmib", [("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmmib10.pfb",
                      "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmmib10.pfb"]),
               ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cmextra/cmmib7.pfb",
                      "/usr/share/texmf/fonts/type1/public/amsfonts/cmextra/cmmib7.pfb"]),
               ("5", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cmextra/cmmib5.pfb",
                      "/usr/share/texmf/fonts/type1/public/amsfonts/cmextra/cmmib5.pfb"])],
     afm_pairs("cmmib10")),
    ("cmbx", [("", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmbx10.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmbx10.pfb"]),
              ("7", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmbx7.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmbx7.pfb"]),
              ("5", ["/usr/share/texlive/texmf-dist/fonts/type1/public/amsfonts/cm/cmbx5.pfb",
                     "/usr/share/texmf/fonts/type1/public/amsfonts/cm/cmbx5.pfb"])],
     afm_pairs("cmbx10")),
]
CM_TEXT_OUT = os.path.join(ROOT, "cm-font-glyph-names.lisp")

# Base codepoints whose size variants / assembly parts we need: the big
# operators, the radical, and every stretchy fence.  The delimiters are here
# because a CM delimiter is a *design* of its own that the text fonts do not
# share -- CM's tall braces and brackets grow in height without growing in
# width, so drawing the text font's glyph scaled into the box comes out too
# fat.  Latin Modern Math keeps the CM designs next to the Unicode ones.
BASES = [0x2211, 0x220F, 0x222B, 0x221A,          # sum, prod, integral, radical
         0x222E, 0x2210,                          # contour integral, coproduct
         0x22C3, 0x22C2, 0x2A00, 0x2A01, 0x2A02,  # n-ary union/intersection,
         0x2A04, 0x2A06, 0x22C0, 0x22C1,          # circled dot/plus/times, …
         0x0028, 0x0029, 0x005B, 0x005D,          # ( ) [ ]
         0x007B, 0x007D,                          # { }
         0x2308, 0x2309, 0x230A, 0x230B,          # ceil, floor
         0x27E8, 0x27E9,                          # angle brackets
         0x007C, 0x2223, 0x2016,                  # bar, divides, double bar
         0x2F, 0x5C]                              # slash, backslash


def main():
    font = TTFont(FONT)
    upm = font["head"].unitsPerEm
    cmap = font.getBestCmap()
    gs = font.getGlyphSet()
    mv = font["MATH"].table.MathVariants
    vertical = dict(zip(mv.VertGlyphCoverage.glyphs, mv.VertGlyphConstruction))

    names = []

    def add(n):
        if n and n not in names:
            names.append(n)

    for cp in BASES:
        g = cmap.get(cp)
        if not g:
            continue
        add(g)
        con = vertical.get(g)
        if not con:
            continue
        for rec in getattr(con, "MathGlyphVariantRecord", None) or []:
            add(rec.VariantGlyph)
        asm = getattr(con, "GlyphAssembly", None)
        if asm:
            for part in asm.PartRecords:
                add(part.glyph)

    entries = []
    for n in names:
        pen = SVGPathPen(gs, ntos=lambda v: format(v, "g"))
        gs[n].draw(pen)
        d = pen.getCommands()
        bp = BoundsPen(gs)
        gs[n].draw(bp)
        x0, y0, x1, y1 = bp.bounds
        entries.append((n, gs[n].width, x0, y0, x1, y1, d))

    # The \mathcal capitals: Computer Modern's own calligraphic design
    # (cmsy10 'A'..'Z'), which is what LaTeX typesets.  Latin Modern Math's
    # Unicode script block is a different, cursive hand.
    cmsy = next((p for p in CMSY_CANDIDATES if os.path.exists(p)), None)
    if cmsy:
        from fontTools.t1Lib import T1Font
        t1 = T1Font(cmsy)
        t1gs = t1.getGlyphSet()
        for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
            g = t1gs[letter]
            pen = SVGPathPen(t1gs, ntos=lambda v: format(v, "g"))
            g.draw(pen)
            bp = BoundsPen(t1gs)
            g.draw(bp)
            x0, y0, x1, y1 = bp.bounds
            entries.append(("cal-" + letter, g.width, x0, y0, x1, y1,
                            pen.getCommands()))
    else:
        print("warning: cmsy10.pfb not found; \\mathcal outlines skipped",
              file=sys.stderr)

    # cmsy10/7/5 arrows and braces: LaTeX default's short arrows and CM braces.
    # The names carry the design suffix so CM-GLYPH-NAME can pick cmsy10/7/5.
    for suffix, candidates in CMSY_ARROW_FONTS:
        path = next((p for p in candidates if os.path.exists(p)), None)
        if not path:
            print("warning: cmsy%s.pfb not found; arrow/brace outlines skipped"
                  % (suffix or "10"), file=sys.stderr)
            continue
        from fontTools.t1Lib import T1Font
        t1 = T1Font(path)
        t1gs = t1.getGlyphSet()
        for glyph in CMSY_ARROW_GLYPHS:
            g = t1gs[glyph]
            pen = SVGPathPen(t1gs, ntos=lambda v: format(v, "g"))
            g.draw(pen)
            bp = BoundsPen(t1gs)
            g.draw(bp)
            x0, y0, x1, y1 = bp.bounds
            entries.append(("cm-" + glyph + suffix, g.width,
                            x0, y0, x1, y1, pen.getCommands()))

    # CM math italic letters and upright digits, for the code->glyph-name
    # table and the outline paths.  The key in the Lisp table is the TFM code
    # of the 10pt font; the 7/5pt outlines carry the same suffix convention as
    # the CM cmsy arrows.
    font_names = {}
    for font, designs, pairs in CM_TEXT_FONTS:
        font_names[font] = pairs
        from fontTools.t1Lib import T1Font
        for suffix, candidates in designs:
            path = next((p for p in candidates if os.path.exists(p)), None)
            if not path:
                print("warning: %s%s.pfb not found; CM text outlines skipped"
                      % (font, suffix), file=sys.stderr)
                continue
            t1 = T1Font(path)
            t1gs = t1.getGlyphSet()
            for code, glyph in pairs:
                g = t1gs.get(glyph)
                if g is None:
                    continue
                pen = SVGPathPen(t1gs, ntos=lambda v: format(v, "g"))
                g.draw(pen)
                bp = BoundsPen(t1gs)
                g.draw(bp)
                if bp.bounds is None:
                    continue
                x0, y0, x1, y1 = bp.bounds
                entries.append(("cm-" + font + "-" + glyph + suffix, g.width,
                                x0, y0, x1, y1, pen.getCommands()))

    with open(OUT, "w") as f:
        f.write(";;;; glyph-paths.lisp — generated by tools/gen-glyph-paths.py\n")
        f.write(";;;; Outline path data (font units, upm 1000, y up) for Latin\n")
        f.write(";;;; Modern Math glyphs that have no Unicode codepoint (MATH-table\n")
        f.write(";;;; size variants and extensible assembly parts) and for the\n")
        f.write(";;;; Computer Modern calligraphic capitals (cal-A .. cal-Z, from\n")
        f.write(";;;; cmsy10.pfb — LaTeX's \\mathcal design). Do not edit.\n\n")
        f.write("(in-package :eikonal.math.typesetting)\n\n")
        f.write("(defparameter *math-glyph-paths*\n  '(\n")
        for name, adv, x0, y0, x1, y1, d in entries:
            f.write('    ("%s" %d (%s %s %s %s) . "%s")\n'
                    % (name, adv, x0, y0, x1, y1, d))
        f.write("    ))\n")
    with open(CM_TEXT_OUT, "w") as f:
        f.write(";;;; cm-font-glyph-names.lisp — generated by tools/gen-glyph-paths.py.\n")
        f.write(";;;; TFM code -> Computer Modern glyph name for cmmi/cmr/cmsy/cmex (10pt).\n")
        f.write(";;;; Do not edit.\n\n")
        f.write("(in-package :eikonal.math.typesetting)\n\n")
        f.write("(defparameter *cm-font-glyph-names*\n  '(")
        for font, pairs in font_names.items():
            f.write("\n    (\"%s\" . (" % font)
            for code, glyph in pairs:
                f.write("(%d . \"%s\") " % (code, glyph))
            f.write("))")
        f.write("))\n")
    print(f"wrote {OUT}: {len(entries)} glyphs, font upm={upm}")
    print(f"wrote {CM_TEXT_OUT}")


if __name__ == "__main__":
    sys.exit(main())
