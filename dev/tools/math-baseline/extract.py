#!/usr/bin/env python3
"""Extract main_v1.tex math and build the default-font formula fixtures.

The benchmark never loads MnSymbol.  The formula-only fixture uses a
standalone document with a minimal default-font math preamble (amsmath,
amssymb, bm, physics) plus the paper's active \\newcommand definitions.
Packages that only affect the paper's figures/tables do not enter a formula
comparison and are deliberately not loaded.

The generated ``output/formulas.sexp`` is read by ``export-formulas.lisp``.
``output/tex/<id>.tex`` is compiled by ``compare.py`` (or by hand).  Both are
derived files and are ignored by git.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from datetime import datetime, timezone
from pathlib import Path

from preprocess import normalize_formula, parse_newcommands

HERE = Path(__file__).resolve().parent
DEFAULT_SOURCE = Path("/home/crf/Projects/gtempo/paper13/draft/main_v1.tex")
DEFAULT_OUT = HERE / "output"
REF_SIZE = 10
SCRIPT_SIZE = 7
SCRIPTSCRIPT_SIZE = 5

DISPLAY_ENV = re.compile(r"\\begin\{equation\}(.*?)\\end\{equation\}", re.S)
LABEL = re.compile(r"\\label\{[^{}]*\}")
ENV_NAME = re.compile(r"\\begin\{([^{}]+)\}")
TIKZPICTURE = re.compile(
    r"\\begin\{tikzpicture\}.*?\\end\{tikzpicture\}", re.S)


def mask_comments(text: str) -> str:
    """Return TEXT with comments blanked, preserving length and line numbers."""
    out = list(text)
    i = 0
    while i < len(out):
        char = out[i]
        if char == "\\":
            i += 2
        elif char == "%":
            while i < len(out) and out[i] != "\n":
                out[i] = " "
                i += 1
        else:
            i += 1
    return "".join(out)


def line_number(text: str, position: int) -> int:
    return text.count("\n", 0, position) + 1


def clean_body(body: str) -> str:
    return LABEL.sub("", body).strip()


def lisp_string(value: str) -> str:
    """Emit a one-line Common Lisp string."""
    value = value.replace("\r", " ").replace("\n", " ").replace("\t", " ")
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_fixture(
    out: Path,
    identifier: str,
    style: str,
    body: str,
) -> str:
    """Write one standalone default-font fixture; return its relative path."""
    if style == "display":
        # standalone's content is typeset in a varwidth/horizontal context;
        # display math is selected with \displaystyle instead of an equation
        # environment (equation*/\[...\] fail there).  gathered, matrices and
        # cases remain legal inside this math group.
        #
        # amsmath's split is the one environment that additionally requires
        # an outer equation; aligned is its inline-safe equivalent and is
        # what the eikonal importer uses for split too.
        baseline_body = body.replace("\\begin{split}", "\\begin{aligned}").replace(
            "\\end{split}", "\\end{aligned}")
        maths = "$\\displaystyle " + baseline_body + "$"
    elif style == "inline":
        maths = "$\\textstyle " + body + "$"
    else:
        raise ValueError(f"unknown style: {style}")
    fixture = (
        "\\documentclass[border=20pt]{standalone}\n"
        "\\input{preamble}\n"
        f"\\DeclareMathSizes{{{REF_SIZE}}}{{{REF_SIZE}}}"
        f"{{{SCRIPT_SIZE}}}{{{SCRIPTSCRIPT_SIZE}}}\n"
        "\\begin{document}\n"
        f"\\fontsize{{{REF_SIZE}}}{{{REF_SIZE + 2}}}\\selectfont\n"
        "\\newsavebox\\mfbox\n"
        "\\sbox\\mfbox{" + maths + "}\n"
        "\\typeout{MF2-WIDTH=\\the\\wd\\mfbox}\n"
        "\\typeout{MF2-HEIGHT=\\the\\ht\\mfbox}\n"
        "\\typeout{MF2-DEPTH=\\the\\dp\\mfbox}\n"
        "\\usebox\\mfbox\n"
        "\\end{document}\n"
    )
    path = out / "tex" / f"{identifier}.tex"
    path.write_text(fixture, encoding="utf-8")
    return str(path.relative_to(out))


def minimal_preamble(paper_macros: dict[str, tuple[int, str]]) -> str:
    """Math-only preamble: default fonts, math packages, paper macros.

    Loading the paper's figure/animation/hyperref packages for a formula-only
    PDF is unnecessary and makes every standalone compile an order of
    magnitude slower.  The packages below are the ones that define math
    semantics used by the source formulas; the paper's own newcommands are
    copied verbatim.
    """
    lines = [
        "\\usepackage{amsmath}",
        "\\usepackage{amssymb}",
        "\\usepackage{bm}",
        "\\usepackage{physics}",
    ]
    for name, (arity, body) in paper_macros.items():
        argument = f"[{arity}]" if arity else ""
        lines.append(f"\\newcommand{{\\{name}}}{argument}{{{body}}}")
    return "\n".join(lines) + "\n"


def extract(source: Path) -> dict:
    raw = source.read_text(encoding="utf-8")
    masked = mask_comments(raw)
    paper_macros = parse_newcommands(masked.split("\\begin{document}", 1)[0])
    body_start = masked.find("\\begin{document}")
    if body_start < 0:
        raise ValueError("source has no \\begin{document}")
    document_body = masked[body_start:]

    def normalize(body: str) -> tuple[str | None, str | None, list[str], list[str]]:
        try:
            expanded, used, approximations = normalize_formula(body, paper_macros)
            return expanded, None, used, approximations
        except Exception as error:  # noqa: BLE001 - recorded in the manifest
            return None, str(error), [], []

    def add_normalization(item: dict) -> None:
        expanded, error, used, approximations = normalize(item["body"])
        item["eikonal_body"] = expanded
        item["eikonal_error"] = error
        item["macro_expansions"] = used
        item["approximations"] = approximations

    display = []
    display_spans = []
    for match in DISPLAY_ENV.finditer(document_body):
        formula_body = clean_body(match.group(1))
        if not formula_body:
            continue
        display_spans.append(match.span())
        item = {
            "id": f"eq-{len(display):04d}",
            "index": len(display),
            "line": line_number(masked, body_start + match.start()),
            "environment": "equation",
            "nested_environments": sorted(set(ENV_NAME.findall(formula_body))),
            "body": formula_body,
        }
        add_normalization(item)
        display.append(item)

    # Blank the equation bodies before scanning for inline dollars; their
    # content is not inline math and may contain dollars in text macros.
    inline_text = list(document_body)
    for start, end in display_spans:
        for i in range(start, end):
            if inline_text[i] != "\n":
                inline_text[i] = " "
    # TikZ node labels are drawing annotations, often with \foreach variables
    # that are not LaTeX math macros.  They are not formula sources.
    for match in TIKZPICTURE.finditer(document_body):
        for i in range(match.start(), match.end()):
            if inline_text[i] != "\n":
                inline_text[i] = " "
    inline_text = "".join(inline_text)

    inline = []
    i = 0
    while i < len(inline_text):
        if inline_text[i] == "\\":
            i += 2
            continue
        if inline_text[i] != "$":
            i += 1
            continue
        j = i + 1
        while j < len(inline_text):
            if inline_text[j] == "\\":
                j += 2
            elif inline_text[j] == "$":
                break
            else:
                j += 1
        if j >= len(inline_text):
            break
        formula_body = inline_text[i + 1 : j].strip()
        if formula_body:
            item = {
                "id": f"inl-{len(inline):04d}",
                "index": len(inline),
                "line": line_number(masked, body_start + i),
                "environment": None,
                "nested_environments": sorted(set(ENV_NAME.findall(formula_body))),
                "body": formula_body,
            }
            add_normalization(item)
            inline.append(item)
        i = j + 1

    return {
        "source": {
            "path": str(source),
            "sha256": hashlib.sha256(raw.encode("utf-8")).hexdigest(),
            "extracted_at": datetime.now(timezone.utc).isoformat(),
        },
        "reference": {
            "engine": "pdflatex",
            "documentclass": "standalone",
            "preamble": "minimal math packages + active paper newcommands",
            "atomic_environment_rewrites": ["split -> aligned"],
            "math_fonts": "Computer Modern (default)",
            "excluded_packages": ["MnSymbol"],
            "base_size_pt": REF_SIZE,
            "math_sizes_pt": [REF_SIZE, SCRIPT_SIZE, SCRIPTSCRIPT_SIZE],
        },
        "display": display,
        "inline": inline,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args()

    source = args.source.expanduser().resolve()
    out = args.out.expanduser().resolve()
    if not source.is_file():
        parser.error(f"source does not exist: {source}")
    out.mkdir(parents=True, exist_ok=True)
    for name in ("tex", "baseline", "eikonal"):
        (out / name).mkdir(exist_ok=True)

    manifest = extract(source)
    (out / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    (out / "source.sha256").write_text(
        manifest["source"]["sha256"] + "  " + str(source) + "\n", encoding="utf-8"
    )

    (out / "tex" / "preamble.tex").write_text(
        minimal_preamble(parse_newcommands(
            mask_comments(source.read_text(encoding="utf-8")).split(
                "\\begin{document}", 1)[0])),
        encoding="utf-8")

    sexp = []
    for formula in manifest["display"]:
        if formula["eikonal_body"] is None:
            continue
        sexp.append(
            "("
            + lisp_string(formula["id"])
            + " :display "
            + lisp_string(formula["eikonal_body"])
            + ")"
        )
        write_fixture(out, formula["id"], "display", formula["body"])
    for formula in manifest["inline"]:
        if formula["eikonal_body"] is None:
            continue
        sexp.append(
            "("
            + lisp_string(formula["id"])
            + " :inline "
            + lisp_string(formula["eikonal_body"])
            + ")"
        )
        write_fixture(out, formula["id"], "inline", formula["body"])
    (out / "formulas.sexp").write_text(
        "(\n" + "\n".join(sexp) + "\n)\n", encoding="utf-8")

    # The scale reference is deliberately not part of the source corpus.
    write_fixture(out, "ref-x", "display", "x")
    (out / "references.sexp").write_text(
        "(\n(" + lisp_string("ref-x") + " :display " + lisp_string("x") + ")\n)\n",
        encoding="utf-8",
    )

    failed = sum(formula["eikonal_error"] is not None
                 for formula in manifest["display"] + manifest["inline"])
    print(
        f"source: {source}\n"
        f"sha256: {manifest['source']['sha256']}\n"
        f"display: {len(manifest['display'])}  inline: {len(manifest['inline'])}\n"
        f"normalization failures: {failed}\n"
        f"out: {out}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
