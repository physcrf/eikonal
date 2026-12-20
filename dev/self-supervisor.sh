#!/bin/sh
# self-supervisor.sh --- SE1 restart supervisor.
#
#   ./dev/self-supervisor.sh [--max-restarts N] [--grace SECONDS] [-- worker ...]
#
# The worker never kills or replaces this process.  It only writes
# <state>/selfmod/pending-restart.sexp (SE1.2).  The supervisor sees that file,
# sends TERM to the worker after a short grace period, records the restart, and
# starts the worker again.  Normal exit without a request is not restarted.
#
# The external OS isolation in SE1.1 replaces these signals with separate OS
# permissions; this process is the first owned supervisor implementation.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/.." && pwd)
state=${EIKONAL_STATE_DIR:-"$HOME/.eikonal.d"}
state_dir="$state/selfmod"
pending="$state_dir/pending-restart.sexp"
log="$state_dir/supervisor.log"

max_restarts=10
grace=2
while [ $# -gt 0 ]; do
  case "$1" in
    --max-restarts) max_restarts=$2; shift 2 ;;
    --grace) grace=$2; shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
if [ $# -eq 0 ]; then
  set -- "$root/run.sh"
fi

mkdir -p "$state_dir"
say() {
  printf '%s %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*" >> "$log"
}

restarts=0
while :; do
  "$@" &
  pid=$!
  requested=0
  say "worker started pid=$pid restarts=$restarts"
  while kill -0 "$pid" 2>/dev/null; do
    if [ -f "$pending" ]; then
      requested=1
      say "pending-restart seen; stopping pid=$pid"
      sleep "$grace"
      kill -TERM "$pid" 2>/dev/null || true
      # Give the worker the same grace period to save/exit, then force it.
      waited=0
      while kill -0 "$pid" 2>/dev/null; do
        if [ "$waited" -ge 20 ]; then
          kill -KILL "$pid" 2>/dev/null || true
          break
        fi
        sleep 0.1
        waited=$((waited + 1))
      done
      break
    fi
    sleep 0.2
  done
  wait "$pid" || true
  if [ "$requested" = 1 ]; then
    stamp=$(date '+%Y%m%d-%H%M%S')
    consumed="$state_dir/restart-request-$stamp.sexp"
    if [ -f "$pending" ]; then
      mv "$pending" "$consumed" 2>/dev/null || rm -f "$pending"
    fi
    if [ -f "$consumed" ]; then
      # Keep the whole consumed request (reason/operations/targets/sessions/
      # pending verification): the new image reads last-restart to resume the
      # interrupted work instead of seeing one generic timestamp.
      cp "$consumed" "$state_dir/last-restart.sexp"
    else
      printf '(:format 1 :at %s :reason "pending-restart" :session-ids nil)\n' \
        "$(date +%s)" > "$state_dir/last-restart.sexp"
    fi
    restarts=$((restarts + 1))
    say "restarting worker (count=$restarts, max=$max_restarts)"
    if [ "$restarts" -gt "$max_restarts" ]; then
      say "max restarts reached"
      exit 1
    fi
    continue
  fi
  say "worker exited without a pending-restart request"
  exit 0
done
