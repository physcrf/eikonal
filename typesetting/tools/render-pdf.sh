#!/usr/bin/env bash
# render-pdf.sh — convert example SVGs to PDF with reproducible fonts.
#
# rsvg-convert (librsvg + cairo) embeds a font subset into the PDF, exactly as
# LaTeX does, PROVIDED the Latin Modern fonts resolve. We point fontconfig at
# the copies shipped in tools/fonts/ so the result never depends on what is
# installed system-wide.
#
# Usage:
#   tools/render-pdf.sh [SVG_DIR] [PDF_DIR]
# Defaults: SVG_DIR=examples/output  PDF_DIR=<SVG_DIR>/pdf
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
svg_dir="${1:-$root/examples/output}"
pdf_dir="${2:-$svg_dir/pdf}"

mkdir -p "$pdf_dir"
export FONTCONFIG_FILE="$here/fonts.conf"

count=0
for svg in "$svg_dir"/*.svg; do
  [ -e "$svg" ] || continue
  name="$(basename "$svg" .svg)"
  rsvg-convert -f pdf -o "$pdf_dir/$name.pdf" "$svg"
  count=$((count + 1))
done

printf 'done: %d PDF(s) -> %s\n' "$count" "$pdf_dir"
