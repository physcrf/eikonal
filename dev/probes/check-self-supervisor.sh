#!/bin/sh
# check-self-supervisor.sh --- SE1.7 supervisor smoke (not a gate).
#
# Runs a dummy worker that writes pending-restart once, waits before writing
# restart-ready, and sleeps.  The supervisor must wait for ready (not kill the
# mid-turn worker), then terminate it, consume the request and restart it once.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
state="$tmp/state"
mkdir -p "$tmp/worker"
cat > "$tmp/worker/worker.sh" <<'WORKER'
#!/bin/sh
state=${EIKONAL_STATE_DIR:?}
dir="$state/selfmod"
mkdir -p "$dir"
echo run >> "$dir/runs"
if [ ! -f "$dir/once" ]; then
  touch "$dir/once"
  printf '(:pending t :reasons ("probe") :operations (:restart-required) :targets ("dev/probes/check-util.lisp") :session-ids ("chat:probe") :pending-verification ("run probe check-util.lisp after restart"))\n' > "$dir/pending-restart.sexp"
  # Deliberately later than the supervisor's grace: an old supervisor that
  # killed on pending alone would never see this file.
  sleep 3
  printf '(:format 1 :ready t)\n' > "$dir/restart-ready.sexp"
  echo yes > "$dir/ready-written"
  sleep 5
  exit 0
fi
exit 0
WORKER
chmod +x "$tmp/worker/worker.sh"
rc=0
EIKONAL_STATE_DIR="$state" timeout 20 "$root/dev/self-supervisor.sh" \
  --max-restarts 3 --grace 0.2 -- "$tmp/worker/worker.sh" \
  > "$tmp/supervisor.out" 2>&1 || rc=$?
runs=0
[ -f "$state/selfmod/runs" ] && runs=$(wc -l < "$state/selfmod/runs" | tr -d ' ')
ok=1
[ "$rc" -eq 0 ] || ok=0
[ "$runs" -eq 2 ] || ok=0
[ -f "$state/selfmod/ready-written" ] || ok=0
[ -f "$state/selfmod/last-restart.sexp" ] || ok=0
ls "$state/selfmod"/restart-request-*.sexp >/dev/null 2>&1 || ok=0
if [ -f "$state/selfmod/last-restart.sexp" ]; then
  grep -q 'pending-verification' "$state/selfmod/last-restart.sexp" || ok=0
  grep -q 'chat:probe' "$state/selfmod/last-restart.sexp" || ok=0
fi
if [ "$ok" -eq 1 ]; then
  printf '@@@ 通过 supervisor 重启一次并保留完整重启请求（runs=%s rc=%s）\n' "$runs" "$rc"
else
  printf '@@@ 失败 supervisor 行为不符（runs=%s rc=%s）\n' "$runs" "$rc"
  cat "$tmp/supervisor.out" || true
  exit 1
fi
