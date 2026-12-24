#!/bin/sh
# self-supervisor.sh --- SE1 restart supervisor.
#
#   ./dev/self-supervisor.sh [--max-restarts N] [--grace SECONDS] [-- worker ...]
#
# The worker never kills or replaces this process.  It writes
# <state>/selfmod/pending-restart.sexp (SE1.2) when a structural change needs a
# restart, then <state>/selfmod/restart-ready.sexp once the agent turn that
# requested it has finished.  The supervisor stops the worker only after both
# markers exist, records the restart, and starts it again.  Waiting for ready
# matters: pending is often written mid-turn, and killing there would cut the
# agent off before it can save source or answer.
# Normal exit without a request is not restarted.
#
# The external OS isolation in SE1.1 replaces these signals with separate OS
# permissions; this process is the first owned supervisor implementation.
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/.." && pwd)
state=${EIKONAL_STATE_DIR:-"$HOME/.eikonal.d"}
state_dir="$state/selfmod"
pending="$state_dir/pending-restart.sexp"
ready="$state_dir/restart-ready.sexp"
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

consume_pending() {
  # Move the request and keep it visible to the next image as last-restart.
  stamp="$(date '+%Y%m%d-%H%M%S')-$$-$restarts"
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
  rm -f "$ready"
}

# A leftover request at supervisor start is from a worker that is already gone
# (manual restart, crash, or an older non-supervised run).  Consume it as the
# restart that just happened instead of firing an outdated restart immediately;
# last-restart keeps any pending verification visible to the new image.
rm -f "$ready"
if [ -f "$pending" ]; then
  say "stale pending-restart at startup; consuming it"
  restarts=0
  consume_pending
fi

export EIKONAL_SUPERVISED=1
restarts=0
while :; do
  "$@" &
  pid=$!
  requested=0
  waiting_logged=0
  say "worker started pid=$pid restarts=$restarts"
  while kill -0 "$pid" 2>/dev/null; do
    if [ -f "$pending" ]; then
      if [ -f "$ready" ]; then
        say "pending-restart+ready seen; checking after $grace s"
        sleep "$grace"
        if [ -f "$pending" ] && [ -f "$ready" ]; then
          requested=1
          say "stopping pid=$pid"
          kill -TERM "$pid" 2>/dev/null || true
          # Grace to flush autosave and exit, then force it.
          waited=0
          while kill -0 "$pid" 2>/dev/null; do
            if [ "$waited" -ge 200 ]; then
              say "worker did not exit after TERM; killing pid=$pid"
              kill -KILL "$pid" 2>/dev/null || true
              break
            fi
            sleep 0.1
            waited=$((waited + 1))
          done
          break
        else
          say "ready marker cleared during grace; a new turn is running"
          waiting_logged=0
        fi
      elif [ "$waiting_logged" = 0 ]; then
        say "pending-restart seen; waiting for worker turn to finish (ready)"
        waiting_logged=1
      fi
    fi
    sleep 0.2
  done
  wait "$pid" || true
  if [ "$requested" = 1 ]; then
    consume_pending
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
