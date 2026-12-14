#!/usr/bin/env bash
# run-package-tests.sh --- one test runner for the sibling package checkouts.
#
# The four package repos used to hand-roll the same shell loop in their
# Makefiles, with four different pass/fail rules.  This script is the one
# implementation; each Makefile only names its mode and system.
#
#   run-package-tests.sh --mode files                  # tests/check-*.lisp
#   run-package-tests.sh --mode files --summary        # also require 失败数 = 0
#   run-package-tests.sh --mode runner --runner tests/run-tests.lisp
#   run-package-tests.sh --mode asdf --system eikonal.ebib \
#       --bootstrap ../eikonal/dev/bootstrap.lisp
#
# Options:
#   --repo DIR        checkout to run in (default: current directory)
#   --sbcl NAME       SBCL executable (default: $SBCL or sbcl)
#   --summary         files mode: a non-zero `失败数` also fails, even if the
#                     script exited zero
#   --asdf-after SYS  files mode: after the files pass, run
#                     (asdf:test-system SYS) through --bootstrap
#   --bootstrap FILE  bootstrap loaded before --mode asdf / --asdf-after
#
# This is a probe, not a gate: it exits non-zero only so the caller can see the
# result; the repo's no-gates policy still applies to commits.

set -u

repo="."
sbcl="${SBCL:-sbcl}"
mode="files"
summary=0
runner=""
system=""
bootstrap=""
asdf_after=""
sbcl_args=()

while [ $# -gt 0 ]; do
    case "$1" in
        --repo) repo="$2"; shift 2 ;;
        --sbcl) sbcl="$2"; shift 2 ;;
        --mode) mode="$2"; shift 2 ;;
        --summary) summary=1; shift ;;
        --runner) runner="$2"; shift 2 ;;
        --system) system="$2"; shift 2 ;;
        --bootstrap) bootstrap="$2"; shift 2 ;;
        --asdf-after) asdf_after="$2"; shift 2 ;;
        --sbcl-arg) sbcl_args+=("$2"); shift 2 ;;
        -h|--help)
            sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *)
            echo "unknown option: $1" >&2
            exit 2 ;;
    esac
done

if [ ! -d "$repo" ]; then
    echo "run-package-tests: no such repo: $repo" >&2
    exit 2
fi
repo=$(cd "$repo" && pwd)
status=0

summary_ok_p() {
    # 只认最后一条汇总行；没有汇总行不算通过。
    grep -q '失败数 = 0' "$1"
}

run_files() {
    local tests=()
    while IFS= read -r test; do
        tests+=("$test")
    done < <(find "$repo/tests" -maxdepth 1 -name 'check-*.lisp' -print 2>/dev/null | sort)
    if [ ${#tests[@]} -eq 0 ]; then
        echo "run-package-tests: no tests/check-*.lisp in $repo" >&2
        return 2
    fi
    local test name log
    for test in "${tests[@]}"; do
        name=$(basename "$test" .lisp)
        log="$repo/tests/$name.out"
        echo "===== $name ====="
        if ( cd "$repo" && "$sbcl" "${sbcl_args[@]}" --non-interactive --disable-debugger \
                 --load "$test" ) >"$log" 2>&1; then
            if [ "$summary" -eq 1 ] && ! summary_ok_p "$log"; then
                echo "FAIL $name：摘要不是 0"
                grep -a '@@@' "$log" | grep '失败' | tail -n 20 || true
                status=1
            else
                if [ "$summary" -eq 1 ]; then
                    printf 'PASS %s：%s\n' "$name" \
                        "$(grep '失败数 = 0' "$log" | tail -n 1 | sed -e 's/^@@@ //')"
                else
                    printf 'PASS %s\n' "$name"
                fi
            fi
        else
            echo "FAIL $name：SBCL 退出异常"
            tail -n 40 "$log" || true
            status=1
        fi
    done
}

run_runner() {
    if [ -z "$runner" ]; then
        echo "run-package-tests: --mode runner needs --runner" >&2
        return 2
    fi
    local log="$repo/tests/run-tests.out"
    echo "===== $(basename "$runner") ====="
    if ( cd "$repo" && "$sbcl" "${sbcl_args[@]}" --non-interactive --disable-debugger \
             --load "$runner" ) >"$log" 2>&1; then
        echo "PASS $runner"
    else
        echo "FAIL $runner"
        tail -n 60 "$log" || true
        status=1
    fi
}

run_asdf() {
    if [ -z "$system" ]; then
        echo "run-package-tests: --mode asdf needs --system" >&2
        return 2
    fi
    local log="$repo/tests/asdf.out"
    echo "===== asdf:test-system $system ====="
    if ( cd "$repo" && "$sbcl" "${sbcl_args[@]}" --non-interactive --disable-debugger \
             ${bootstrap:+--load "$bootstrap"} \
             --eval "(asdf:test-system \"$system\")" ) >"$log" 2>&1; then
        echo "PASS asdf:test-system $system"
    else
        echo "FAIL asdf:test-system $system"
        tail -n 60 "$log" || true
        status=1
    fi
}

case "$mode" in
    files) run_files ;;
    runner) run_runner ;;
    asdf) run_asdf ;;
    *) echo "run-package-tests: unknown mode: $mode" >&2; exit 2 ;;
esac

if [ "$status" -eq 0 ] && [ -n "$asdf_after" ]; then
    if [ -z "$bootstrap" ]; then
        echo "run-package-tests: --asdf-after needs --bootstrap" >&2
        exit 2
    fi
    echo "===== asdf:test-system $asdf_after ====="
    if ( cd "$repo" && "$sbcl" "${sbcl_args[@]}" --non-interactive --disable-debugger \
             --load "$bootstrap" \
             --eval "(asdf:test-system \"$asdf_after\")" ); then
        echo "PASS asdf:test-system $asdf_after"
    else
        echo "FAIL asdf:test-system $asdf_after"
        status=1
    fi
fi

if [ "$status" -eq 0 ]; then
    printf '\nmake test: 全部通过\n'
else
    printf '\nmake test: 有失败\n'
fi
exit "$status"
