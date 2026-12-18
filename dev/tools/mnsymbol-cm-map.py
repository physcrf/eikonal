#!/usr/bin/env python3
"""Generate the MF1 MnSymbol <-> eikonal CM slot mapping.

Pipeline:
  1. mnsymbol-command-list.py: filter the inventory's MnSymbol commands to
     commands actually used by main_v1.tex (plus manual source spellings).
  2. mnsymbol-parse-commands.lisp: parse every command through the real eikonal
     LaTeX importer and read the resulting TeX box char nodes.
  3. This script classifies each glyph:
       simple / fallback  CM family/code -> MnSymbol simple glyph
       big-op             cmex text/display code -> MnSymbolF text/display
       fence-base         small CM delimiter -> MnSymbolE base
       radical-base       small CM radical -> MnSymbolE radical base
       alphabet           cmr Unicode script code -> MnSymbolS A-Z
       composite          command yields multiple eikonal char nodes; needs a
                          mode-specific noad/big-op substitution
       no-source-command  not reachable from a source command (large variants,
                          extensible pieces, ...)
  and writes:
       documentation/tasks/MF1-mnsymbol-cm-map.json  (full, auditable data)
       code/math/mnsymbol-slot-map.lisp              (runtime maps)

Run from the repository root:
    python3 dev/tools/mnsymbol-cm-map.py            # refresh + write
    python3 dev/tools/mnsymbol-cm-map.py --no-refresh
"""
from __future__ import annotations

import argparse
import collections
import json
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
INVENTORY = ROOT / "documentation/tasks/MF1-mnsymbol-usage.json"
COMMANDS = ROOT / ".scratch/mnsymbol-commands.tsv"
CODES = ROOT / ".scratch/mnsymbol-command-codes.tsv"
OUT_JSON = ROOT / "documentation/tasks/MF1-mnsymbol-cm-map.json"
OUT_LISP = ROOT / "code/math/mnsymbol-slot-map.lisp"

# The script directory is sys.path[0] when run as a script; make the manual
# table importable even if invoked from another cwd.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from mnsymbol_manual import MANUAL_SOURCE_COMMANDS  # noqa: E402

SIMPLE_FAMILIES = ("MnSymbolA", "MnSymbolC", "MnSymbolD")
CATEGORY_ORDER = [
    "simple", "big-op", "fence-base", "radical-base", "alphabet",
    "composite", "no-source-command", "other", "unparsed",
]


def refresh():
    subprocess.run([sys.executable, str(ROOT / "dev/tools/mnsymbol-command-list.py")],
                   cwd=ROOT, check=True)
    env = os.environ.copy()
    env["MN_COMMAND_IN"] = str(COMMANDS)
    env["MN_COMMAND_OUT"] = str(CODES)
    subprocess.run(
        ["sbcl", "--non-interactive", "--disable-debugger",
         "--load", str(ROOT / "dev/tools/mnsymbol-parse-commands.lisp")],
        cwd=ROOT, env=env, check=True,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def read_commands():
    table = collections.OrderedDict()
    for line in COMMANDS.read_text(encoding="utf-8").splitlines():
        if "\t" not in line:
            continue
        key, command = line.split("\t", 1)
        table.setdefault(key, []).append(command)
    return table


def read_code_sequences():
    """Return ({(key, style): [sequence, ...]}, [(key, style, error)], duplicate-count)."""
    current = collections.defaultdict(list)
    sequences = collections.defaultdict(list)
    errors = []
    rows = 0
    with CODES.open(encoding="utf-8") as handle:
        for line in handle:
            fields = line.rstrip("\n").split("\t")
            if len(fields) < 3:
                continue
            key, style = fields[0], fields[1].lower()
            if fields[2] == "ERROR":
                errors.append((key, style, "\t".join(fields[3:])))
                continue
            if len(fields) < 6:
                continue
            index = int(fields[2])
            font = fields[3]
            family = int(fields[4])
            code = int(fields[5])
            rows += 1
            if index == 0 and current[(key, style)]:
                sequences[(key, style)].append(current[(key, style)])
                current[(key, style)] = []
            current[(key, style)].append((font, family, code))
    for (key, style), sequence in current.items():
        if sequence:
            sequences[(key, style)].append(sequence)
    return sequences, errors, rows


def node_record(sequence):
    return ["%s %d %d" % node for node in sequence]


def classify(family, glyph, display, inline):
    """Return (category, payload)."""
    if display == inline and len(display) == 1:
        font, cfam, ccode = display[0]
        node = {"font": font, "family": cfam, "code": ccode}
        if family in SIMPLE_FAMILIES and cfam in (0, 1, 2):
            return "simple", node
        if family == "MnSymbolS" and cfam == 0:
            return "alphabet", node
        if family == "MnSymbolE" and cfam in (0, 1, 2):
            if glyph.startswith("radical"):
                return "radical-base", node
            return "fence-base", node
        if family == "MnSymbolF" and cfam == 3:
            return "big-op", dict(node, style="text")
        return "other", dict(node, kind="single-equal")
    if (len(display) == 1 and len(inline) == 1
            and display != inline):
        dfont, dfam, dcode = display[0]
        ifont, ifam, icode = inline[0]
        if (family == "MnSymbolF" and dfam == 3 and ifam == 3):
            style = "display" if ".disp" in glyph else "text"
            chosen = (dfont, dfam, dcode) if style == "display" else (
                ifont, ifam, icode)
            return "big-op", {"font": chosen[0], "family": chosen[1],
                               "code": chosen[2], "style": style}
        return "composite", {"display": display, "inline": inline}
    if len(display) > 1 or len(inline) > 1:
        return "composite", {"display": display, "inline": inline}
    return "unparsed", {"display": display, "inline": inline}


def aggregate(entries, key, target, command):
    target = tuple(target)
    if target not in entries:
        entries[target] = {"commands": []}
    if command not in entries[target]["commands"]:
        entries[target]["commands"].append(command)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-refresh", action="store_true",
                        help="reuse the existing command/code TSVs")
    args = parser.parse_args()
    if not args.no_refresh:
        refresh()

    inventory = json.loads(INVENTORY.read_text(encoding="utf-8"))
    inventory_by_key = {
        f"{g['family']}:{g['slot']}:{g['glyph']}": g
        for g in inventory["glyphs"]
    }
    commands = read_commands()
    sequences, errors, rows = read_code_sequences()

    maps = {name: {} for name in CATEGORY_ORDER}
    composites = collections.OrderedDict()
    glyph_categories = {}
    conflicts = []
    misaligned = []

    for key, glyph_commands in commands.items():
        meta = inventory_by_key.get(key)
        if meta is None:
            continue
        family, slot, glyph = meta["family"], meta["slot"], meta["glyph"]
        display_seqs = sequences.get((key, "display"), [])
        inline_seqs = sequences.get((key, "inline"), [])
        if len(display_seqs) != len(glyph_commands) or len(inline_seqs) != len(glyph_commands):
            misaligned.append({
                "key": key,
                "commands": glyph_commands,
                "display-sequences": len(display_seqs),
                "inline-sequences": len(inline_seqs),
            })
        for index, command in enumerate(glyph_commands):
            if index >= len(display_seqs) or index >= len(inline_seqs):
                continue
            display = display_seqs[index]
            inline = inline_seqs[index]
            category, payload = classify(family, glyph, display, inline)
            glyph_categories.setdefault(key, set()).add(category)
            if category in ("simple", "big-op", "fence-base",
                            "radical-base", "alphabet"):
                cfam, ccode = payload["family"], payload["code"]
                target = (cfam, ccode, family, slot, glyph)
                if category == "big-op":
                    target = target + (payload["style"],)
                entry = maps[category].setdefault(
                    target, {"commands": []})
                if command not in entry["commands"]:
                    entry["commands"].append(command)
            elif category == "composite":
                entry = composites.setdefault(key, {
                    "family": family,
                    "slot": slot,
                    "glyph": glyph,
                    "commands": [],
                    "variants": [],
                })
                if command not in entry["commands"]:
                    entry["commands"].append(command)
                variant = {
                    "command": command,
                    "display": node_record(display),
                    "inline": node_record(inline),
                }
                if variant not in entry["variants"]:
                    entry["variants"].append(variant)
            elif category == "no-source-command":
                pass
            elif category == "unparsed":
                maps["unparsed"].setdefault(
                    (family, slot, glyph), {"commands": []})
                if command not in maps["unparsed"][(family, slot, glyph)]["commands"]:
                    maps["unparsed"][(family, slot, glyph)]["commands"].append(command)
            else:
                maps["other"].setdefault(
                    (family, slot, glyph), {"commands": []})
                if command not in maps["other"][(family, slot, glyph)]["commands"]:
                    maps["other"][(family, slot, glyph)]["commands"].append(command)

    # Inventory glyphs not reachable from the source command list.
    no_source = []
    for key, meta in inventory_by_key.items():
        if key not in commands:
            no_source.append({
                "family": meta["family"],
                "slot": meta["slot"],
                "glyph": meta["glyph"],
                "key": key,
            })

    # Detect CM slots claimed by more than one MnSymbol glyph in a map.
    for category in ("simple", "big-op", "fence-base", "radical-base", "alphabet"):
        by_slot = collections.defaultdict(set)
        for target in maps[category]:
            by_slot[(target[0], target[1])].add(target[2:])
        for cm_slot, targets in by_slot.items():
            if len(targets) > 1:
                conflicts.append({
                    "category": category,
                    "cm-family": cm_slot[0],
                    "cm-code": cm_slot[1],
                    "targets": sorted(targets),
                })

    def render_map(name, entries, fields):
        result = []
        for target in sorted(entries, key=lambda t: (t[0], t[1], t[2], t[3], t[4])):
            glyph_commands = entries[target]["commands"]
            result.append({
                "cm-family": target[0],
                "cm-code": target[1],
                "mn-family": target[2],
                "mn-slot": target[3],
                "glyph": target[4],
                **({"style": target[5]} if len(target) > 5 else {}),
                "commands": glyph_commands,
            })
        return result

    simple_entries = render_map("simple", maps["simple"], 5)
    bigop_entries = render_map("big-op", maps["big-op"], 5)
    fence_entries = render_map("fence-base", maps["fence-base"], 5)
    radical_entries = render_map("radical-base", maps["radical-base"], 5)
    alphabet_entries = render_map("alphabet", maps["alphabet"], 5)
    other_entries = [
        {"family": f, "slot": s, "glyph": g, "commands": e["commands"]}
        for (f, s, g), e in sorted(maps["other"].items())
    ]
    unparsed_entries = [
        {"family": f, "slot": s, "glyph": g, "commands": e["commands"]}
        for (f, s, g), e in sorted(maps["unparsed"].items())
    ]
    all_lists = {
        "simple": simple_entries,
        "big-op": bigop_entries,
        "fence-base": fence_entries,
        "radical-base": radical_entries,
        "alphabet": alphabet_entries,
        "composite": list(composites.values()),
        "no-source-command": no_source,
        "other": other_entries,
        "unparsed": unparsed_entries,
    }
    full = {
        "metadata": {
            "inventory": str(INVENTORY.relative_to(ROOT)),
            "source": "/home/crf/Projects/gtempo/paper13/draft/main_v1.tex",
            "method": (
                "source command list -> eikonal LaTeX parser -> real TeX box "
                "char nodes; classify by MnSymbol family and eikonal CM slot"),
            "manual-source-commands": MANUAL_SOURCE_COMMANDS,
            "counts": {name: len(all_lists[name]) for name in CATEGORY_ORDER},
            "composite-glyphs": len(composites),
            "no-source-glyphs": len(no_source),
            "parse-rows": rows,
            "parse-errors": errors,
            "misaligned": misaligned,
            "slot-conflicts": conflicts,
        },
        "simple": simple_entries,
        "fallback": [entry for entry in simple_entries
                     if entry["cm-family"] == 0],
        "big-op": bigop_entries,
        "fence-base": fence_entries,
        "radical-base": radical_entries,
        "alphabet": alphabet_entries,
        "composite": list(composites.values()),
        "no-source-command": no_source,
        "other": other_entries,
        "unparsed": unparsed_entries,
    }
    OUT_JSON.write_text(json.dumps(full, indent=2, ensure_ascii=False) + "\n",
                        encoding="utf-8")

    # Runtime Lisp data.
    def lisp_quote_commands(cmds):
        return "(" + " ".join('"%s"' % c.replace("\\", "\\\\")
                              for c in cmds) + ")"

    def lisp_entry(entry, style=False):
        mn = '("%s" %d "%s")' % (entry["mn-family"], entry["mn-slot"],
                                  entry["glyph"])
        base = "(%d %d %s %s)" % (entry["cm-family"], entry["cm-code"], mn,
                                  lisp_quote_commands(entry["commands"]))
        if style:
            return "(%d %d %s %s %s)" % (
                entry["cm-family"], entry["cm-code"], mn, entry["style"],
                lisp_quote_commands(entry["commands"]))
        return base

    def write_lisp_map(out, name, entries, style=False):
        out.write("(defparameter %s\n  '(\n" % name)
        for entry in entries:
            out.write("    %s\n" % lisp_entry(entry, style=style))
        out.write("    ))\n\n")

    with OUT_LISP.open("w", encoding="utf-8") as out:
        out.write(";;;; mnsymbol-slot-map.lisp — generated by dev/tools/mnsymbol-cm-map.py\n")
        out.write(";;;; eikonal CM (family, code) -> MnSymbol glyph mappings.\n")
        out.write(";;;; CM family 0=cmr 1=cmmi 2=cmsy 3=cmex.  Do not edit by hand.\n\n")
        out.write("(in-package #:eikonal.math)\n\n")
        write_lisp_map(out, "*mnsymbol-simple-slot-map*", full["simple"])
        write_lisp_map(out, "*mnsymbol-fallback-slot-map*", full["fallback"])
        write_lisp_map(out, "*mnsymbol-bigop-slot-map*", full["big-op"],
                       style=True)
        write_lisp_map(out, "*mnsymbol-fence-base-slot-map*", full["fence-base"])
        write_lisp_map(out, "*mnsymbol-radical-base-slot-map*",
                       full["radical-base"])
        write_lisp_map(out, "*mnsymbol-alphabet-slot-map*", full["alphabet"])

    print("@@@ wrote", OUT_JSON.relative_to(ROOT))
    print("@@@ wrote", OUT_LISP.relative_to(ROOT))
    for category in CATEGORY_ORDER:
        print(f"@@@ {category}: {full['metadata']['counts'][category]}")
    print(f"@@@ composite glyphs: {len(composites)}; "
          f"no-source glyphs: {len(no_source)}; "
          f"parse errors: {len(errors)}; misaligned: {len(misaligned)}; "
          f"slot conflicts: {len(conflicts)}")


if __name__ == "__main__":
    main()
