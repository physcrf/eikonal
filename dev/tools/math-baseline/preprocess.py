#!/usr/bin/env python3
"""Normalize paper-local and physics macros for the eikonal side of MF2.

The reference PDF keeps the source macros (it is compiled from .tex), while
eikonal's LaTeX importer only sees a formula string.  This module expands the
paper's \\newcommand definitions and the physics-package macros used by
main_v1.tex into plain LaTeX that the importer already understands.

It is a benchmark normalizer, not a general TeX macro engine.  Its expansions
are recorded in the manifest so differences caused by normalization remain
auditable.
"""
from __future__ import annotations

import re

LETTERS = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ@")

NEWCOMMAND = re.compile(
    r"\\newcommand\s*\{\\([A-Za-z@]+)\}\s*(?:\[(\d+)\])?\s*\{"
)


def read_command(text: str, position: int) -> tuple[str, int]:
    """Read a control sequence at POSITION (which must be a backslash)."""
    if position + 1 >= len(text):
        return "", position + 1
    if text[position + 1] in LETTERS:
        end = position + 1
        while end < len(text) and text[end] in LETTERS:
            end += 1
        return text[position + 1:end], end
    return text[position + 1], position + 2


def matching_brace(text: str, start: int) -> int:
    """Return the index just after the brace group starting at START."""
    if text[start] != "{":
        raise ValueError(f"expected '{{' at {start}: {text[start:start + 20]!r}")
    depth = 1
    i = start + 1
    while i < len(text):
        char = text[i]
        if char == "\\":
            i += 2
            continue
        if char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise ValueError("unbalanced brace group")


def parse_newcommands(preamble: str) -> dict[str, tuple[int, str]]:
    """Parse simple \\newcommand{\\name}[n]{body} definitions from PREAMBLE."""
    macros: dict[str, tuple[int, str]] = {}
    for match in NEWCOMMAND.finditer(preamble):
        opening = match.end() - 1
        try:
            end = matching_brace(preamble, opening)
        except ValueError:
            continue
        arity = int(match.group(2) or 0)
        macros[match.group(1)] = (arity, preamble[opening + 1:end - 1])
    return macros


def read_argument(text: str, position: int) -> tuple[str, int]:
    """Read one undelimited TeX argument (a brace group, command. or char)."""
    while position < len(text) and text[position].isspace():
        position += 1
    if position >= len(text):
        return "", position
    if text[position] == "{":
        end = matching_brace(text, position)
        return text[position + 1:end - 1], end
    if text[position] == "\\":
        name, end = read_command(text, position)
        return text[position:end], end
    return text[position], position + 1


def substitute(body: str, arguments: list[str]) -> str:
    """Substitute #n arguments, keeping them as groups.

    A string-level expander loses TeX's token boundaries: a control word
    followed by an argument beginning with a letter (for example
    ``\\langle#1``) would read as one longer command.  Grouping every
    substituted argument preserves its boundary for the next parser.
    """
    def replace(match: re.Match[str]) -> str:
        index = int(match.group(1))
        if index <= len(arguments):
            return "{" + arguments[index - 1] + "}"
        return match.group(0)

    return re.sub(r"#([1-9])", replace, body)


def expand_macros(
    text: str,
    macros: dict[str, tuple[int, str]],
    *,
    used: set[str] | None = None,
    depth: int = 0,
    max_depth: int = 80,
) -> str:
    """Expand MACROS recursively in TEXT."""
    if depth > max_depth:
        raise ValueError(f"macro expansion exceeded depth {max_depth}")
    out: list[str] = []
    i = 0
    while i < len(text):
        char = text[i]
        if char != "\\":
            out.append(char)
            i += 1
            continue
        name, after = read_command(text, i)
        entry = macros.get(name)
        if entry is None:
            out.append(text[i:after])
            i = after
            continue
        if used is not None:
            used.add(name)
        arity, body = entry
        arguments: list[str] = []
        pos = after
        for _ in range(arity):
            argument, pos = read_argument(text, pos)
            arguments.append(argument)
        replacement = substitute(body, arguments)
        out.append(expand_macros(replacement, macros, used=used,
                                 depth=depth + 1, max_depth=max_depth))
        i = pos
    return "".join(out)


def normalize_rm(text: str) -> str:
    """Turn the paper's literal ``{\\rm ...}`` groups into ``{\\mathrm{...}}``.

    main_v1.tex uses TeX's old font switch only inside braces (usually in
    macro definitions).  The importer understands \\mathrm but not the switch.
    """
    out: list[str] = []
    i = 0
    while i < len(text):
        if text[i] == "\\":
            _, end = read_command(text, i)
            out.append(text[i:end])
            i = end
            continue
        if text[i] != "{":
            out.append(text[i])
            i += 1
            continue
        end = matching_brace(text, i)
        inner = text[i + 1:end - 1]
        match = re.match(r"\s*\\rm(?![A-Za-z])\s*", inner)
        if match:
            out.append("{\\mathrm{" + normalize_rm(inner[match.end():]) + "}}")
        else:
            out.append("{" + normalize_rm(inner) + "}")
        i = end
    return "".join(out)


def normalize_unbraced_alphabets(text: str) -> str:
    """Add braces to the importer's one-token math-alphabet arguments.

    LaTeX accepts ``\\mathrm W`` for a single token, while the importer's
    text-like command path expects a raw group.  Only a single ASCII letter
    is rewritten; already braced arguments are untouched.
    """
    pattern = re.compile(
        r"\\(mathrm|mathsf|mathtt|operatorname)(?![A-Za-z])\s*"
        r"([A-Za-z])(?![A-Za-z])"
    )
    return pattern.sub(lambda match: "\\" + match.group(1) + "{" + match.group(2) + "}",
                       text)


def normalize_unsupported_commands(text: str) -> tuple[str, list[str]]:
    """Apply the remaining main_v1.tex approximation, explicitly.

    \\negmedspace is replaced by eikonal's closest existing spacing atom, \\!
    (negative thin).  It is recorded in the manifest so the comparison does not
    silently pretend the layout is exact.  \\hphantom is now imported natively.
    """
    out: list[str] = []
    i = 0
    approximations: set[str] = set()
    while i < len(text):
        if text[i] != "\\":
            out.append(text[i])
            i += 1
            continue
        name, end = read_command(text, i)
        if name == "negmedspace":
            out.append("\\!")
            approximations.add("negmedspace-as-negative-thin")
            i = end
            continue
        out.append(text[i:end])
        i = end
    return "".join(out), sorted(approximations)


def normalize_formula(body: str, paper_macros: dict[str, tuple[int, str]]) -> tuple[str, list[str], list[str]]:
    """Expand the paper's local macros and normalize font switches."""
    used: set[str] = set()
    expanded = expand_macros(body, paper_macros, used=used)
    expanded = normalize_rm(expanded)
    expanded = normalize_unbraced_alphabets(expanded)
    expanded, approximations = normalize_unsupported_commands(expanded)
    leftover = [name for name in paper_macros if re.search(r"\\" + re.escape(name) + r"(?![A-Za-z])", expanded)]
    if leftover:
        raise ValueError(f"paper macros left unexpanded: {sorted(set(leftover))}")
    return expanded, sorted(used), approximations
