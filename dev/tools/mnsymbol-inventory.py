#!/usr/bin/env python3
r"""Inventory the MnSymbol glyphs actually drawn by main_v1.pdf.

The author's MF1 decision is: keep Computer Modern as the default and add an
optional MnSymbol mode for every MnSymbol glyph used by main_v1.tex, including
optical size, glyph shape and advance.  Before implementing that mode we need
the exact usage list.  This tool derives it from the compiled PDF instead of
guessing from LaTeX source:

  * pikepdf walks every page/form content stream, tracks the active Type1 font
    and maps each character code through that font object's /Encoding
    /Differences.  This preserves distinctions that a Unicode text dump loses
    (for example MnSymbolF's summation vs summation.disp).
  * The MnSymbol.sty declaration tables and the MnSymbol*.enc files are parsed
    to label each (family, slot) with its LaTeX command(s), math class and
    declaration kind.  The package's default \mathcal -> MnSymbolS mapping is
    included, because main_v1.pdf really draws those A-Z glyphs from MnSymbol.
  * Metrics come from two sources, on purpose:
      - the split MnSymbolA..S TFMs (the layout authority used by TeX),
      - the merged MnSymbol5..10 OTFs (the outline/ink-box source for drawing).
    They differ slightly.  Layout must use the TFM values; the OTF bbox is not
    the TeX box (and TFM depths can be negative).
  * A mutool stext pass is used only as an independent count check (non-space
    MnSymbol chars per optical size).  The content-stream glyph counts must
    match it.

Run from the repository root:

    python3 dev/tools/mnsymbol-inventory.py \
        --out documentation/tasks/MF1-mnsymbol-usage.json

The script needs the TeX Live MnSymbol fonts/TFMs, pikepdf, fontTools and
mutool.  It is a development/inventory tool, not part of the runtime system.
"""
from __future__ import annotations

import argparse
import collections
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

import pikepdf
from fontTools.pens.boundsPen import BoundsPen
from fontTools.ttLib import TTFont

TEXLIVE = pathlib.Path("/usr/share/texlive/texmf-dist")
ENC_DIR = TEXLIVE / "fonts/enc/dvips/mnsymbol"
TFM_DIR = TEXLIVE / "fonts/tfm/public/mnsymbol"
OTF_DIR = TEXLIVE / "fonts/opentype/public/mnsymbol"
STY = TEXLIVE / "tex/latex/mnsymbol/MnSymbol.sty"
DEFAULT_PDF = pathlib.Path(
    "/home/crf/Projects/gtempo/paper13/draft/main_v1.pdf")
DEFAULT_OUT = pathlib.Path("documentation/tasks/MF1-mnsymbol-usage.json")

FAMILIES = ("MnSymbolA", "MnSymbolB", "MnSymbolC", "MnSymbolD",
            "MnSymbolE", "MnSymbolF", "MnSymbolS")
# .sty symbol-font declaration name -> merged base-font encoding family.
FONT_ARG_TO_FAMILY = {
    "MnSyA": "MnSymbolA",
    "MnSyB": "MnSymbolB",
    "MnSyC": "MnSymbolC",
    "MnSyD": "MnSymbolD",
    "symbols": "MnSymbolF",
    "largesymbols": "MnSymbolE",
}
# The U/OMX/OMS TFMs are the split font files; the PDF's base font is the
# merged MnSymbolN.pfb with a family-specific re-encoding.
FAMILY_TFM_NAME = {family: family for family in FAMILIES}

MATH_CLASSES = (r"\mathord", r"\mathop", r"\mathbin", r"\mathrel",
                r"\mathopen", r"\mathclose", r"\mathpunct", r"\mathinner")


# ---------------------------------------------------------------------------
# TeX Live tables
# ---------------------------------------------------------------------------

def parse_encoding(family: str) -> list[str]:
    path = ENC_DIR / f"{family}.enc"
    text = path.read_text(encoding="utf-8", errors="ignore")
    body = text[text.find("[") + 1:text.rfind("]")]
    body = re.sub(r"%.*", "", body)
    glyphs = [token[1:] if token.startswith("/") else token
              for token in body.split()]
    if len(glyphs) != 256:
        raise SystemExit(f"{path}: expected 256 glyph slots, got {len(glyphs)}")
    return glyphs


def strip_tex_comments(text: str) -> str:
    lines = []
    for line in text.splitlines():
        if line.lstrip().startswith("%"):
            lines.append("")
        else:
            lines.append(re.sub(r"(?<!\\)%.*", "", line))
    return "\n".join(lines)


def skip_ws(text: str, pos: int) -> int:
    while pos < len(text) and text[pos] in " \t\r\n":
        pos += 1
    return pos


def read_braced(text: str, pos: int) -> tuple[str, int]:
    pos = skip_ws(text, pos)
    if pos >= len(text) or text[pos] != "{":
        raise ValueError("expected {")
    depth = 1
    i = pos + 1
    while i < len(text):
        ch = text[i]
        if ch == "\\":
            i += 2
            continue
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[pos + 1:i], i + 1
        i += 1
    raise ValueError("unterminated {")



def read_command(text: str, pos: int) -> tuple[str, int]:
    """Read a braced command or a TeX control sequence."""
    pos = skip_ws(text, pos)
    if pos < len(text) and text[pos] == "{":
        return read_braced(text, pos)
    if pos < len(text) and text[pos] == "\\":
        j = pos + 1
        if j < len(text) and (text[j].isalpha() or text[j] == "@"):
            while j < len(text) and (text[j].isalpha() or text[j] == "@"):
                j += 1
        else:
            j += 1
        return text[pos:j], j
    raise ValueError("expected command")


def parse_slot(text: str) -> int:
    text = text.strip()
    if text.startswith("'"):
        return int(text[1:], 8)
    return int(text, 10)


def parse_sty(encodings: dict[str, list[str]]):
    """Return command entries and user-level operator macros from MnSymbol.sty.

    command entry: (family, slot, command, class, kind, source)
    user macro:    (user, display-command, text-command, kind)
    """
    text = strip_tex_comments(STY.read_text(encoding="utf-8", errors="ignore"))
    entries: list[tuple[str, int, str, str, str, str]] = []
    user_macros: list[tuple[str, str, str, str]] = []

    def add(font, slot, command, cls, kind, source):
        family = FONT_ARG_TO_FAMILY.get(font)
        if not family or not (0 <= slot < 256):
            return
        entries.append((family, slot, command, cls, kind, source))

    macro_re = re.compile(
        r"\\(Set@Mn@Sym|Decl@Mn@Char|Decl@Mn@Sym|Decl@Mn@Alias|"
        r"Decl@Mn@Op|Decl@Mn@Int|Decl@Mn@Open|Decl@Mn@Close|Decl@Mn@Delim|"
        r"DeclareMathSymbol|DeclareMathDelimiter|DeclareMathRadical|"
        r"DeclareMathAccent)\b")
    pos = 0
    counter = 0
    while True:
        match = macro_re.search(text, pos)
        if not match:
            break
        name = match.group(1)
        start = match.end()
        try:
            if name == "Set@Mn@Sym":
                raw, end = read_braced(text, start)
                counter = int(raw.strip())
                pos = end
                continue

            if name in ("Decl@Mn@Char", "Decl@Mn@Sym", "Decl@Mn@Alias"):
                command, p = read_command(text, start)
                font, p = read_braced(text, p)
                cls, p = read_braced(text, p)
                font = font.strip()
                cls = cls.strip()
                if font not in FONT_ARG_TO_FAMILY or cls not in MATH_CLASSES:
                    raise ValueError("not a symbol declaration")
                if name == "Decl@Mn@Alias":
                    slot = counter - 1
                else:
                    slot = counter
                add(font, slot, command, cls, "char", name)
                if name != "Decl@Mn@Alias":
                    counter += 1
                # Alias: counter is deliberately left unchanged (the TeX macro
                # decrements, declares, then increments).
                pos = p
                continue

            if name in ("Decl@Mn@Op", "Decl@Mn@Int"):
                user, p = read_command(text, start)
                disp, p = read_command(text, p)
                txt, p = read_command(text, p)
                user_macros.append((user, disp, txt, name))
                pos = p
                continue

            if name in ("Decl@Mn@Open", "Decl@Mn@Close"):
                command, p = read_command(text, start)
                font, p = read_braced(text, p)
                slot_raw, p = read_braced(text, p)
                cls = r"\mathopen" if name == "Decl@Mn@Open" else r"\mathclose"
                add(font.strip(), parse_slot(slot_raw), command, cls,
                    "delim", name)
                pos = p
                continue

            if name == "Decl@Mn@Delim":
                command, p = read_command(text, start)
                cls, p = read_braced(text, p)
                font, p = read_braced(text, p)
                slot_raw, p = read_braced(text, p)
                add(font.strip(), parse_slot(slot_raw), command, cls.strip(),
                    "delim", name)
                pos = p
                continue

            if name == "DeclareMathSymbol":
                command, p = read_command(text, start)
                cls, p = read_braced(text, p)
                font, p = read_braced(text, p)
                slot_raw, p = read_braced(text, p)
                if cls.strip() not in MATH_CLASSES:
                    raise ValueError("not a math symbol")
                add(font.strip(), parse_slot(slot_raw), command, cls.strip(),
                    "char", name)
                pos = p
                continue

            if name == "DeclareMathDelimiter":
                command, p = read_command(text, start)
                cls, p = read_braced(text, p)
                font1, p = read_braced(text, p)
                slot1, p = read_braced(text, p)
                font2, p = read_braced(text, p)
                slot2, p = read_braced(text, p)
                add(font1.strip(), parse_slot(slot1), command, cls.strip(),
                    "delim", name)
                add(font2.strip(), parse_slot(slot2), command, cls.strip(),
                    "delim", name)
                pos = p
                continue

            if name == "DeclareMathRadical":
                command, p = read_command(text, start)
                font1, p = read_braced(text, p)
                slot1, p = read_braced(text, p)
                font2, p = read_braced(text, p)
                slot2, p = read_braced(text, p)
                add(font1.strip(), parse_slot(slot1), command, r"\mathord",
                    "radical", name)
                add(font2.strip(), parse_slot(slot2), command, r"\mathord",
                    "radical", name)
                pos = p
                continue

            if name == "DeclareMathAccent":
                command, p = read_command(text, start)
                cls, p = read_braced(text, p)
                font, p = read_braced(text, p)
                slot_raw, p = read_braced(text, p)
                add(font.strip(), parse_slot(slot_raw), command, cls.strip(),
                    "accent", name)
                pos = p
                continue
        except (ValueError, IndexError):
            pass
        # Either not a declaration (e.g. part of a \def macro definition) or
        # unparseable.  Advance past the macro name only, never backwards.
        pos = start

    # MnSymbol's default "mnsy" option maps \mathcal to MnSymbolS.  The PDF
    # confirms MnSymbolS A-Z are drawn, so record the alphabet entries.
    for index, letter in enumerate("ABCDEFGHIJKLMNOPQRSTUVWXYZ"):
        family = "MnSymbolS"
        slot = ord("A") + index
        entries.append((family, slot, rf"\mathcal{{{letter}}}", "mathcal",
                        "alphabet", "DeclareMathAlphabet"))

    # \int / \oint use \intop -> \tint / \ointop -> \toint in MnSymbol.sty.
    # The base \int and \oint themselves are amsmath/latex macros, not declared
    # by this file; label the two integral glyph pairs with their user names.
    for user, targets in (("\\int", ("\\dint", "\\tint")),
                          ("\\oint", ("\\doit", "\\toint"))):
        user_macros.append((user, targets[0], targets[1], "manual-int"))

    return entries, user_macros


# ---------------------------------------------------------------------------
# PDF content-stream extraction
# ---------------------------------------------------------------------------

def differences(font) -> dict[int, str] | None:
    encoding = font.get("/Encoding")
    if encoding is None or isinstance(encoding, pikepdf.Name):
        return None
    try:
        diff = encoding.get("/Differences")
    except (ValueError, TypeError):
        return None
    if diff is None:
        return None
    result = {}
    code = 0
    for item in diff:
        if isinstance(item, int):
            code = item
        else:
            name = str(item)
            if name.startswith("/"):
                name = name[1:]
            result[code] = name
            code += 1
    return result


def identify_family(diff: dict[int, str] | None,
                    encodings: dict[str, list[str]]):
    if not diff:
        return None, []
    candidates = []
    for family, glyphs in encodings.items():
        if all(0 <= code < 256 and glyphs[code] == glyph
               for code, glyph in diff.items()):
            candidates.append(family)
    return (candidates[0] if candidates else None), candidates


def parse_pdf_string(unparse: bytes) -> bytes | None:
    """Decode a pikepdf string's unparse() form to raw code bytes."""
    if unparse.startswith(b"<"):
        raw = unparse[1:-1].replace(b" ", b"").replace(b"\n", b"")
        if len(raw) % 2:
            raw += b"0"
        return bytes.fromhex(raw.decode("ascii"))
    if unparse.startswith(b"("):
        body = unparse[1:-1]
        out = bytearray()
        i = 0
        while i < len(body):
            ch = body[i]
            if ch == 92:
                i += 1
                if i >= len(body):
                    break
                ch = body[i]
                if ch in b"nrtbf":
                    out.append({ord("n"): 10, ord("r"): 13, ord("t"): 9,
                                ord("b"): 8, ord("f"): 12}[ch])
                elif ch in b"()\\":
                    out.append(ch)
                elif 48 <= ch <= 55:
                    j = i
                    while j < len(body) and j < i + 3 and 48 <= body[j] <= 55:
                        j += 1
                    out.append(int(body[i:j], 8))
                    i = j - 1
                elif ch in (10, 13):
                    pass
                else:
                    out.append(ch)
            else:
                out.append(ch)
            i += 1
        return bytes(out)
    return None


def base_font_name(font):
    raw = font.get("/BaseFont")
    if raw is None:
        return None
    name = str(raw).lstrip("/")
    if "+" in name:
        name = name.split("+", 1)[1]
    return name


def optical_size(name):
    if not name:
        return None
    match = re.search(r"MnSymbol(\d+)", name)
    return int(match.group(1)) if match else None


class InventoryExtractor:
    def __init__(self, pdf, encodings):
        self.pdf = pdf
        self.encodings = encodings
        self.counts = collections.Counter()          # (family, slot, glyph, size)
        self.pages = collections.defaultdict(set)
        self.effective_sizes = collections.defaultdict(set)
        self.font_resources = {}
        self.ambiguous = set()
        self.unidentified = set()
        self._font_cache = {}

    def font_map(self, resources):
        fonts = resources.get("/Font") if resources is not None else None
        result = {}
        if fonts is None:
            return result
        for key, font in fonts.items():
            base = base_font_name(font)
            if not base or "MnSymbol" not in base:
                continue
            diff = differences(font)
            cache_key = (base, tuple(sorted((diff or {}).items())))
            if cache_key in self._font_cache:
                info = self._font_cache[cache_key]
            else:
                family, candidates = identify_family(diff, self.encodings)
                info = (base, optical_size(base), family, candidates)
                self._font_cache[cache_key] = info
                self.font_resources.setdefault(cache_key, info)
                if family is None:
                    self.unidentified.add(cache_key)
                elif len(candidates) > 1:
                    self.ambiguous.add(cache_key)
            result[str(key)] = (info[1], info[2], info[3])
        return result

    @staticmethod
    def text_bytes(operand):
        try:
            unparse = operand.unparse()
        except (AttributeError, ValueError):
            return None
        return parse_pdf_string(unparse)

    def text_glyphs(self, operands, font, page_number):
        if font is None or font[0] is None or font[1] is None:
            return
        size, family, _candidates = font
        for operand in operands:
            raw = self.text_bytes(operand)
            if raw is None:
                continue
            for code in raw:
                glyph = self.encodings[family][code] if 0 <= code < 256 else None
                if not glyph:
                    continue
                self.counts[(family, code, glyph, size)] += 1
                self.pages[(family, code, glyph, size)].add(page_number)

    def extract(self):
        for page_number, page in enumerate(self.pdf.pages, 1):
            self.process_stream(page, page.get("/Resources"), page_number,
                                parent_resources=None)

    def process_stream(self, stream, resources, page_number, parent_resources,
                       current_font=None):
        font_map = self.font_map(resources)
        if not font_map and parent_resources is not None:
            font_map = self.font_map(parent_resources)
        stack = []
        current = current_font
        for instruction in pikepdf.parse_content_stream(stream):
            op = str(instruction.operator)
            operands = instruction.operands
            if op == "q":
                stack.append(current)
            elif op == "Q":
                if stack:
                    current = stack.pop()
            elif op == "Tf":
                # operand 0 is a Name such as /F73
                current = font_map.get(str(operands[0]))
                if current is not None:
                    self.effective_sizes[current[0]].add(
                        float(operands[1]) if operands[1] is not None else None)
            elif op == "Tj":
                self.text_glyphs(operands[:1], current, page_number)
            elif op == "TJ":
                if operands:
                    try:
                        self.text_glyphs(list(operands[0]), current,
                                         page_number)
                    except TypeError:
                        self.text_glyphs([operands[0]], current, page_number)
            elif op == "'":
                self.text_glyphs(operands[:1], current, page_number)
            elif op == '"':
                self.text_glyphs(operands[2:3], current, page_number)
            elif op == "Do":
                xobjects = resources.get("/XObject") if resources is not None else None
                if xobjects is None and parent_resources is not None:
                    xobjects = parent_resources.get("/XObject")
                try:
                    name = str(operands[0])
                    obj = xobjects.get(name)
                except (AttributeError, TypeError, ValueError):
                    obj = None
                if obj is None or obj.get("/Subtype") is None:
                    continue
                if str(obj.get("/Subtype")) != "/Form":
                    continue
                form_resources = obj.get("/Resources")
                # A form without its own /Resources inherits the caller's.
                if form_resources is None:
                    form_resources = resources
                self.process_stream(obj, form_resources, page_number, resources,
                                    current)


def stext_counts(pdf_path: pathlib.Path):
    """Non-space MnSymbol chars per optical size using mutool stext."""
    if not shutil_which("mutool"):
        return None
    fd, temp_name = tempfile.mkstemp(suffix=".stext")
    os.close(fd)
    try:
        subprocess.run(["mutool", "draw", "-F", "stext", "-o", temp_name,
                        str(pdf_path)], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        root = ET.parse(temp_name).getroot()
        counts = collections.Counter()
        for font in root.iter("font"):
            name = font.get("name", "")
            match = re.fullmatch(r"MnSymbol(\d+)", name)
            if not match:
                continue
            size = int(match.group(1))
            for char in font.findall("char"):
                if char.get("c") != " ":
                    counts[size] += 1
        return counts
    finally:
        try:
            os.unlink(temp_name)
        except OSError:
            pass


def shutil_which(name):
    from shutil import which
    return which(name)


# ---------------------------------------------------------------------------
# Metrics
# ---------------------------------------------------------------------------

def parse_tfm_code(kind: str, value: str) -> int:
    if kind == "O":
        return int(value, 8)
    if kind == "D":
        return int(value, 10)
    if kind == "C":
        return ord(value)
    raise ValueError(kind)


def tftopl_char_info(tfm_path: pathlib.Path):
    """{code: {metrics, next_larger, varchar}} from a TFM via tftopl.

    next_larger is the TFM NEXTLARGER target (the large delimiter chain) and
    varchar is the list of TOP/MID/BOT/REP piece codes for an extensible glyph.
    """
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
        larger = None
        found = re.search(
            r"\(NEXTLARGER\s+(O|C|D)\s+(\S+)\)", chunk)
        if found:
            larger = parse_tfm_code(found.group(1), found.group(2))
        pieces = []
        if "(VARCHAR" in chunk:
            for found in re.finditer(
                    r"\((TOP|MID|BOT|REP)\s+(O|C|D)\s+(\S+)\)", chunk):
                pieces.append(parse_tfm_code(found.group(2), found.group(3)))
        result[code] = {
            "metrics": (values["CHARWD"], values["CHARHT"],
                        values["CHARDP"], values["CHARIC"]),
            "next_larger": larger,
            "varchar": pieces,
        }
    return result


def otf_metrics(size: int, glyph: str, fonts_cache):
    if size not in fonts_cache:
        font = TTFont(OTF_DIR / f"MnSymbol{size}.otf")
        fonts_cache[size] = (font, font.getGlyphSet())
    font, glyph_set = fonts_cache[size]
    if glyph not in glyph_set:
        return None
    g = glyph_set[glyph]
    pen = BoundsPen(glyph_set)
    g.draw(pen)
    bbox = pen.bounds
    return {
        "advance": g.width,
        "bbox": list(bbox) if bbox else None,
        "units-per-em": font["head"].unitsPerEm,
    }


def gather_metrics(counts, tfm_cache, otf_cache):
    # Collect the (family, size) pairs actually needed.
    needed = sorted({(family, size) for family, _slot, _glyph, size in counts})
    for family, size in needed:
        key = (family, size)
        if key not in tfm_cache:
            tfm_path = TFM_DIR / f"{family}{size}.tfm"
            tfm_cache[key] = (tftopl_char_info(tfm_path)
                              if tfm_path.exists() else {})
    glyph_metrics = {}
    otf_fonts = {}
    for family, slot, glyph, size in counts:
        info = tfm_cache[(family, size)].get(slot)
        tfm = info["metrics"] if info is not None else None
        otf_key = (size, glyph)
        if otf_key not in otf_cache:
            otf_cache[otf_key] = otf_metrics(size, glyph, otf_fonts)
        glyph_metrics[(family, slot, glyph, size)] = {
            "tfm": ({"advance": tfm[0], "height": tfm[1],
                     "depth": tfm[2], "italic": tfm[3]}
                    if tfm is not None else None),
            "otf": otf_cache[otf_key],
        }
    return glyph_metrics



def attach_tfm_chain_commands(glyph_entries, commands_by_slot, tfm_cache,
                              encodings):
    r"""Label large variants and extensible pieces from their TFM base chain.

    The MnSymbol .sty declares commands for a small delimiter/radical slot.
    TeX reaches the large variants through the TFM NEXTLARGER chain and the
    TOP/MID/BOT/REP pieces through the TFM VARCHAR record.  Those used glyphs
    have no direct \DeclareMathSymbol of their own.  Copy the base slot's
    command labels onto them and record the base in a VIA field.
    """
    structures = {}
    for (family, size), info in tfm_cache.items():
        parent_of = collections.defaultdict(set)
        piece_parents = collections.defaultdict(set)
        for code, charinfo in info.items():
            larger = charinfo.get("next_larger")
            if larger is not None:
                parent_of[larger].add(code)
            for piece in charinfo.get("varchar", ()):
                piece_parents[piece].add(code)
        structures[(family, size)] = (parent_of, piece_parents)

    linked = []
    for entry in glyph_entries:
        if entry["commands"]:
            continue
        derived = set()
        for size_text in entry["sizes"]:
            size = int(size_text)
            parent_of, piece_parents = structures.get(
                (entry["family"], size), ({}, {}))
            base_slots = set()

            def collect_ancestors(start_slot, seen):
                stack = [start_slot]
                while stack:
                    slot = stack.pop()
                    if slot in seen:
                        continue
                    seen.add(slot)
                    if (entry["family"], slot) in commands_by_slot:
                        base_slots.add(slot)
                    for parent in parent_of.get(slot, ()):
                        stack.append(parent)

            collect_ancestors(entry["slot"], set())
            for varchar_slot in piece_parents.get(entry["slot"], ()):
                collect_ancestors(varchar_slot, set())

            for base_slot in base_slots:
                base_glyph = encodings[entry["family"]][base_slot]
                for (command, cls, kind, source) in commands_by_slot[
                        (entry["family"], base_slot)]:
                    via = f"{entry['family']}:{base_slot}:{base_glyph}"
                    derived.add((command, cls, kind, source, via))
        if not derived:
            continue
        for command, cls, kind, source, via in sorted(derived):
            entry["commands"].append({
                "command": command,
                "class": cls,
                "kind": kind,
                "source": source,
                "via": via,
            })
        entry["commands"].sort(
            key=lambda item: (item["command"], item["class"], item["kind"],
                              item["source"], item.get("via", "")))
        entry["classes"] = sorted({item["class"] for item in entry["commands"]})
        entry["kinds"] = sorted({item["kind"] for item in entry["commands"]})
        linked.append({
            "family": entry["family"],
            "slot": entry["slot"],
            "glyph": entry["glyph"],
            "base-commands": sorted({
                item["via"] for item in entry["commands"]
                if item.get("via")
            }),
        })
    return linked


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pdf", default=str(DEFAULT_PDF))
    parser.add_argument("--out", default=str(DEFAULT_OUT))
    parser.add_argument("--no-verify", action="store_true",
                        help="skip the mutool stext count check")
    args = parser.parse_args()
    pdf_path = pathlib.Path(args.pdf)
    if not pdf_path.exists():
        raise SystemExit(f"PDF not found: {pdf_path}")

    encodings = {family: parse_encoding(family) for family in FAMILIES}
    command_entries, user_macros = parse_sty(encodings)

    pdf = pikepdf.open(pdf_path)
    extractor = InventoryExtractor(pdf, encodings)
    extractor.extract()

    # --- command labels indexed by (family, slot) ---
    commands_by_slot = collections.defaultdict(dict)
    for family, slot, command, cls, kind, source in command_entries:
        key = (family, slot)
        commands_by_slot[key][(command, cls, kind, source)] = None

    for user, disp, txt, kind in user_macros:
        for target in (disp, txt):
            for key, entries in commands_by_slot.items():
                for entry in list(entries):
                    if entry[0] == target:
                        entries[(user, entry[1], entry[2], kind)] = None

    # --- metrics ---
    tfm_cache = {}
    otf_cache = {}
    metrics = gather_metrics(extractor.counts, tfm_cache, otf_cache)

    # --- verification ---
    content_by_size = collections.Counter()
    for (_family, _slot, _glyph, size), count in extractor.counts.items():
        content_by_size[size] += count
    stext_by_size = None if args.no_verify else stext_counts(pdf_path)
    verification = None
    if stext_by_size is not None:
        verification = {
            "method": "mutool draw -F stext, non-space MnSymbol chars",
            "content_stream_counts": {str(k): v for k, v in
                                      sorted(content_by_size.items())},
            "stext_counts": {str(k): v for k, v in
                             sorted(stext_by_size.items())},
            "ok": all(content_by_size[k] == stext_by_size[k]
                      for k in set(content_by_size) | set(stext_by_size)),
        }

    # --- build glyph entries (one entry per family/slot/glyph) ---
    glyph_map = {}
    unmapped = []
    for (family, slot, glyph, size), count in extractor.counts.items():
        key = (family, slot, glyph)
        entry = glyph_map.get(key)
        if entry is None:
            command_list = []
            for command, cls, kind, source in commands_by_slot.get(
                    (family, slot), {}):
                command_list.append({
                    "command": command,
                    "class": cls,
                    "kind": kind,
                    "source": source,
                })
            command_list.sort(key=lambda item: (item["command"],
                                                item["class"],
                                                item["kind"],
                                                item["source"]))
            if not command_list:
                unmapped.append((family, slot, glyph))
            entry = {
                "family": family,
                "slot": slot,
                "glyph": glyph,
                "commands": command_list,
                "classes": sorted({item["class"] for item in command_list}),
                "kinds": sorted({item["kind"] for item in command_list}),
                "sizes": {},
                "total_count": 0,
                "pages": [],
            }
            glyph_map[key] = entry
        metric = metrics[(family, slot, glyph, size)]
        entry["sizes"][str(size)] = {
            "count": count,
            "tfm": metric["tfm"],
            "otf": metric["otf"],
        }
        entry["total_count"] += count
        entry["pages"] = sorted(set(entry["pages"]) |
                                extractor.pages[(family, slot, glyph, size)])
    glyph_entries = sorted(glyph_map.values(),
                           key=lambda entry: (entry["family"], entry["slot"],
                                              entry["glyph"]))
    for entry in glyph_entries:
        entry["sizes"] = dict(sorted(entry["sizes"].items(),
                                     key=lambda item: int(item[0])))

    chain_linked = attach_tfm_chain_commands(
        glyph_entries, commands_by_slot, tfm_cache, encodings)
    unmapped_after = [
        (entry["family"], entry["slot"], entry["glyph"])
        for entry in glyph_entries if not entry["commands"]
    ]

    # --- summaries ---
    family_summary = {}
    for family in sorted({e["family"] for e in glyph_entries}):
        family_entries = [e for e in glyph_entries if e["family"] == family]
        family_summary[family] = {
            "unique-glyphs": len(family_entries),
            "glyph-draws": sum(e["total_count"] for e in family_entries),
            "optical-sizes": sorted({int(s) for e in family_entries
                                     for s in e["sizes"]}),
            "classes": sorted({cls for e in family_entries
                               for cls in e["classes"]}),
        }
    size_summary = {}
    for size in sorted(content_by_size):
        entries = [e for e in glyph_entries if str(size) in e["sizes"]]
        pages = set()
        for e in entries:
            pages.update(extractor.pages[(e["family"], e["slot"],
                                          e["glyph"], size)])
        size_summary[str(size)] = {
            "glyph-draws": content_by_size[size],
            "unique-glyphs": len(entries),
            "families": sorted({e["family"] for e in entries}),
            "effective-pdf-sizes": sorted(
                x for x in extractor.effective_sizes.get(size, set())
                if x is not None),
            "pages": sorted(pages),
        }
    class_summary = collections.Counter()
    kind_summary = collections.Counter()
    class_glyph_counts = collections.Counter()
    kind_glyph_counts = collections.Counter()
    for entry in glyph_entries:
        classes = entry["classes"] or ["(none)"]
        for cls in classes:
            class_summary[cls] += entry["total_count"]
            class_glyph_counts[cls] += 1
        for kind in entry["kinds"]:
            kind_summary[kind] += entry["total_count"]
            kind_glyph_counts[kind] += 1

    metadata = {
        "pdf": str(pdf_path),
        "pdf-pages": len(pdf.pages),
        "method": (
            "pikepdf content streams -> per-font /Encoding /Differences -> "
            "MnSymbol*.enc slots; TFM metrics via tftopl, OTF metrics via "
            "fontTools; command labels from MnSymbol.sty"),
        "optical-sizes": sorted(content_by_size),
        "families": sorted(family_summary),
        "classes": {
            "glyph-counts": dict(sorted(class_glyph_counts.items())),
            "draw-counts": dict(sorted(class_summary.items())),
        },
        "kinds": {
            "glyph-counts": dict(sorted(kind_glyph_counts.items())),
            "draw-counts": dict(sorted(kind_summary.items())),
        },
        "glyphs-linked-via-tfm-chains": len(chain_linked),
        "tfm-chain-links": chain_linked,
        "font-resources": [
            {
                "base-font": info[0],
                "optical-size": info[1],
                "family": info[2],
                "candidates": info[3],
            }
            for info in sorted(extractor.font_resources.values(),
                               key=lambda item: (item[1] or 0, item[0], item[2] or ""))
        ],
        "ambiguous-font-resources": [
            {"base-font": info[0], "size": info[1], "candidates": info[3]}
            for info in extractor.font_resources.values()
            if info[2] is None or len(info[3]) > 1
        ],
        "available-font-files": sorted(
            p.name for p in OTF_DIR.glob("MnSymbol*.otf")),
        "verification": verification,
        "notes": [
            "Spaces are not glyph draws; mutool stext adds synthetic spaces for TJ spacing, so the stext non-space counts are the comparable number.",
            "The MnSymbolS A-Z entries are the package's default \\mathcal alphabet, which main_v1.pdf draws from MnSymbol.",
            "MnSymbol9/8/6 appear in smaller-text contexts throughout the paper (e.g. pages 1, 7, 12, and the appendix 42-47); the 10pt body math uses 10/7/5.",
            "TFM and OTF metrics differ slightly; use TFM metrics for TeX layout and OTF outlines/ink boxes for drawing.",
            "Some TFM depths are negative (e.g. plus at 10pt); the optional mode must preserve the real signed box metrics.",
            "No bold MnSymbol font appears in main_v1.pdf.",
            "Large delimiter variants and TOP/MID/BOT/REP pieces have no direct \\DeclareMathSymbol; their commands are inherited from the base slot through the TFM NEXTLARGER/VARCHAR chain and recorded with a via field.",
        ],
    }
    output = {
        "metadata": metadata,
        "size-summary": size_summary,
        "family-summary": family_summary,
        "glyphs": glyph_entries,
        "unmapped-used-glyphs": [
            {"family": family, "slot": slot, "glyph": glyph}
            for family, slot, glyph in unmapped_after
        ],
    }
    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(output, indent=2, ensure_ascii=False) + "\n",
                        encoding="utf-8")

    print(f"@@@ MnSymbol inventory: {len(glyph_entries)} used glyphs, "
          f"{sum(content_by_size.values())} glyph draws, "
          f"{len(pdf.pages)} pages")
    print("@@@ sizes: " + ", ".join(
        f"{size}: {size_summary[str(size)]['glyph-draws']} draws / "
        f"{size_summary[str(size)]['unique-glyphs']} glyphs"
        for size in sorted(content_by_size)))
    print("@@@ families: " + ", ".join(
        f"{family}: {family_summary[family]['glyph-draws']}"
        for family in sorted(family_summary)))
    if verification is not None:
        print(f"@@@ verification: ok={verification['ok']} "
              f"content={verification['content_stream_counts']} "
              f"stext={verification['stext_counts']}")
    print(f"@@@ TFM-chain-linked glyphs: {len(chain_linked)}")
    if unmapped_after:
        print(f"@@@ warning: {len(unmapped_after)} used glyphs have no command label: "
              + ", ".join(f"{f}:{s}:{g}" for f, s, g in unmapped_after))
    if metadata["ambiguous-font-resources"]:
        print("@@@ warning: ambiguous font resources: "
              + str(metadata["ambiguous-font-resources"]))
    print(f"@@@ wrote {out_path}")


if __name__ == "__main__":
    main()
