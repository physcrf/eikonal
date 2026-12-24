#!/bin/sh
# check-run-supervise.sh --- run.sh re-execs the supervisor exactly once.
#
#   ./dev/probes/check-run-supervise.sh
#
# Uses a fake sbcl on PATH so no window/Lisp starts.  Window mode must launch
# through dev/self-supervisor.sh, export EIKONAL_SUPERVISED=1 to the worker,
# preserve the effective dev flag across the re-exec, and never recurse.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/state" "$tmp/cwd"
cat > "$tmp/bin/sbcl" <<'FAKE'
#!/bin/sh
{
  echo run
  echo "supervised=${EIKONAL_SUPERVISED:-}"
  echo "dev=${EIKONAL_DEV:-}"
  echo "chat_mode=${EIKONAL_CHAT_MODE:-}"
  echo "directory=${EIKONAL_DIRECTORY:-}"
  echo "args=$*"
} >> "$FAKE_SBCL_LOG"
exit 0
FAKE
chmod +x "$tmp/bin/sbcl"
rc=0
(
  cd "$root"
  PATH="$tmp/bin:$PATH" \
  FAKE_SBCL_LOG="$tmp/sbcl.log" \
  EIKONAL_RUN=1 EIKONAL_CHAT=0 EIKONAL_PACKAGES=0 \
  EIKONAL_DIRECTORY="$tmp/cwd" EIKONAL_STATE_DIR="$tmp/state" \
  SDL_VIDEODRIVER=offscreen \
    timeout 30 ./run.sh --no-dev
) > "$tmp/out" 2>&1 || rc=$?
runs=$(grep -c '^run$' "$tmp/sbcl.log" 2>/dev/null || true)
newline=$(grep -c '' "$tmp/sbcl.log" 2>/dev/null || true)
ok=1
[ "$rc" -eq 0 ] || ok=0
[ "$runs" -eq 1 ] || ok=0
grep -q '^supervised=1$' "$tmp/sbcl.log" 2>/dev/null || ok=0
grep -q '^dev=0$' "$tmp/sbcl.log" 2>/dev/null || ok=0
grep -q '^chat_mode=editor-act$' "$tmp/sbcl.log" 2>/dev/null || ok=0
grep -q "^directory=$tmp/cwd$" "$tmp/sbcl.log" 2>/dev/null || ok=0
if [ "$ok" -eq 1 ]; then
  printf '@@@ 通过 run.sh 默认 supervisor、只跑一次 worker、保留 --no-dev（runs=%s rc=%s）\n' "$runs" "$rc"
else
  printf '@@@ 失败 run.sh supervisor 行为不符（runs=%s rc=%s）\n' "$runs" "$rc"
  cat "$tmp/sbcl.log" 2>/dev/null || true
  cat "$tmp/out" || true
  exit 1
fi
