#!/usr/bin/env python3
"""Generate the TeXmacs math symbol table for the eikonal math extension.

The table answers, for a symbol as written in TeXmacs math markup
(``\\<leq\\>``, ``<big|sum>``, ``\\<alpha\\>`` ...):

    name -> row (name unicode class family slot)

* family/slot are what the ``typesetting`` library needs for exact TeX
  metrics:   0 = cmr (OT1 operators), 1 = cmmi (OML letters),
             2 = cmsy (OMS symbols), 3 = cmex (OMX large symbols);
* Unicode is what the CLIM display needs in order to draw a glyph;
* class is TeX's atom class (ord / op / bin / rel / open / close / punct /
  inner), which decides the spacing TeX inserts between two atoms.

Three authoritative sources are combined, so that nothing here is guessed:

1. ``fontmath.ltx``  (LaTeX base) -- ``\\DeclareMathSymbol`` and
   ``\\DeclareMathDelimiter``: LaTeX command -> (family, slot) and the fence
   table (small/large font pairs).
2. ``unicode-math-table.tex`` (unicode-math) -- ``\\UnicodeMathSymbol``:
   Unicode codepoint -> LaTeX command name.
3. ``tmuniversaltounicode.scm`` (GNU TeXmacs / Mogan, langs/encoding) --
   TeXmacs symbol name -> Unicode.

Usage:  python3 generate-symbols.py [--mogan DIR] > symbols.lisp

A name may have more than one row when a Greek-block spelling is added beside its
historical TeXmacs codepoint (for example mu: U+00B5 and U+03BC).
"""

import argparse
import os
import re
import sys

TEXMF = "/usr/share/texlive/texmf-dist/tex/latex"
FONTMATH = os.path.join(TEXMF, "base", "fontmath.ltx")
UNIMATH = os.path.join(TEXMF, "unicode-math", "unicode-math-table.tex")
DEFAULT_MOGAN = os.environ.get("MOGAN_SOURCE", "")
TMUNI = "TeXmacs/langs/encoding/tmuniversaltounicode.scm"
STDSYMBOLS = "TeXmacs/progs/language/std-symbols.scm"

# TeX atom class -> the noad constructor the extension uses.
CLASSES = {
    "mathord": "ord",
    "mathop": "op",
    "mathbin": "bin",
    "mathrel": "rel",
    "mathopen": "open",
    "mathclose": "close",
    "mathpunct": "punct",
    "mathinner": "inner",
    "mathalpha": "ord",
}


def strip_comments(text):
    return "\n".join(line.split("%")[0] for line in text.splitlines())


def parse_slot(text):
    text = text.strip()
    if text.startswith('"'):
        return int(text[1:], 16)
    if text.startswith("`"):
        body = text[1:]
        if len(body) == 4 and body.startswith("\\'"):
            return ord(body[2])
        if body.startswith("\\"):
            return None
        return ord(body[0])
    return None


def parse_fontmath(path):
    """-> (families, symbols, delimiters)."""
    text = strip_comments(open(path, encoding="utf-8").read())
    # Continuation lines: \expandafter\DeclareMathDelimiter\@backslashchar
    #                    {\mathord}{symbols}{"6E}{largesymbols}{"0F}
    text = re.sub(r"\s*\n\s*", " ", text)

    families = []
    for match in re.finditer(
        r"\\DeclareSymbolFont\s*\{(\w+)\}\s*\{(\w+)\}\s*\{(\w+)\}\s*\{(\w+)\}\s*\{(\w+)\}",
        text,
    ):
        families.append(match.group(1))
    family_index = {name: i for i, name in enumerate(families)}

    symbols = {}  # latex name (no backslash; a single char stays itself)
    for match in re.finditer(
        r"\\DeclareMathSymbol\s*\{((?:\\.|[^{}])+)\}"
        r"\s*\{\\?(\w+)\}\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}",
        text,
    ):
        name, cls, family, slot = match.groups()
        if family not in family_index:
            continue
        code = parse_slot(slot)
        if code is None:
            continue
        if name.startswith("\\"):
            name = name[1:]
        if name in ("@backslashchar",):
            name = "backslash"
        symbols.setdefault(name, (CLASSES.get(cls, "ord"), family_index[family], code))

    delimiters = {}
    for match in re.finditer(
        r"\\DeclareMathDelimiter\s*\{((?:\\.|[^{}])+)\}"
        r"\s*\{\\?(\w+)\}\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}"
        r"\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}",
        text,
    ):
        name, _cls, sf, sc, lf, lc = match.groups()
        if sf not in family_index or lf not in family_index:
            continue
        if name.startswith("\\"):
            name = name[1:]
        if name == "@backslashchar":
            name = "backslash"
        small, large = parse_slot(sc), parse_slot(lc)
        if small is None or large is None:
            continue
        delimiters[name] = (family_index[sf], small, family_index[lf], large)
    # The delimiter spelled as a bare character is also declared as a plain
    # symbol (e.g. "|" is symbols "6A); keep the fence pair for those too.
    for match in re.finditer(
        r"\\DeclareMathDelimiter\s*\\@backslashchar"
        r"\s*\{\\?(\w+)\}\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}"
        r"\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}",
        text,
    ):
        _cls, sf, sc, lf, lc = match.groups()
        if sf not in family_index or lf not in family_index:
            continue
        small, large = parse_slot(sc), parse_slot(lc)
        if small is None or large is None:
            continue
        delimiters["backslash"] = (family_index[sf], small, family_index[lf], large)
    for match in re.finditer(
        r"\\DeclareMathDelimiter\s*\{([^{}\\])"
        r"\}\s*\{\\?(\w+)\}\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}"
        r"\s*\{\\?(\w+)\}\s*\{((?:\"|\`)[^}]*)\}",
        text,
    ):
        char, _cls, sf, sc, lf, lc = match.groups()
        if sf not in family_index or lf not in family_index:
            continue
        small, large = parse_slot(sc), parse_slot(lc)
        if small is None or large is None:
            continue
        delimiters[char] = (family_index[sf], small, family_index[lf], large)
    return family_index, symbols, delimiters


def parse_unicode_math(path):
    """-> {unicode codepoint: latex name} (first declaration wins)."""
    text = strip_comments(open(path, encoding="utf-8").read())
    table = {}
    for match in re.finditer(
        r"\\UnicodeMathSymbol\{\"([0-9A-Fa-f]+)\}\{((?:\\.|[^{}])*)\}", text
    ):
        code, name = match.groups()
        name = name.strip()
        if not name.startswith("\\"):
            continue
        table.setdefault(int(code, 16), name[1:])
    return table


def parse_operator_names(mogan_dir):
    r"""TeXmacs 自己给数学函数名分了类，照抄它的分类而不是手写：

      Unary-operator-textual-symbol   \sin \cos \exp ...  直立、脚本在右侧
      Binary-operator-symbol          div mod                中缀
      N-ary-operator-symbol           lim max min sup gcd ... 上下限（display）

    返回 (unary, binary, nary)。"""
    src = open(os.path.join(mogan_dir, STDSYMBOLS), encoding="utf-8").read()
    def names(define):
        # (define NAME ... "a" "b" ...) — 直到那层括号结束
        start = src.index("(define " + define)
        depth, i = 0, start
        while i < len(src):
            if src[i] == "(":
                depth += 1
            elif src[i] == ")":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        return re.findall(r'"([A-Za-z][A-Za-z0-9]*)"', src[start:i])
    return (names("Unary-operator-textual-symbol"),
            names("Binary-operator-symbol"),
            names("N-ary-operator-symbol"))


def parse_texmacs_unicode(path):
    """-> {texmacs symbol name: unicode codepoint}."""
    text = open(path, encoding="utf-8").read()
    table = {}
    for match in re.finditer(r'\("(<[^">]+>)"\s+"#([0-9A-Fa-f]*)"\)', text):
        name, code = match.groups()
        if code:
            table.setdefault(name[1:-1], int(code, 16))
    return table


def build(mogan_dir):
    family_index, symbols, delimiters = parse_fontmath(FONTMATH)
    uni_to_name = parse_unicode_math(UNIMATH)
    texmacs = parse_texmacs_unicode(os.path.join(mogan_dir, TMUNI))

    # Unicode -> (class, family, slot) through the LaTeX name.
    uni_to_cm = {}
    for code, name in uni_to_name.items():
        entry = symbols.get(name)
        if entry:
            uni_to_cm[code] = entry

    # Extra spellings unicode-math uses that fontmath does not declare under
    # the same name.  These are mechanical renames of a declared command.
    aliases = {
        "mathplus": "+", "mathminus": "-", "mathslash": "/",
        "mathquestion": "?", "mathexclam": "!", "mathoctothorpe": "#",
        "mathdollar": "$", "mathpercent": "%", "mathampersand": "&",
        "lparen": "(", "rparen": ")", "lbrack": "[", "rbrack": "]",
        "vert": "|", "Vert": "\\|",
    }
    for code, name in uni_to_name.items():
        if code in uni_to_cm:
            continue
        target = aliases.get(name)
        if target and target in symbols:
            uni_to_cm[code] = symbols[target]

    rows = []
    for name, code in sorted(texmacs.items()):
        entry = uni_to_cm.get(code)
        if entry is None:
            continue
        cls, family, slot = entry
        rows.append((name, code, cls, family, slot))

    # A TeXmacs name that is also a LaTeX name resolves directly, without
    # going through Unicode: \bullet, \diamond, \emptyset, \imath, \Re ... are
    # declared by fontmath.ltx under exactly the name TeXmacs uses.  The
    # codepoint still comes from TeXmacs, so the display can draw a glyph.
    resolved = {name for name, _, _, _, _ in rows}
    for name, code in sorted(texmacs.items()):
        if name in resolved or name not in symbols:
            continue
        cls, family, slot = symbols[name]
        rows.append((name, code, cls, family, slot))

    # --- Greek -------------------------------------------------------------
    # TeXmacs spells the Greek letters with the ordinary Unicode Greek block
    # (U+03B1 ...), which unicode-math calls \mupalpha / \upalpha -- not the
    # italic \alpha that TeX (and therefore the typesetting engine) uses.  The
    # layout below is plain TeX's: lowercase and the variants live in cmmi
    # (family 1), the capitals in OT1 slots 0-10 of cmr (family 0).  The slots
    # are the ones ../code/math/tests/typesetting/greek-letters.lisp pins against real TeX,
    # and the codepoints stay in the plain Greek block so that the CLIM font
    # has a glyph to draw.
    greek_lower = [
        ("alpha", 11, 0x03B1), ("beta", 12, 0x03B2), ("gamma", 13, 0x03B3),
        ("delta", 14, 0x03B4), ("epsilon", 15, 0x03B5), ("zeta", 16, 0x03B6),
        ("eta", 17, 0x03B7), ("theta", 18, 0x03B8), ("iota", 19, 0x03B9),
        ("kappa", 20, 0x03BA), ("lambda", 21, 0x03BB), ("mu", 22, 0x03BC),
        ("nu", 23, 0x03BD), ("xi", 24, 0x03BE), ("pi", 25, 0x03C0),
        ("rho", 26, 0x03C1), ("sigma", 27, 0x03C3), ("tau", 28, 0x03C4),
        ("upsilon", 29, 0x03C5), ("phi", 30, 0x03C6), ("chi", 31, 0x03C7),
        ("psi", 32, 0x03C8), ("omega", 33, 0x03C9),
        ("varepsilon", 34, 0x03F5), ("vartheta", 35, 0x03D1),
        ("varpi", 36, 0x03D6), ("varrho", 37, 0x03F1),
        ("varsigma", 38, 0x03C2), ("varphi", 39, 0x03C6),
    ]
    greek_upper = [
        ("Gamma", 0, 0x0393), ("Delta", 1, 0x0394), ("Theta", 2, 0x0398),
        ("Lambda", 3, 0x039B), ("Xi", 4, 0x039E), ("Pi", 5, 0x03A0),
        ("Sigma", 6, 0x03A3), ("Upsilon", 7, 0x03A5), ("Phi", 8, 0x03A6),
        ("Psi", 9, 0x03A8), ("Omega", 10, 0x03A9),
    ]
    # A TeXmacs name may already be present with a codepoint outside the
    # Greek block: "mu" is the micro sign U+00B5 there while TeX's cmmi slot
    # 22 is the Greek letter.  Keep that legacy row and add the Greek-block
    # spelling as an alias so both #\μ and #\µ resolve to the same symbol.
    existing = {name: code for name, code, _, _, _ in rows}
    for name, slot, code in greek_lower:
        old = existing.get(name)
        if old is None or not 0x0370 <= old <= 0x03FF:
            rows.append((name, code, "ord", 1, slot))
            existing[name] = code
    for name, slot, code in greek_upper:
        old = existing.get(name)
        if old is None or not 0x0370 <= old <= 0x03FF:
            rows.append((name, code, "ord", 0, slot))
            existing[name] = code
    rows.sort()

    # --- big operators -----------------------------------------------------
    # TeXmacs writes a big operator as <big|sum>, <big|int>, ...; the slots are
    # the cmex ones LaTeX's \sum, \int, \bigcup ... use (fontmath.ltx).
    # LIMITS is "limits" when TeX puts the scripts above and below the operator
    # in display style, "nolimits" when they stay at its right.
    big = [
        ("sum", 80, "limits"), ("prod", 81, "limits"), ("coprod", 96, "limits"),
        ("int", 82, "nolimits"), ("oint", 72, "nolimits"),
        ("iint", 82, "nolimits"), ("iiint", 82, "nolimits"),
        ("iiiint", 82, "nolimits"), ("oiint", 72, "nolimits"),
        ("idotsint", 82, "nolimits"),
        ("cap", 84, "limits"), ("cup", 83, "limits"),
        ("sqcup", 70, "limits"), ("uplus", 85, "limits"),
        ("vee", 87, "limits"), ("wedge", 86, "limits"),
        ("odot", 74, "limits"), ("otimes", 78, "limits"),
        ("oplus", 76, "limits"),
    ]
    return family_index, rows, delimiters, big, parse_operator_names(mogan_dir)


def emit(rows, delimiters, big, operators, out):
    out.write(";;;; symbols.lisp -- GENERATED, do not edit by hand.\n")
    out.write(";;;;\n")
    out.write(";;;; TeXmacs math symbol name -> (name unicode class family code).\n")
    out.write(";;;;\n")
    out.write(";;;; Generated by eikonal/dev/tools/generate-symbols.py from\n")
    out.write(";;;;   * fontmath.ltx          (LaTeX base)      name -> (family, slot), fences\n")
    out.write(";;;;   * unicode-math-table.tex (unicode-math)   codepoint -> LaTeX name\n")
    out.write(";;;;   * tmuniversaltounicode.scm (GNU TeXmacs)  TeXmacs name -> codepoint\n")
    out.write(";;;;\n")
    out.write(";;;; CLASS is one of :ORD :OP :BIN :REL :OPEN :CLOSE :PUNCT :INNER,\n")
    out.write(";;;; FAMILY is 0=cmr 1=cmmi 2=cmsy 3=cmex, CODE is the font slot.\n\n")
    out.write("(cl:in-package #:eikonal.math)\n\n")
    out.write("(defparameter *symbols*\n")
    out.write("  ;; (name unicode class family code)\n")
    out.write("  '(\n")
    for name, code, cls, family, slot in rows:
        out.write('    ("%s" #x%04X :%s %d %d)\n' % (name, code, cls, family, slot))
    out.write("    ))\n\n")
    out.write("(defparameter *fences*\n")
    out.write("  ;; TeXmacs fence name -> (small-family small-code large-family large-code)\n")
    out.write("  '(\n")
    for name in sorted(delimiters):
        sf, sc, lf, lc = delimiters[name]
        out.write('    ("%s" %d %d %d %d)\n' % (name, sf, sc, lf, lc))
    out.write("    ))\n\n")
    # --- 数学函数名（TeXmacs 的分类）---------------------------------------
    unary, binary, nary = operators
    out.write("(defparameter *function-names*\n")
    out.write("  ;; TeXmacs Unary-operator-textual-symbol: upright, scripts to the\n")
    out.write("  ;; right (\\sin x).  TeXmacs writes 'arccos' lower case; the\n")
    out.write("  ;; lookups are case-insensitive.\n")
    out.write("  '(")
    for index, name in enumerate(unary):
        out.write(("\n    " if index % 6 == 0 else " ") + '"%s"' % name)
    out.write(")\n  \"Function names TeX sets upright, with the scripts at their right.\")\n\n")

    out.write("(defparameter *binary-function-names*\n")
    out.write("  ;; TeXmacs Binary-operator-symbol: upright, between its two arguments\n")
    out.write("  ;; (a div b, a mod b).\n")
    out.write("  '(")
    for name in binary:
        out.write('"%s" ' % name)
    out.write(")\n  \"Function names TeX sets upright as a binary operator.\")\n\n")

    out.write("(defparameter *limit-function-names*\n")
    out.write("  ;; TeXmacs N-ary-operator-symbol with (:limits display): upright, and\n")
    out.write("  ;; in display style the scripts go above and below (\\lim_{x\\to0}).\n")
    out.write("  '(")
    for index, name in enumerate(nary):
        out.write(("\n    " if index % 6 == 0 else " ") + '"%s"' % name)
    out.write(")\n  \"Function names TeX sets upright, with the scripts above and below.\")\n\n")

    out.write("(defparameter *big-operators*\n")
    out.write("  ;; TeXmacs <big|NAME> -> (name class family code limits multiplicity)\n")
    out.write("  ;; MULTIPLICITY is how many copies of the glyph to draw: TeXmacs\n")
    out.write("  ;; writes \\iint as two integral signs.\n")
    out.write("  '(\n")
    repeats = {"iint": 2, "iiint": 3, "iiiint": 4, "oiint": 2}
    for name, slot, limits in big:
        out.write('    ("%s" :op 3 %d :%s %d)\n'
                  % (name, slot, limits, repeats.get(name, 1)))
    out.write("    ))\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mogan", default=DEFAULT_MOGAN)
    parser.add_argument("--out", default=None)
    args = parser.parse_args()
    if not args.mogan:
        parser.error("--mogan <TeXmacs checkout> (or MOGAN_SOURCE) is required")
    _, rows, delimiters, big, operators = build(args.mogan)
    stream = open(args.out, "w", encoding="utf-8") if args.out else sys.stdout
    emit(rows, delimiters, big, operators, stream)
    if args.out:
        stream.close()


if __name__ == "__main__":
    main()
