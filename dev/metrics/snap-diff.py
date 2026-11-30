#!/usr/bin/env python3
"""Pixel diff for two --snap screenshots (LD1.6).

Usage:
  snap-diff.py BEFORE AFTER [--tolerance N] [--max-ratio R] [--region X,Y,W,H]

A pixel counts as different when any channel differs by more than TOLERANCE
(default 2).  Exits 1 when the changed ratio exceeds MAX-RATIO (default 0.02).
"""
import argparse
import sys

try:
    from PIL import Image, ImageChops
except ImportError:  # pragma: no cover
    print("snap-diff: 需要 Pillow (python3 -m pip install pillow)", file=sys.stderr)
    sys.exit(2)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("before")
    parser.add_argument("after")
    parser.add_argument("--tolerance", type=int, default=2)
    parser.add_argument("--max-ratio", type=float, default=0.02)
    parser.add_argument("--region", default=None, help="X,Y,W,H")
    args = parser.parse_args()

    before = Image.open(args.before).convert("RGB")
    after = Image.open(args.after).convert("RGB")
    if before.size != after.size:
        print(f"snap-diff: 尺寸不同 {before.size} vs {after.size}", file=sys.stderr)
        return 1
    if args.region:
        x, y, w, h = (int(part) for part in args.region.split(","))
        box = (x, y, x + w, y + h)
        before = before.crop(box)
        after = after.crop(box)

    diff = ImageChops.difference(before, after)
    if args.tolerance > 0:
        diff = diff.point(lambda value: 255 if value > args.tolerance else 0)
    changed = sum(1 for pixel in diff.getdata() if pixel != (0, 0, 0))
    total = before.size[0] * before.size[1]
    ratio = changed / total if total else 0.0
    print(f"snap-diff: {changed}/{total} pixels ({ratio:.4%}), "
          f"tolerance={args.tolerance}")
    return 0 if ratio <= args.max_ratio else 1


if __name__ == "__main__":
    sys.exit(main())
