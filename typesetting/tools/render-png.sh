#!/usr/bin/env bash
# render-png.sh — rasterize example SVGs with the project fonts.
#
# Same font setup as render-pdf.sh: FONTCONFIG_FILE points at tools/fonts.conf
# so the optical sizes (LM Roman Seven/Five) resolve. Without it librsvg falls
# back to a default font for 7pt/5pt glyphs (script digits, etc.).
#
# Usage: tools/render-png.sh [SVG_DIR] [PNG_DIR] [WIDTH_PX]
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
svg_dir="${1:-$root/examples/output}"
png_dir="${2:-$svg_dir/png}"
width="${3:-420}"

mkdir -p "$png_dir"
export FONTCONFIG_FILE="$here/fonts.conf"

count=0
for svg in "$svg_dir"/*.svg; do
  [ -e "$svg" ] || continue
  name="$(basename "$svg" .svg)"
  rsvg-convert -w "$width" -b white -o "$png_dir/$name.png" "$svg"
  count=$((count + 1))
done

printf 'done: %d PNG(s) -> %s\n' "$count" "$png_dir"
