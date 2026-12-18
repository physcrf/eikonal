#!/usr/bin/env python3
"""Check generated MnSymbol data against the main_v1.pdf inventory.

The MF1 inventory records every MnSymbol glyph/size actually drawn by
main_v1.pdf (TFM metrics and OTF advance/bbox).  The generated Lisp data in
code/math/typesetting/mnsymbol-data.lisp must cover every one of those entries
at the same 5-10pt optical design, or the optional mode would silently draw the
wrong metrics/outline for a glyph the paper uses.
"""
from __future__ import annotations

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
USAGE = ROOT / "documentation/tasks/MF1-mnsymbol-usage.json"
DATA = ROOT / "code/math/typesetting/mnsymbol-data.lisp"

# A design-size em is size*65536 scaled points, and the inventory gives TFM
# metrics in em; the generated table uses TeX scaled points at that design.
SCALED_POINTS_PER_PT = 65536


def read_definition_value(text: str, name: str):
    """Parse one (defparameter NAME ...) form with the small Lisp reader."""
    start = text.index(f"(defparameter {name}")
    form = Reader(text[start:]).value()
    if len(form) < 3 or form[0] != "defparameter" or form[1] != name:
        raise ValueError(f"cannot read defparameter {name}")
    return form[2]


class Reader:
    delimiters = set('()\"\'; \t\r\n')

    def __init__(self, text: str):
        self.text = text
        self.pos = 0

    def skip(self) -> None:
        while self.pos < len(self.text):
            char = self.text[self.pos]
            if char.isspace():
                self.pos += 1
            elif char == ";":
                while self.pos < len(self.text) and self.text[self.pos] != "\n":
                    self.pos += 1
            else:
                return

    def value(self):
        self.skip()
        char = self.text[self.pos]
        if char == "(":
            self.pos += 1
            items = []
            while True:
                self.skip()
                if self.text[self.pos] == ")":
                    self.pos += 1
                    return items
                items.append(self.value())
        if char == "'":
            self.pos += 1
            return self.value()
        if char == '"':
            self.pos += 1
            characters = []
            while self.text[self.pos] != '"':
                if self.text[self.pos] == "\\":
                    self.pos += 1
                characters.append(self.text[self.pos])
                self.pos += 1
            self.pos += 1
            return "".join(characters)
        start = self.pos
        while (self.pos < len(self.text)
               and self.text[self.pos] not in self.delimiters):
            self.pos += 1
        token = self.text[start:self.pos]
        try:
            return int(token)
        except ValueError:
            return token


def read_slot_maps():
    slot_text = (ROOT / "code/math/mnsymbol-slot-map.lisp").read_text(
        encoding="utf-8")
    mode_text = (ROOT / "code/math/mnsymbol-mode.lisp").read_text(
        encoding="utf-8")
    variables = {
        "simple": "*mnsymbol-simple-slot-map*",
        "fallback": "*mnsymbol-fallback-slot-map*",
        "big-op": "*mnsymbol-bigop-slot-map*",
        "fence-base": "*mnsymbol-fence-base-slot-map*",
        "radical-base": "*mnsymbol-radical-base-slot-map*",
        "alphabet": "*mnsymbol-alphabet-slot-map*",
    }
    maps = {}
    for key, variable in variables.items():
        maps[key] = read_definition_value(slot_text, variable)
    maps["mode-slots"] = read_definition_value(
        mode_text, "*mnsymbol-mode-slot-map*")
    return maps


def map_tuple(entry, style: bool = False):
    if style:
        cm_family, cm_code, mn, style_value, commands = entry
    else:
        cm_family, cm_code, mn, commands = entry
        style_value = None
    mn_family, mn_slot, glyph = mn
    return (cm_family, cm_code, mn_family, mn_slot, glyph,
            style_value, tuple(commands))


def read_generated_data():
    text = DATA.read_text(encoding="utf-8")
    metrics_list = read_definition_value(text, "*mnsymbol-metrics*")
    paths_list = read_definition_value(text, "*mnsymbol-glyph-paths*")
    metrics = {}
    for group in metrics_list:
        header, rows = group
        letter, _, size = header
        table = {}
        for row in rows:
            slot, width, height, depth, italic = row
            table[slot] = [width, height, depth, italic]
        metrics[(letter, size)] = table
    paths = {}
    for entry in paths_list:
        name, advance, bbox, _, _path = entry
        match = re.fullmatch(r"mn(\d+)-([A-Z])-(\d+)-(.+)", name)
        if not match:
            raise ValueError(f"unexpected MnSymbol path name: {name}")
        size, letter, slot, glyph = match.groups()
        paths[(letter, int(slot), glyph, int(size))] = (
            advance, list(bbox))
    return metrics, paths


def main() -> int:
    inventory = json.loads(USAGE.read_text(encoding="utf-8"))
    metrics, paths = read_generated_data()
    failures = []
    glyphs = 0
    size_entries = 0
    checked_metrics = 0
    checked_paths = 0

    for entry in inventory["glyphs"]:
        family = entry["family"]
        glyph = entry["glyph"]
        slot = entry["slot"]
        letter = family[-1]
        glyphs += 1
        for size_text, recorded in entry["sizes"].items():
            size = int(size_text)
            size_entries += 1
            tfm = recorded["tfm"]
            expected_metrics = [
                round(tfm[key] * size * SCALED_POINTS_PER_PT)
                for key in ("advance", "height", "depth", "italic")
            ]
            actual = metrics.get((letter, size), {}).get(slot)
            if actual is None:
                failures.append(
                    f"missing TFM metrics: {letter} size={size} slot={slot} {glyph}")
            elif actual != expected_metrics:
                failures.append(
                    f"TFM mismatch: {letter} size={size} slot={slot} {glyph}: "
                    f"generated={actual} inventory={expected_metrics}")
            else:
                checked_metrics += 1

            otf = recorded["otf"]
            key = (letter, slot, glyph, size)
            actual_path = paths.get(key)
            if actual_path is None:
                failures.append(
                    f"missing outline: {letter} size={size} slot={slot} {glyph}")
            elif actual_path != (otf["advance"], list(otf["bbox"])):
                failures.append(
                    f"outline mismatch: {letter} size={size} slot={slot} {glyph}: "
                    f"generated={actual_path} inventory="
                    f"{(otf['advance'], list(otf['bbox']))}")
            else:
                checked_paths += 1

    verification = inventory["metadata"].get("verification") or {}
    print(f"@@@ MnSymbol inventory data: glyphs={glyphs} "
          f"size-entries={size_entries} metrics={checked_metrics}/{size_entries} "
          f"outlines={checked_paths}/{size_entries} failures={len(failures)}")
    print(f"@@@ generated tables: metric-groups={len(metrics)} "
          f"outline-paths={len(paths)}")
    print(f"@@@ PDF inventory verification: ok={verification.get('ok')} "
          f"unmapped-used-glyphs={len(inventory.get('unmapped-used-glyphs', []))}")
    if not verification.get("ok"):
        failures.append("PDF inventory verification is not ok")
    if inventory.get("unmapped-used-glyphs"):
        failures.append("inventory has unmapped used glyphs")

    source_map = json.loads(
        (ROOT / "documentation/tasks/MF1-mnsymbol-cm-map.json").read_text(
            encoding="utf-8"))
    slot_maps = read_slot_maps()
    source_counts = {}
    for category in ("simple", "fallback", "big-op", "fence-base",
                     "radical-base", "alphabet"):
        actual = {
            map_tuple(entry, style=category == "big-op")
            for entry in slot_maps[category]
        }
        entries = source_map.get(category, [])
        matched = 0
        for entry in entries:
            expected = (
                entry["cm-family"], entry["cm-code"], entry["mn-family"],
                entry["mn-slot"], entry["glyph"],
                entry.get("style") if category == "big-op" else None,
                tuple(entry["commands"]))
            if expected in actual:
                matched += 1
            else:
                failures.append(
                    f"source-command map missing: {category} {expected}")
        source_counts[category] = (matched, len(entries))

    mode_slots = {
        (entry[2], entry[3], entry[4]) for entry in slot_maps["mode-slots"]
    }
    composite_matched = 0
    for entry in source_map.get("composite", []):
        expected = (entry["family"], entry["slot"], entry["glyph"])
        if expected in mode_slots:
            composite_matched += 1
        else:
            failures.append(f"composite mode slot missing: {expected}")
    source_counts["composite"] = (
        composite_matched, len(source_map.get("composite", [])))
    count_text = " ".join(
        f"{category}={matched}/{total}"
        for category, (matched, total) in source_counts.items())
    print(f"@@@ MnSymbol source command map: {count_text}")
    for failure in failures[:20]:
        print(f"@@@ failure: {failure}")
    if len(failures) > 20:
        print(f"@@@ ... and {len(failures) - 20} more failures")
    if failures:
        print("@@@ MNSYMBOL-INVENTORY-DATA-FAILED")
        return 1
    print("@@@ MNSYMBOL-INVENTORY-DATA-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
