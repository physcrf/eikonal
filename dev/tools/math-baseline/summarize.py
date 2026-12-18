#!/usr/bin/env python3
"""Summarize a compare.py report without loading all formulas by hand.

    python3 dev/tools/math-baseline/summarize.py \
        dev/tools/math-baseline/output/report.json

The display and inline reports have the same per-formula keys.  A report can
hold either kind, so --kind is optional; it only filters by id prefix.
"""

import argparse
import json
import statistics
import sys


METRICS = [
    ("box_width_ratio", "box width"),
    ("box_height_ratio", "box height"),
    ("box_depth_ratio", "box depth"),
    ("box_total_height_ratio", "box total height"),
    ("iou", "IoU"),
]


def load_rows(path, kind):
    with open(path, encoding="utf-8") as stream:
        report = json.load(stream)
    rows = report.get("formulas", [])
    if kind == "display":
        rows = [row for row in rows if row["id"].startswith("eq-")]
    elif kind == "inline":
        rows = [row for row in rows if row["id"].startswith("inl-")]
    return report, rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", help="path to compare.py report.json")
    parser.add_argument("--kind", choices=("display", "inline"), default=None)
    parser.add_argument("--top", type=int, default=10,
                        help="number of worst IoU rows to print")
    args = parser.parse_args()

    report, rows = load_rows(args.report, args.kind)
    failures = report.get("failures", [])
    clipped = [row["id"] for row in rows
               if row.get("baseline_clipped") or row.get("eikonal_clipped")]
    print(f"report: {args.report}")
    print(f"formulas: {len(rows)}")
    print(f"failures: {len(failures)}")
    print(f"clipped: {len(clipped)}" + (f" ({', '.join(clipped)})" if clipped else ""))
    for key, label in METRICS:
        values = [row[key] for row in rows if row.get(key) is not None]
        if not values:
            print(f"{label}: none")
            continue
        low = min((row for row in rows if row.get(key) is not None),
                  key=lambda row: row[key])
        high = max((row for row in rows if row.get(key) is not None),
                   key=lambda row: row[key])
        print(f"{label}: min {low[key]:.4f} ({low['id']}), "
              f"median {statistics.median(values):.4f}, "
              f"max {high[key]:.4f} ({high['id']})")

    ranked = [row for row in rows if row.get("iou") is not None]
    ranked.sort(key=lambda row: row["iou"])
    print("worst IoU:")
    for row in ranked[:args.top]:
        print(f"  {row['id']}: IoU {row['iou']:.4f}, "
              f"W {row['box_width_ratio']:.4f}, "
              f"H {row['box_height_ratio']:.4f}, "
              f"D {row['box_depth_ratio']:.4f}")

    print("failures:")
    for item in failures[:args.top]:
        print(f"  {item}")
    if len(failures) > args.top:
        print(f"  ... {len(failures) - args.top} more")
    return 0 if not failures and not clipped else 1


if __name__ == "__main__":
    sys.exit(main())
