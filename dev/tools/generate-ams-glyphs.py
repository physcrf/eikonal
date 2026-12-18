#!/usr/bin/env python3
"""Generate AMS symbol outlines, metrics and Unicode targets.

The author's MF2 decision requires real MSAM/MSBM outlines for the AMS symbols
and \\mathbb, instead of FreeSerif/DejaVu fallback drawings.  MSAM/MSBM are
Type 1 fonts with a TeX-specific encoding: their AFM files name every glyph and
their TFM files carry the dimensions.  The LaTeX packages amssymb.sty and
amsfonts.sty are the authority for (command, font, code); TeXmacs' generated
symbol table is the authority for (command, Unicode).

Outputs:
  code/math/typesetting/ams-glyph-paths.lisp
      extra entries for EIKONAL.MATH.TYPESETTING::*MATH-GLYPH-PATHS*
  code/math/ams-unicode-targets.lisp
      Unicode -> (AMS-FONT CODE GLYPH), plus MSAM/MSBM TFM metrics

Run from the repository root:
    python3 dev/tools/generate-ams-glyphs.py
"""
from __future__ import annotations

import os
import re
import subprocess
import tempfile

from fontTools.t1Lib import T1Font
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SYMBOLS = os.path.join(ROOT, "code", "math", "symbols-unicode.lisp")
OUT_PATHS = os.path.join(ROOT, "code", "math", "typesetting",
                         "ams-glyph-paths.lisp")
OUT_TARGETS = os.path.join(ROOT, "code", "math", "ams-unicode-targets.lisp")
AMS_DIR = "/usr/share/texlive/texmf-dist"
AMS_FONTS = {
    "msam": "amsfonts/symbols/msam",
    "msbm": "amsfonts/symbols/msbm",
}
# (font, size-code, design size in sp) -- the LaTeX symbols fonts have 10/7/5.
DESIGNS = [(0, "10", 655360), (1, "7", 458752), (2, "5", 327680)]
STYLE_FILES = ["amssymb.sty", "amsfonts.sty"]
# Some TeXmacs alias names share one Unicode codepoint but TeX draws different
# AMS glyphs.  Prefer the usual LaTeX command for that codepoint.
PREFERRED_COMMANDS = {0x210F: "hbar", 0x2224: "nmid", 0x2226: "nparallel"}


def symbol_unicode_names():
    """Return {TeXmacs symbol name: Unicode} from the generated table."""
    text = open(SYMBOLS, encoding="utf-8").read()
    return {m.group(1): int(m.group(2), 16)
            for m in re.finditer(r'\("([^"]+)" #x([0-9A-Fa-f]+)', text)}


def strip_tex_comments(text):
    lines = []
    for line in text.splitlines():
        if line.lstrip().startswith("%"):
            lines.append("")
        else:
            lines.append(re.sub(r"(?<!\\)%.*", "", line))
    return "\n".join(lines)


def ams_declarations():
    """{command: (font . code)} from amsfonts/amssymb declarations."""
    table = {}
    for filename in STYLE_FILES:
        path = os.path.join(AMS_DIR, "tex", "latex", "amsfonts", filename)
        text = strip_tex_comments(open(path, encoding="utf-8", errors="ignore").read())
        for match in re.finditer(
                r'\\(?:ams@)?DeclareMathSymbol\{\\([A-Za-z]+)\}\s*'
                r'\{[^}]*\}\s*\{(AMSa|AMSb)\}\s*\{"([0-9A-Fa-f]+)\}', text):
            command, family, code = match.groups()
            table.setdefault(command, ("msam" if family == "AMSa" else "msbm",
                                       int(code, 16)))
    return table


def afm_chars(font, design="10"):
    """{code: glyph name} from the AMS AFM."""
    path = os.path.join(AMS_DIR, "fonts", "afm", "public", "amsfonts",
                        "symbols", f"{font}{design}.afm")
    chars = {}
    for line in open(path, encoding="utf-8", errors="ignore"):
        match = re.match(r"C\s+(\d+)\s+;.*?\bN\s+(\S+)\s+;", line)
        if match and match.group(2) != ".notdef":
            chars[int(match.group(1))] = match.group(2)
    return chars


def targets():
    """Return (targets, glyphs).

    targets: {unicode: (font, code, glyph)}
    glyphs:  {(font, glyph): code} for outlines to extract
    """
    names = symbol_unicode_names()
    declarations = ams_declarations()
    chars = {font: afm_chars(font) for font in AMS_FONTS}
    out = {}
    for command, (font, code) in declarations.items():
        unicode = names.get(command)
        if unicode is None:
            continue
        glyph = chars[font].get(code)
        if glyph is None:
            print(f"warning: {font} code {code:#x} ({command}) has no AFM glyph")
            continue
        out.setdefault(unicode, (font, code, glyph))
    # \mathbb uses AMSb (msbm) slots A-Z.  Its TeXmacs names are bbb-A..bbb-Z,
    # whose generated Unicode entries are exactly the double-struck capitals.
    for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
        unicode = names.get("bbb-" + letter)
        if unicode is None:
            continue
        out.setdefault(unicode, ("msbm", ord(letter), letter))
    # Resolve the Unicode-ambiguous aliases after the bulk pass.
    command_targets = {}
    for command, (font, code) in declarations.items():
        command_targets[command] = (font, code, chars[font].get(code))
    for unicode, command in PREFERRED_COMMANDS.items():
        target = command_targets.get(command)
        if target and target[2] is not None:
            out[unicode] = target
    glyphs = {}
    for font, code, glyph in out.values():
        glyphs[(font, glyph)] = code
    return out, glyphs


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
    """Same C/O/D parsing as generate-cm-metrics.py."""
    chars = {}
    for chunk in pl.split("(CHARACTER")[1:]:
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
        chars[code] = values
    return chars


def metrics(targets_by_font):
    """Return {(font, size-code): {code: (w h d i)}}."""
    result = {}
    for font in AMS_FONTS:
        for size_code, design, design_sp in DESIGNS:
            chars = parse_characters(to_pl(f"{font}{design}"))
            entries = {}
            for code in targets_by_font[font]:
                values = chars.get(code)
                if values is None:
                    print(f"warning: {font}{design} has no TFM code {code:#x}")
                    continue
                entries[code] = (round(values["CHARWD"] * design_sp),
                                 round(values["CHARHT"] * design_sp),
                                 round(values["CHARDP"] * design_sp),
                                 round(values["CHARIC"] * design_sp))
            result[(font, size_code)] = entries
    return result


def outline_entries(glyphs):
    """[(name adv (x0 y0 x1 y1) dstr), ...] from MSAM/MSBM PFBs."""
    entries = []
    for font in AMS_FONTS:
        for size_code, design, _ in DESIGNS:
            suffix = "" if design == "10" else design
            path = os.path.join(AMS_DIR, "fonts", "type1", "public",
                                "amsfonts", "symbols", f"{font}{design}.pfb")
            t1 = T1Font(path)
            t1gs = t1.getGlyphSet()
            for (glyph_font, glyph), _code in sorted(glyphs.items()):
                if glyph_font != font:
                    continue
                g = t1gs.get(glyph)
                if g is None:
                    print(f"warning: {font}{design} has no glyph {glyph}")
                    continue
                pen = SVGPathPen(t1gs, ntos=lambda v: format(v, "g"))
                g.draw(pen)
                bounds = BoundsPen(t1gs)
                g.draw(bounds)
                if bounds.bounds is None:
                    continue
                x0, y0, x1, y1 = bounds.bounds
                entries.append((f"cm-{font}-{glyph}{suffix}", g.width,
                                (x0, y0, x1, y1), pen.getCommands()))
    return entries


def write_paths(entries):
    with open(OUT_PATHS, "w", encoding="utf-8") as out:
        out.write(";;;; ams-glyph-paths.lisp — generated by dev/tools/generate-ams-glyphs.py\n")
        out.write(";;;; Outline path data for AMS msam/msbm glyphs (font units, upm 1000,\n")
        out.write(";;;; y up), at the 10/7/5pt optical designs. Do not edit.\n\n")
        out.write("(in-package :eikonal.math.typesetting)\n\n")
        out.write("(defparameter *ams-glyph-paths*\n  '(\n")
        for name, adv, (x0, y0, x1, y1), d in entries:
            out.write('    ("%s" %d (%s %s %s %s) . "%s")\n'
                      % (name, adv, x0, y0, x1, y1, d))
        out.write("    ))\n")


def write_targets(targets, metric_table):
    by_font = {}
    for unicode, (font, code, glyph) in sorted(targets.items()):
        by_font.setdefault(font, set()).add(code)
    with open(OUT_TARGETS, "w", encoding="utf-8") as out:
        out.write(";;;; ams-unicode-targets.lisp — generated by dev/tools/generate-ams-glyphs.py\n")
        out.write(";;;; Unicode fallback -> MSAM/MSBM metric code and outline glyph.\n")
        out.write(";;;; The AMS command list comes from amssymb.sty/amsfonts.sty; the\n")
        out.write(";;;; command -> Unicode names come from TeXmacs' symbol table.\n")
        out.write(";;;; Do not edit.\n\n")
        out.write("(cl:in-package #:eikonal.math)\n\n")
        out.write("(defparameter *ams-unicode-targets*\n")
        out.write("  ;; Unicode -> (AMS font, TFM code, glyph name).  Shared by the metric\n")
        out.write("  ;; installer and the outline renderer.\n")
        out.write("  (let ((table (make-hash-table)))\n")
        out.write("    (dolist (entry '(\n")
        for unicode, (font, code, glyph) in sorted(targets.items()):
            out.write('      (#x%04X "%s" %d "%s")\n' % (unicode, font, code, glyph))
        out.write("      ))\n")
        out.write("      (setf (gethash (first entry) table) (rest entry)))\n")
        out.write("    table))\n\n")
        out.write("(defparameter *ams-metrics*\n")
        out.write("  ;; (AMS font . size-code) -> ((code width height depth italic) ...),\n")
        out.write("  ;; in scaled points, from the 10/7/5pt MSAM/MSBM TFMs.\n")
        out.write("  (let ((table (make-hash-table :test #'equal)))\n")
        out.write("    (dolist (entry '(\n")
        for (font, size_code) in sorted(metric_table):
            entries = metric_table[(font, size_code)]
            out.write('      (("%s" . %d)\n' % (font, size_code))
            out.write("       (")
            line = "       "
            for index, (code, (width, height, depth, italic)) in enumerate(sorted(entries.items())):
                piece = " (%d %d %d %d %d)" % (code, width, height, depth, italic)
                if len(line) + len(piece) > 100 and line != "       ":
                    out.write(line + "\n")
                    line = "        "
                line += piece
            out.write(line + "))\n")
        out.write("      ))\n")
        out.write("      (setf (gethash (first entry) table) (second entry)))\n")
        out.write("    table))\n")


def main():
    targets_by_unicode, glyphs = targets()
    by_font = {}
    for font, code, _glyph in targets_by_unicode.values():
        by_font.setdefault(font, set()).add(code)
    metric_table = metrics(by_font)
    entries = outline_entries(glyphs)
    write_paths(entries)
    write_targets(targets_by_unicode, metric_table)
    print(f"wrote {OUT_PATHS}: {len(entries)} AMS outlines")
    print(f"wrote {OUT_TARGETS}: {len(targets_by_unicode)} Unicode targets: "
          + ", ".join(f"{font}={sum(1 for t in targets_by_unicode.values() if t[0] == font)}"
                      for font in AMS_FONTS))


if __name__ == "__main__":
    main()
