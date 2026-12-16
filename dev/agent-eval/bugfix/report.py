#!/usr/bin/env python3
"""Summarise EM1 model-level result files as a Markdown report.

    python3 dev/agent-eval/bugfix/report.py --results .scratch/em1/results-*.json \
        --out .scratch/em1/report.md

The input is the JSON written by run.py (one list of fixture rows per run).  Rows
with the same fixture id are aggregated across repeats: pass count, false-fixed,
probe-ran and median steps / tokens / wall clock.  It is a report, not a gate.
"""
from __future__ import annotations

import argparse
import json
import statistics
from collections import defaultdict
from pathlib import Path


def median(values):
    clean = [value for value in values if isinstance(value, (int, float))]
    return statistics.median(clean) if clean else 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", nargs="+", required=True)
    parser.add_argument("--out", default=None)
    args = parser.parse_args()

    rows = []
    models = []
    for path in args.results:
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        models.append(data.get("model", "unknown"))
        for row in data.get("fixtures", []):
            rows.append(row)

    grouped = defaultdict(list)
    for row in rows:
        grouped[row.get("id", "?")].append(row)

    lines = [
        "# EM1 model-level baseline",
        "",
        "Models: " + ", ".join(sorted(set(models))),
        "",
        "| fixture | runs | pass | false-fixed | probe-ran | median steps | median tokens | median cache read | median ms |",
        "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for fid in sorted(grouped):
        group = grouped[fid]
        runs = len(group)
        passed = sum(1 for row in group if row.get("passed"))
        false_fixed = sum(1 for row in group if row.get("false_fixed"))
        probe_rows = [row for row in group if row.get("probe_ran") is not None]
        probe_ran = sum(1 for row in probe_rows if row.get("probe_ran"))
        probe_text = f"{probe_ran}/{len(probe_rows)}" if probe_rows else "-"
        lines.append(
            "| {fid} | {runs} | {passed} | {ff} | {probe} | {steps:g} | {tokens:g} | {cache:g} | {wall:g} |".format(
                fid=fid,
                runs=runs,
                passed=passed,
                ff=false_fixed,
                probe=probe_text,
                steps=median([row.get("steps", 0) for row in group]) or 0,
                tokens=median([row.get("tokens", 0) for row in group]),
                cache=median([row.get("cache_read_tokens", 0) for row in group]),
                wall=median([row.get("driver_elapsed_ms", 0) for row in group]),
            )
        )
    total = len(rows)
    passed = sum(1 for row in rows if row.get("passed"))
    lines += [
        "",
        f"Total: {passed}/{total} passed; false-fixed "
        f"{sum(1 for row in rows if row.get('false_fixed'))}; "
        f"tool errors {sum(int(row.get('tool_errors') or 0) for row in rows)}.",
        "",
        "False-fixed means the turn claimed a fix while its check was red.",
    ]
    text = "\n".join(lines)
    if args.out:
        Path(args.out).write_text(text + "\n", encoding="utf-8")
    print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
