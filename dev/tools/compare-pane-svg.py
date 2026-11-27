#!/usr/bin/env python3
"""Compare a pane SVG with the live window's pixels (EX3.3).

The pane SVG is rasterized with rsvg-convert at 1 SVG unit = 1 window pixel
(the pane's viewBox is already the pane's pixel size), cropped from the live
window screenshot, and compared by:

  * mean absolute luminance difference (lower is better),
  * ink ratio (svg ink / window ink, 0.95-1.05 expected),
  * best translation (dx, dy) in the search window; (0, 0) expected.

Exit codes:
  0  compared successfully (metrics printed)
  1  bad arguments / unreadable files
  2  skipped: no window screenshot or no rsvg-convert (CI / headless)

Examples
--------
  # Existing screenshot, known pane rectangle (x,y,w,h):
  python3 dev/tools/compare-pane-svg.py --svg /tmp/quapi-pane.svg \
      --snap /tmp/window.png --crop 393,0,1009,842

  # Ask the live window for a screenshot first (needs run.sh --dev):
  python3 dev/tools/compare-pane-svg.py --svg /tmp/quapi-pane.svg \
      --auto-snap /tmp/window.png --crop 393,0,1009,842 --json

  # Self-check: compare an SVG with its own rasterization (must be 0/1/(0,0)):
  python3 dev/tools/compare-pane-svg.py --svg /tmp/a.svg --png /tmp/a.png
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

try:
    from PIL import Image, ImageChops
except ImportError:  # pragma: no cover - CI without Pillow
    Image = None
    ImageChops = None


def die(message: str, code: int = 1) -> "NoReturn":
    print(f"compare-pane-svg: {message}", file=sys.stderr)
    raise SystemExit(code)


def parse_crop(value: str | None) -> tuple[int, int, int, int] | None:
    if not value:
        return None
    parts = [part.strip() for part in value.split(",")]
    if len(parts) != 4:
        die("--crop 要写成 x,y,w,h", 1)
    try:
        x, y, w, h = (int(part) for part in parts)
    except ValueError:
        die("--crop 的四个数必须是整数", 1)
    if w <= 0 or h <= 0:
        die("--crop 的宽高必须为正", 1)
    return x, y, w, h


def run_live_snap(path: Path) -> bool:
    """Ask dev/repl.sh for a screenshot; returns False when unavailable."""
    here = Path(__file__).resolve().parent
    repl = here.parent / "repl.sh"
    if not repl.exists():
        return False
    env = dict(os.environ)
    try:
        result = subprocess.run(
            [str(repl), "--snap", str(path)],
            cwd=str(here.parent),
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=30,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        print(f"compare-pane-svg: 截图失败：{error}", file=sys.stderr)
        return False
    if result.returncode != 0 or not path.exists():
        print(
            "compare-pane-svg: 窗口不可用（dev/repl.sh --snap 失败）："
            + (result.stderr.strip() or result.stdout.strip()),
            file=sys.stderr,
        )
        return False
    return True


def rasterize_svg(svg: Path, out: Path, scale: float) -> bool:
    if not shutil.which("rsvg-convert"):
        return False
    command = ["rsvg-convert", "-o", str(out)]
    if scale != 1.0:
        # Keep the SVG's own aspect ratio; scale both dimensions.
        command += ["-x", str(scale), "-y", str(scale)]
    command.append(str(svg))
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode != 0:
        die(
            "rsvg-convert 失败：" + result.stderr.decode("utf-8", "replace").strip(),
            1,
        )
    return out.exists()


def luminance(image: Image.Image) -> list[float]:
    gray = image.convert("L")
    return list(gray.tobytes())


def ink(values: list[float]) -> float:
    return sum(255.0 - value for value in values) / 255.0


def mean_abs(diff: Image.Image) -> float:
    values = list(diff.convert("L").tobytes())
    return sum(values) / max(1, len(values))


def crop_or_scale(image: Image.Image, crop: tuple[int, int, int, int] | None,
                  size: tuple[int, int]) -> Image.Image:
    if crop:
        x, y, w, h = crop
        return image.crop((x, y, x + w, y + h))
    if image.size != size:
        return image.resize(size, Image.LANCZOS)
    return image


def compare(svg: Path, screenshot: Path, crop: tuple[int, int, int, int] | None,
            search: int, scale: float, output: Path | None) -> dict:
    if Image is None:
        die("需要 Pillow（python3 -c 'import PIL'）", 1)
    with Image.open(screenshot) as raw:
        window = raw.convert("RGB")
    raster = output or screenshot.with_suffix(".pane-svg.png")
    raster.parent.mkdir(parents=True, exist_ok=True)
    if not rasterize_svg(svg, raster, scale):
        die("rsvg-convert 不可用", 2)
    with Image.open(raster) as raw_svg:
        svg_image = raw_svg.convert("RGB")
    window = crop_or_scale(window, crop, svg_image.size)
    if window.size != svg_image.size:
        window = window.resize(svg_image.size, Image.LANCZOS)

    window_lum = luminance(window)
    svg_lum = luminance(svg_image)
    window_ink = ink(window_lum)
    svg_ink = ink(svg_lum)
    ratio = (svg_ink / window_ink) if window_ink else float("inf")
    mean = mean_abs(ImageChops.difference(window, svg_image))

    best = (0, 0, mean)
    for dy in range(-search, search + 1):
        for dx in range(-search, search + 1):
            if (dx, dy) == (0, 0):
                continue
            shifted = ImageChops.offset(window, dx, dy)
            value = mean_abs(ImageChops.difference(shifted, svg_image))
            if value < best[2]:
                best = (dx, dy, value)
    return {
        "mean": round(mean, 4),
        "ink_ratio": round(ratio, 4),
        "best_shift": [best[0], best[1]],
        "best_mean": round(best[2], 4),
        "size": list(svg_image.size),
        "svg_ink": round(svg_ink, 2),
        "window_ink": round(window_ink, 2),
        "svg": str(svg),
        "snap": str(screenshot),
        "crop": list(crop) if crop else None,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--svg", required=True, help="窗格导出的 SVG")
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--snap", help="已有窗口截图（PNG）")
    source.add_argument("--png", help="已裁好的窗格位图（跳过截图/裁剪）")
    source.add_argument("--auto-snap", help="先调 dev/repl.sh --snap 截到该路径")
    parser.add_argument("--crop", help="窗格矩形 x,y,w,h")
    parser.add_argument("--search", type=int, default=4, help="最佳位移搜索半径（默认 4）")
    parser.add_argument("--scale", type=float, default=1.0,
                        help="SVG 光栅化倍率（默认 1：1pt=1px）")
    parser.add_argument("--out", help="保留的 SVG 光栅化 PNG")
    parser.add_argument("--json", action="store_true", help="只输出 JSON")
    args = parser.parse_args()

    svg = Path(args.svg)
    if not svg.exists():
        die(f"没有 SVG：{svg}", 1)
    crop = parse_crop(args.crop)

    if args.png:
        screenshot = Path(args.png)
        if not screenshot.exists():
            print(f"compare-pane-svg: @@ skipped（没有位图 {screenshot}）", file=sys.stderr)
            return 2
        # A pre-cropped bitmap: compare it as-is (no crop), scaling only if needed.
        metrics = compare(svg, screenshot, None, args.search, args.scale,
                          Path(args.out) if args.out else None)
    else:
        screenshot = Path(args.snap or args.auto_snap)
        if args.auto_snap and not screenshot.exists():
            if not run_live_snap(screenshot):
                print("compare-pane-svg: @@ skipped（窗口不可用）", file=sys.stderr)
                return 2
        if not screenshot.exists():
            print(f"compare-pane-svg: @@ skipped（没有截图 {screenshot}）", file=sys.stderr)
            return 2
        metrics = compare(svg, screenshot, crop, args.search, args.scale,
                          Path(args.out) if args.out else None)

    if args.json:
        print(json.dumps(metrics, ensure_ascii=False, indent=2))
    else:
        print(
            "mean={mean} ink_ratio={ink_ratio} best_shift=({dx},{dy}) "
            "best_mean={best_mean} size={w}x{h} svg_ink={svg_ink} window_ink={window_ink}".format(
                dx=metrics["best_shift"][0], dy=metrics["best_shift"][1],
                w=metrics["size"][0], h=metrics["size"][1], **metrics))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
