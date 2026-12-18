#!/usr/bin/env python3
"""Build the source-command list for the MnSymbol used glyphs.

For every direct (non-via) command in the MF1 glyph inventory, keep only
commands that actually occur in main_v1.tex (a control sequence, a control
symbol, or a single math character).  Internal MnSymbol aliases that the paper
does not use (\\minus, \\dsum, \\less, ...) are dropped here.  The output TSV is
key<TAB>command and is consumed by mnsymbol-parse-commands.lisp.
"""
from __future__ import annotations

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]
INVENTORY = ROOT / "documentation/tasks/MF1-mnsymbol-usage.json"
SOURCE = pathlib.Path("/home/crf/Projects/gtempo/paper13/draft/main_v1.tex")
OUT = ROOT / ".scratch/mnsymbol-commands.tsv"

# Bare < and > are relations in eikonal (cmmi 60/62), while MnSymbol.sty also
# names them as the angle-bracket delimiters.  The source uses \langle/\rangle
# for the delimiters and < / > for the relations, so do not let the relation
# commands claim the MnSymbolE angle glyphs.
EXCLUDE_COMMANDS = {
    "MnSymbolE:96:uni27E8": {"<"},
    "MnSymbolE:101:uni27E9": {">"},
}

# Manual source spellings/components live in mnsymbol_manual.py so the mapping
# generator can record the same list in its metadata.
from mnsymbol_manual import MANUAL_SOURCE_COMMANDS as MANUAL


def main():
    text = SOURCE.read_text(encoding="utf-8", errors="ignore")
    control_names = set(re.findall(r"\\([A-Za-z@]+)", text))
    rows = []
    seen = set()
    inventory = json.loads(INVENTORY.read_text(encoding="utf-8"))
    for glyph in inventory["glyphs"]:
        key = f"{glyph['family']}:{glyph['slot']}:{glyph['glyph']}"
        for entry in glyph["commands"]:
            if entry.get("via"):
                continue
            command = entry["command"]
            if command in EXCLUDE_COMMANDS.get(key, ()):
                continue
            present = False
            if command.startswith("\\mathcal"):
                present = "mathcal" in control_names
            elif command.startswith("\\"):
                rest = command[1:]
                match = re.match(r"[A-Za-z@]+", rest)
                if match:
                    present = match.group(0) in control_names
                else:
                    present = command in text
            elif len(command) == 1:
                present = command in text
            if not present:
                continue
            mark = (key, command)
            if mark in seen:
                continue
            seen.add(mark)
            rows.append(mark)
        for command in MANUAL.get(key, ()):
            mark = (key, command)
            if mark in seen:
                continue
            seen.add(mark)
            rows.append(mark)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w", encoding="utf-8") as out:
        for key, command in rows:
            out.write(f"{key}\t{command}\n")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(rows)} commands, "
          f"{len({k for k, _ in rows})} glyphs")


if __name__ == "__main__":
    main()
