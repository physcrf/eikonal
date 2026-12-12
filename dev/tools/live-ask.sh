#!/bin/sh
# FM3 F3.6：冷启动真实窗口 → 打开 ASK-PANE → 输入 → 提交 → 截图。
# 隔离 EIKONAL_STATE_DIR；结束后关窗。依赖 dev/tools/live-ask.py 与 convert。
# 用法：dev/tools/live-ask.sh [OUTDIR]
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
out=${1:-$root/.scratch/live-ask}
mkdir -p "$out"
out=$(cd "$out" && pwd)
state="$out/state"
rm -rf "$state"; mkdir -p "$state"
rm -f "$out/result.sexp"
log="$out/editor.log"
(
  cd "$root"
  SDL_VIDEODRIVER=wayland EIKONAL_STATE_DIR="$state" EIKONAL_UI_SCALE=1.0 \
    ./run.sh --source >"$log" 2>&1
) &
app=$!
trap 'kill "$app" 2>/dev/null || true; wait "$app" 2>/dev/null || true' EXIT INT TERM
i=0
while [ ! -S "$state/repl.sock" ]; do
  i=$((i + 1))
  [ "$i" -gt 90 ] && { echo "socket did not appear; see $log" >&2; exit 1; }
  sleep 1
done
python3 "$root/dev/tools/live-ask.py" \
  --socket "$state/repl.sock" \
  --result "$out/result.sexp" \
  --open-png "$out/open.ppm" \
  --submitted-png "$out/submitted.ppm" \
  --note hello
convert "$out/open.ppm" "$out/open.png"
convert "$out/submitted.ppm" "$out/submitted.png"
echo "screenshots: $out/open.png $out/submitted.png"
