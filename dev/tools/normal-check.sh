#!/bin/bash
# normal-check.sh --- on-demand normal regression sweep (LQ1.3).
#
#   dev/tools/normal-check.sh            # all steps
#   EIKONAL_NORMAL_CHECK_ONLY="pins" dev/tools/normal-check.sh
#
# Not a gate and not run by default.  Prints one @@@ line per step, writes a
# machine-readable summary under .scratch/, and exits non-zero with the failed
# step names.  An external timer or the SE1 supervisor may call it on demand;
# no background process is started here.
set -u
cd "$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)" || exit 2

only=${EIKONAL_NORMAL_CHECK_ONLY:-}
out_dir=${EIKONAL_NORMAL_CHECK_OUT_DIR:-.scratch}
run_dir="$out_dir/normal-check-$(date '+%Y%m%d-%H%M%S')-$$"
mkdir -p "$run_dir" || exit 2

steps=()
failures=()
total=0
passed=0
failed=0

selected() {
  [ -z "$only" ] && return 0
  case " $only " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}

run_step() {
  name=$1
  shift
  selected "$name" || return 0
  total=$((total + 1))
  log="$run_dir/$name.log"
  start=$(date +%s%N)
  if "$@" >"$log" 2>&1; then
    rc=0
    status=PASS
    passed=$((passed + 1))
  else
    rc=$?
    status=FAIL
    failed=$((failed + 1))
    failures+=("$name")
  fi
  end=$(date +%s%N)
  ms=$(( (end - start) / 1000000 ))
  printf '@@@ NORMAL-CHECK step=%s status=%s exit=%d ms=%d log=%s\n' \
    "$name" "$status" "$rc" "$ms" "$log"
  steps+=("(:name \"$name\" :status :$status :exit $rc :ms $ms :log \"$log\")")
}

check_pins() {
  out=$(python3 dev/probes/check-compatibility.py 2>&1)
  rc=$?
  printf '%s\n' "$out"
  [ "$rc" -eq 0 ] || return "$rc"
  # A missing/unresolvable pin means the recorded combination cannot even be
  # resolved; ahead/behind/mismatch are reported but left to the owner.
  if printf '%s\n' "$out" | grep -qE 'PIN-(MISSING|UNRESOLVED)'; then
    return 1
  fi
  return 0
}

run_step pins check_pins
run_step core make test
run_step markdown make test-markdown
run_step tool-surface make tool-surface-check
run_step smoke make smoke
run_step gui-probes dev/probes/run-all.sh \
  check-startup-frame \
  check-caret-editor-scroll \
  check-scroll-display-erases \
  check-page-reuse \
  check-caret-scroll-stream-ghost

if [ "$total" -eq 0 ]; then
  echo "@@@ NORMAL-CHECK no selected steps (EIKONAL_NORMAL_CHECK_ONLY=$only)" >&2
  exit 2
fi

status=:ok
[ "$failed" -eq 0 ] || status=:failed
summary="$out_dir/normal-check-latest.sexp"
{
  printf '(:date "%s"\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
  printf ' :status %s\n' "$status"
  printf ' :total %d :passed %d :failed %d\n' "$total" "$passed" "$failed"
  printf ' :steps (%s)\n' "$(IFS=' '; echo "${steps[*]}")"
  printf ' :failures (%s))\n' \
    "$(for name in "${failures[@]}"; do printf '"%s" ' "$name"; done)"
} > "$summary"

printf '@@@ NORMAL-CHECK-SUMMARY status=%s total=%d passed=%d failed=%d failures=%s summary=%s\n' \
  "${status#:}" "$total" "$passed" "$failed" \
  "$(IFS=','; echo "${failures[*]}")" "$summary"
if [ "$failed" -eq 0 ]; then
  printf '@@@ NORMAL-CHECK-OK\n'
  exit 0
fi
printf '@@@ NORMAL-CHECK-FAILED %s\n' "${failures[*]}"
exit 1
