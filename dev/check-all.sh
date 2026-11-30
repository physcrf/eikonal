#!/usr/bin/env bash
# The eikonal gate.  Two scopes: --quick (default `make check`) and --full (weekly),
# plus the cross-checkout scopes:
#   每次提交前 `make check`（--quick）；周检 `make audit-weekly`（--full）。
#
#   dev/check-all.sh --quick      默认 `make check`：结构 + 构建 + quick-core.txt
#                                 的 3 个核心审计（约 25–30s）。
#   dev/check-all.sh              eikonal dependency closure + editor build
#   dev/check-all.sh --full       8 个核心审计（`make audit-weekly`）
#   dev/check-all.sh --advisory   结构步骤失败只警告、不阻断（排查用）
#   dev/check-all.sh --workspace  also checks the sibling harness umbrellas
#   dev/check-all.sh --only document-*,api-*   run only the audits matching the
#                                 globs (implies --full; repeatable with commas)
#   （--grouped / --no-grouped / --changed / --fast / --core 已于 2026-11-23 退役）
#   dev/check-all.sh --jobs N     run up to N single audits concurrently（默认 min(nproc,8)）
#   dev/check-all.sh --list       print the audit names and exit (no lock, no run)
#
# Output: every run appends to dev/.gate.log (EIKONAL_GATE_LOG overrides) and
# writes dev/gate-report.sexp（每个审计的 name/exit/duration/checks/failures）。
# 不要把门禁接进 `tail` 管道：输出会被缓冲，看起来像卡死。要看进度就用
# `dev/gate-status.sh` 或 `tail -n 20 dev/.gate.log`。
#
# The eikonal closure is eikonal.editor + eikonal.chat.harness: the chat
# backend pulls the harness systems it actually uses, not the whole
# eikonal.harness umbrella.  The three checkouts are eikonal/,
# ../eikonal.clim/ (the SDL2 bindings live in its sdl2/) and
# ../eikonal.harness/; ASDF finds them through the workspace source registry
# that dev/bootstrap.lisp registers.
#
# --workspace is the integration check: it runs the harness umbrella freshness
# generator and loads the whole core/host umbrellas.  Keep it separate: those
# 186+22 systems are not part of the editor's dependency closure, and a
# work-in-progress harness system must not block an editor change.
#
# 2026-11-23 收缩：门禁只留 8 条核心行为审计（--quick 3 条）。
# 记账类（风格/文件大小/吞错/trailer/doc-facts/链接/退役词）不再进日常门禁；
# 需要时手动跑 `make docs` / `make style` 等目标。分组/changed/core/fast 已退役。
set -euo pipefail

gate_args="$*"

# 审计输出的失败汇总（--full 时由 run_audit 填）；非 --full 也要有定义。
audit_failures=""

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
harness="$workspace/eikonal.harness"
gate_script="$here/check-all.sh"
gate_log="${EIKONAL_GATE_LOG:-$eikonal/dev/.gate.log}"
# 嵌套 gate（self-hosting 里嵌的 make check）别覆盖外层的报告：nightly 要归档
# 外层这次运行的报告，被结构检查的嵌套报告盖掉就归档错了。
if [ "${EIKONAL_GATE_LOCK_HELD:-0}" = 1 ]; then
    report_path="$eikonal/dev/gate-report.nested.sexp"
else
    report_path="$eikonal/dev/gate-report.sexp"
fi
# 成功 full 的稳定副本：--only 会重写 gate-report.sexp，不能让它把
# 完整 full 的结果覆盖成局部结果。
full_report_path="$eikonal/dev/gate-report-full.sexp"
report_entries=()
report_scope="structure"
report_written=0
audit_total=0
audit_state=""
declare -A grouped_ran=()

# 每行前面带时间：卡住时能一眼看出停在哪一步。
say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }

# 门禁结果落成数据（Cut 3a）：每个审计一行 sexp，失败也写，原子替换。
write_gate_report() {
    local exit_code=$1 tmp="$report_path.tmp" entry
    [ "$report_written" = 1 ] && return 0
    report_written=1
    {
        printf ';; 由 dev/check-all.sh 生成；不要手改。\n'
        printf '(:format 1\n'
        printf ' :started "%s"\n' "$report_started"
        printf ' :finished "%s"\n' "$(date '+%Y-%m-%dT%H:%M:%S%:z')"
        printf ' :args "%s"\n' "${gate_args//\"/\\\"}"
        printf ' :scope :%s\n' "$report_scope"
        printf ' :exit %s\n' "$exit_code"
        printf ' :selected %s\n' "$audit_total"
        printf ' :total %s\n' "${#audit_names[@]}"
        printf ' :audits\n ('
        for entry in "${report_entries[@]}"; do
            printf '\n  %s' "$entry"
        done
        printf '\n  )\n )\n'
    } > "$tmp" 2>/dev/null || return 0
    mv "$tmp" "$report_path" 2>/dev/null || true
    # 只有「跑完全部审计且成功」的 full 才更新稳定副本；结构阶段就失败的
    # full 报告是空审计表，不能拿它替掉上一份可用的 full 报告。--fast / --only /
    # --changed 也是部分运行，selected < total；它们同样不能冒充 full（2026-11-21）。
    if [ "$report_path" = "$eikonal/dev/gate-report.sexp" ] \
       && [ "$exit_code" -eq 0 ] \
       && [ "${#report_entries[@]}" -gt 0 ] \
       && [ "$audit_total" -eq "${#audit_names[@]}" ] \
       && [[ " $gate_args " == *" --full "* ]] \
       && [[ " $gate_args " != *" --fast "* ]] \
       && [[ " $gate_args " != *" --only "* ]] \
       && [[ " $gate_args " != *" --only="* ]] \
       && [[ " $gate_args " != *" --changed "* ]] \
       && [[ " $gate_args " != *" --changed="* ]]; then
        cp "$report_path" "$full_report_path.tmp" 2>/dev/null \
            && mv "$full_report_path.tmp" "$full_report_path" 2>/dev/null \
            || true
    fi
}

cleanup() {
    local code=$?
    write_gate_report "$code"
    [ -n "$audit_state" ] && rm -rf "$audit_state"
    [ -n "${fasl_private_root:-}" ] && rm -rf "$fasl_private_root"
    return "$code"
}

usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$gate_script"; }

# 审计名从本文件自己的 run_audit 调用行里取：--only/--list 的筛选和进度分母
# 都靠它，新增审计时不用再维护第二份清单。
audit_names=()
while IFS= read -r _audit_name; do
    audit_names+=("$_audit_name")
done < <(grep -oE '^[[:space:]]*run_audit [a-z0-9-]+' "$gate_script" \
             | awk '{print $2}' | awk '!seen[$0]++' || true)

full=0
quick_mode=0
advisory=0
structure_failures=()
quick_skip_file="$eikonal/dev/audits/quick-core.txt"
default_audit_jobs=$(nproc 2>/dev/null || echo 1)
if [ "$default_audit_jobs" -gt 8 ]; then default_audit_jobs=8; fi
if [ "$default_audit_jobs" -lt 1 ]; then default_audit_jobs=1; fi
audit_jobs="${EIKONAL_AUDIT_JOBS:-$default_audit_jobs}"
workspace_check=0
grouped_mode=0
grouped_explicit=0
gate_core=0
core_requested=0
core_path="${EIKONAL_GATE_CORE_PATH:-$eikonal/_eikonal-fasl/eikonal.core}"
core_safe_file="$eikonal/dev/audits/core-safe.txt"
fast_mode=0
fast_skip_file="$eikonal/dev/audits/slow-edge.txt"
list_audits=0
audit_only_raw=""
changed_given=0
changed_base=""
while [ $# -gt 0 ]; do
    case "$1" in
        --full) full=1 ;;
        --quick) quick_mode=1; full=1; grouped_mode=0; grouped_explicit=1 ;;
        --advisory) advisory=1 ;;
        --jobs)
            if [ $# -lt 2 ]; then echo "--jobs 需要一个数字" >&2; exit 2; fi
            audit_jobs="$2"; shift ;;
        --jobs=*) audit_jobs="${1#--jobs=}" ;;
        --workspace) workspace_check=1 ;;
        --fast|--core|--changed|--changed=*|--grouped|--no-grouped)
            echo "$1 已退役：门禁只跑 --quick / --full / --only / --list" >&2
            exit 2 ;;
        --only)
            if [ $# -lt 2 ]; then
                echo "--only 需要一个 glob 参数，例如 --only 'chat-*'" >&2
                exit 2
            fi
            audit_only_raw="$2"
            shift
            ;;
        --only=*) audit_only_raw="${1#--only=}" ;;
        --list) list_audits=1 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "unknown argument: $1" >&2
            exit 2
            ;;
    esac
    shift
done

# --quick 有自己的一份报告：不能让一次快速检查覆盖 gate-report.sexp（周检/
# nightly 归档读它）。quick 的结果只用于人看和 `make check` 的退出码。
if [ "$quick_mode" = 1 ] && [ "$report_path" = "$eikonal/dev/gate-report.sexp" ]; then
    report_path="$eikonal/dev/gate-report-quick.sexp"
    report_scope="quick"
fi

# --only 用逗号分隔的 glob：--only 'chat-*,layout-*'
declare -A quick_set=()
if [ "$quick_mode" = 1 ]; then
    if [ ! -f "$quick_skip_file" ]; then
        echo "--quick 找不到审计名单：$quick_skip_file" >&2
        exit 2
    fi
    while IFS= read -r _quick_line; do
        case "$_quick_line" in
            ''|';'*) continue ;;
        esac
        quick_set[$_quick_line]=1
    done < "$quick_skip_file"
    [ "${#quick_set[@]}" -gt 0 ] || { echo "$quick_skip_file 里没有审计名" >&2; exit 2; }
fi

audit_only=()
audit_only_active=0
if [ -n "$audit_only_raw" ]; then
    IFS=',' read -r -a audit_only <<< "$audit_only_raw"
    audit_only_active=1
fi

audit_matches() {
    local name=$1 pat
    # --quick 只看 quick-core.txt 里的名字。名单见选法说明：历史失败过的
    # + 保护当前改动面的，不是「重要的都放进来」。
    if [ "$quick_mode" = 1 ] && [ "${quick_set[$name]:-0}" != 1 ]; then
        return 1
    fi
    if [ ${#audit_only[@]} -eq 0 ]; then
        # 空的选择集有两种意思：没给过滤器（全跑），或 --changed 选中了 0 个。
        [ "$audit_only_active" = 1 ] && return 1
        return 0
    fi
    for pat in "${audit_only[@]}"; do
        # shellcheck disable=SC2254
        case "$name" in $pat) return 0 ;; esac
    done
    return 1
}

declare -A fast_skip=()
if [ -f "$fast_skip_file" ]; then
    while IFS= read -r _fast_line; do
        case "$_fast_line" in
            ''|';'*) continue ;;
        esac
        fast_skip[$_fast_line]=1
    done < "$fast_skip_file"
fi

# EX4.5：手动审计只在 --only/--list 显式点名时登记；--quick/--full 仍是 8 条。
manual_audit_names=(eikon-latex-compile export-pane-svg approval-choice
                    math-glyph-fallback caret-repaint)
if [ "$audit_only_active" = 1 ]; then
    for _manual_name in "${manual_audit_names[@]}"; do
        audit_names+=("$_manual_name")
    done
fi

recompute_selection() {
    audit_selected=()
    for _audit_name in "${audit_names[@]}"; do
        if audit_matches "$_audit_name"; then
            # --fast 只裁默认全量；显式 --only/--changed 仍然想跑哪个就跑哪个。
            if [ "$fast_mode" = 1 ] && [ "$audit_only_active" = 0 ] \
               && [ "${fast_skip[$_audit_name]:-0}" = 1 ]; then
                continue
            fi
            audit_selected+=("$_audit_name")
        fi
    done
    audit_total=${#audit_selected[@]}
}
recompute_selection

if [ "$fast_mode" = 1 ] && [ "$audit_only_active" = 0 ] && [ "$list_audits" = 0 ]; then
    say "=== fast: 跳过 $((${#audit_names[@]} - audit_total)) 个边缘审计（slow-edge.txt），保留 $audit_total 项 ==="
fi

if [ "$list_audits" = 1 ]; then
    if [ "$audit_total" -eq 0 ]; then
        echo "--only 没有匹配到任何审计：$audit_only_raw" >&2
        exit 2
    fi
    printf '%s\n' "${audit_selected[@]}"
    echo "=== $audit_total 个审计（脚本里共 ${#audit_names[@]} 个）==="
    exit 0
fi

if [ "${EIKONAL_GATE_CORE:-0}" = 1 ]; then core_requested=1; fi

declare -A core_safe=()
if [ -f "$core_safe_file" ]; then
    while IFS= read -r _core_line; do
        case "$_core_line" in
            ''|';'*) continue ;;
        esac
        core_safe[$_core_line]=1
    done < "$core_safe_file"
fi

core_eligible() { [ "${core_safe[$1]:-0}" = 1 ]; }

if [ "$core_requested" = 1 ]; then
    if [ ! -f "$core_path" ]; then
        say "CORE-OFF: $core_path 不存在，全部走源码"
    else
        _stale=$(sbcl --core "$core_path" --non-interactive \
                      --eval '(format t "~a" (getf (eikonal.editor.base::image-status) :stale))' \
                      2>/dev/null | tail -n 1)
        if [ "$_stale" = "NIL" ]; then
            gate_core=1
            _n=0
            for _audit_name in "${audit_selected[@]}"; do core_eligible "$_audit_name" && _n=$((_n + 1)); done
            say "=== core: 白名单命中 $_n/$audit_total 个审计（$core_path）==="
        else
            say "CORE-OFF: core stale（$_stale），全部走源码"
        fi
    fi
fi

if [ -n "$audit_only_raw" ]; then
    if [ "$audit_total" -eq 0 ]; then
        echo "--only 没有匹配到任何审计：$audit_only_raw" >&2
        exit 2
    fi
    report_scope="only"
    if [ "$full" != 1 ]; then
        say "=== 指定了 --only，自动启用 --full（审计只在 --full 下跑） ==="
        full=1
    fi
fi

if [ "$grouped_mode" = 1 ] && [ "$full" != 1 ]; then
    say "=== 指定了 --grouped，自动启用 --full（审计只在 --full 下跑） ==="
    full=1
fi

# --changed：由 manifest 选审计；未映射就回落 --full。
# EIKONAL_CHANGED_PATHS_FILE 只给测试用：跳过 git，直接读改动列表。
if [ "$changed_given" = 1 ] && [ "$full" != 1 ]; then
    full=1
    report_scope="changed"
    changed_args=(--base "${changed_base:-HEAD}")
    [ -n "${EIKONAL_CHANGED_PATHS_FILE:-}" ] && changed_args=(--paths-file "$EIKONAL_CHANGED_PATHS_FILE" "${changed_args[@]}")
    changed_err=$(mktemp "${TMPDIR:-/tmp}/eikonal-changed.XXXXXX")
    changed_code=0
    changed_names=$(python3 "$here/changed-audits.py" "${changed_args[@]}" 2>"$changed_err") \
        || changed_code=$?
    if [ "$changed_code" = 0 ]; then
        audit_only=()
        while IFS= read -r _line; do
            [ -n "$_line" ] && audit_only+=("$_line")
        done <<< "$changed_names"
        audit_only_active=1
        recompute_selection
        if [ "$audit_total" -eq 0 ]; then
            say "=== --changed：没有审计需要跑（只改了文档） ==="
        else
            say "=== --changed：选中 $audit_total 个审计 ==="
        fi
    elif [ "$changed_code" = 3 ]; then
        cat "$changed_err" >&2
        say "=== --changed 回落 --full ==="
        report_scope="full"
        audit_only=()
        audit_only_active=0
        recompute_selection
    else
        cat "$changed_err" >&2
        rm -f "$changed_err"
        exit 2
    fi
    rm -f "$changed_err"
fi

# 2026-11-23：分组 runner 退役。--full 也只跑显式注册的 8 条核心审计，
# 不再按 groups.sexp 合镜像；--grouped/--no-grouped 保留为显式错误。

if [ "$full" = 1 ] && [ "$report_scope" = "structure" ]; then
    report_scope="full"
fi

# 整条 gate 的输出同时落进 dev/.gate.log：跑到一半也能 tail 出进度。
# 嵌套 gate（EIKONAL_GATE_LOCK_HELD=1，如 check-self-hosting 里嵌的 make check）
# 不再开 tee，输出直接进父 gate 的日志。EIKONAL_GATE_LOG_TEE=0 可关掉。
if [ "${EIKONAL_GATE_LOG_TEE:-1}" = 1 ] && [ "${EIKONAL_GATE_LOCK_HELD:-0}" != 1 ] \
        && command -v tee >/dev/null 2>&1; then
    exec > >(tee -a "$gate_log") 2>&1
fi

# 门禁密闭：check / audit / workspace / packages 共用同一套 fasl 与 checkout。
# 用一把 flock 串行化整个 gate；子 gate（check-self-hosting 里嵌的 make check）
# 通过 EIKONAL_GATE_LOCK_HELD 跳过重复加锁，避免自锁。
# 撞上锁不要盲等：默认最多等 300s（EIKONAL_GATE_LOCK_TIMEOUT 可调），等待期间
# 用 dev/gate-status.sh / tail -n 20 dev/.gate.log 看另一个门禁跑到哪一步。
if [ "${EIKONAL_GATE_LOCK_HELD:-0}" != 1 ] && command -v flock >/dev/null 2>&1; then
    lock_wait="${EIKONAL_GATE_LOCK_TIMEOUT:-300}"
    exec 9>"$eikonal/.eikonal-gate.lock"
    if ! flock -n 9; then
        say "=== 另一个门禁正在跑；最多等 ${lock_wait}s。看进度：dev/gate-status.sh ===" >&2
        if ! flock -w "$lock_wait" 9; then
            say "=== 等待门禁锁超时（${lock_wait}s）；放弃本次运行。先看 dev/gate-status.sh ===" >&2
            exit 2
        fi
        say "=== 拿到门禁锁，继续 ===" >&2
    fi
    export EIKONAL_GATE_LOCK_HELD=1
fi

report_started=$(date '+%Y-%m-%dT%H:%M:%S%:z')
say "=== gate start $(date '+%Y-%m-%d %H:%M:%S')  args:${gate_args:-<none>} ==="
trap cleanup EXIT

say "=== 1/2 eikonal structure: document, editor, narrow chat backend ==="

# 结构段的两类步骤：
#   blocking  —— 代码能不能装起来、依赖闭包对不对。--quick 也阻断。
#   advisory  —— 记账类（风格/棘轮/trailer/文档事实）。--quick 只警告；
#                --full（周检）仍然阻断，因为周检就是用来收这些账的。
# 这样一次打字改动的 `make check` 不会被 11 条历史 trailer 或一份过期文档挡死，
# 而周末的 full 仍然会告诉你账没平。
structure_step() {
    local kind=$1 label=$2
    shift 2
    if "$@"; then
        say "  ok    $label"
        return 0
    fi
    if [ "$kind" = advisory ] && { [ "$quick_mode" = 1 ] || [ "$advisory" = 1 ]; }; then
        say "  警告  $label（不阻断；周检收口）"
        structure_failures+=("$label")
        return 0
    fi
    say "  FAIL  $label"
    return 1
}

# 依赖闭包 + 窄 chat 后端能不能装起来：这是 `--quick` 也阻断的底线。
structure_step blocking structure \
    env -C "$eikonal" sbcl --non-interactive --load "$here/check-structure.lisp"

if [ "${#structure_failures[@]}" -gt 0 ]; then
    say "=== 结构警告 ${#structure_failures[@]} 项（不阻断）：${structure_failures[*]} ==="
fi

say "=== 2/2 editor build (no window) ==="
# `-o pipefail` 必须显式带进子 shell：外层 SET -O PIPEFAIL 不传给 BASH -C，
# 少了它 RUN.SH 的失败退出码会被 TAIL 吃掉，构建坏了这一步照样报 ok（2026-11-21）。
structure_step blocking editor-build \
    bash -o pipefail -c 'cd "$1" && EIKONAL_PACKAGES=0 EIKONAL_PACKAGE_AUTO_LOAD=none EIKONAL_RUN=0 ./run.sh | tail -n 4' _ "$eikonal"

if [ "$workspace_check" = 1 ]; then
    say "=== workspace: harness umbrella freshness ==="
    python3 "$harness/tools/generate-umbrellas.py" --check

    say "=== workspace: full harness core + host umbrellas ==="
    ( cd "$eikonal" && sbcl --non-interactive --load "$here/check-workspace.lisp" )
fi

if [ "$full" = 1 ]; then
    # 审计的失败以**两种方式**暴露：非零退出，或输出里带「失败数 = N（N>0）」/
    # 「@@@ 失败 ...」/「@@@ 出错」/「@@@ xxx-FAILED」。以前只看退出码，脚本自己
    # 打印「失败数 = 2」却正常退出时整条门禁仍绿。
    #
    # 每个审计都有超时；状态目录指到临时目录，避免窗口位置/聊天落盘写进真实
    # ~/.eikonal.d。组之间按 --jobs 并行（组内仍共享一个镜像），其余单审计也
    # 并行；会写 fasl 或怕 CPU 争抢的审计（serial_audit 名单）仍单独串行。
    audit_state=$(mktemp -d "${TMPDIR:-/tmp}/eikonal-audit-state.XXXXXX")

    # 每个审计用私有 fasl 树（hardlink 复制共享 user-cache）：共享缓存只有 prewarm
    # 在写；worker 自己的编译落在自己的树里，避免「一个进程在写 fasl、另一个在
    # load」的竞争（B3 残余，ASDF 没有跨进程编译锁）。hardlink 复制 ~75ms。
    fasl_private_root="$eikonal/_eikonal-fasl/private-$$"
    rm -rf "$fasl_private_root"
    mkdir -p "$fasl_private_root"

    private_fasl_for() {
        local name=$1 dir entry base root="$eikonal/_eikonal-fasl"
        dir="$fasl_private_root/$name-$RANDOM"
        mkdir -p "$dir"
        # 镜像整个 fasl 根，不只是一个 user-cache/：
        #   user-cache/       Quicklisp 依赖的 fasl
        #   eikonal/、eikonal.clim/、eikonal.harness/、eikonal.<pkg>/
        #                     workspace 源码经 output-translations 落在这里
        # 早先只复制 user-cache，于是每个审计都把编辑器整棵树（约 40MB）重编一遍，
        # 一个 6s 的审计变成 60s——`--quick <60s` 的目标就是被这个吃掉的。
        # core 与日志不复制：审计不读它们，78MB 的 core 还会拖慢每次拷贝。
        for entry in "$root"/*; do
            base=$(basename "$entry")
            case "$base" in
                private-*|*.core|*.core.meta|*.log|.keep) continue ;;
            esac
            cp -al "$entry" "$dir/" 2>/dev/null || cp -a "$entry" "$dir/"
        done
        printf '%s/' "$dir"
    }
    audit_index=0
    # ---- 单审计：结果记录 / 串行 / 并行 -------------------------------------

    # 结果记录（串行与并行共用）：解析 checks/failures、打印失败、写 gate-report。
    process_audit_result() {
        local name=$1 code=$2 out=$3 started_at=$4 ended_at=$5 retried=${6:-0}
        local checks failures status=:ok duration
        # 门禁报告的数字是尽力而为：解析不到就写 NIL，不参与判定。
        checks=$(printf '%s\n' "$out" \
            | grep -oE '检查数 = [0-9]+|检查 [0-9]+ 项|检查 [0-9]+ ' \
            | tail -n 1 | grep -oE '[0-9]+' || true)
        failures=$(printf '%s\n' "$out" \
            | grep -oE '失败数 = [0-9]+' | tail -n 1 | grep -oE '[0-9]+' || true)
        duration=$(( (${ended_at:-$started_at} - started_at) / 1000000 ))
        if [ "$code" -ne 0 ]; then
            status=:failed
            # 非零退出但可能没有 @@@ 失败行：把失败行与输出末尾留下，别只报一个 (exit)。
            printf '%s\n' "$out" | grep -E '@@@ 失败|@@@ 出错' | tail -n 10 >&2 || true
            echo "--- $name failed (exit $code); last 30 lines ---" >&2
            printf '%s\n' "$out" | tail -n 30 >&2
            # 完整输出留在 dev/audits/_failure-<name>.log（*.log 已 gitignore）。
            printf '%s\n' "$out" > "$eikonal/dev/audits/_failure-$name.log"
            echo "--- full output: dev/audits/_failure-$name.log" >&2
            audit_failures="$audit_failures $name(exit)"
        elif printf '%s\n' "$out" | grep -qE \
                '@@@ 失败 |@@@ 出错|失败数 = [1-9]|@@@ FAILED|@@@ [A-Z][A-Z-]*-FAIL'; then
            status=:failed
            printf '%s\n' "$out" | grep -E \
                '@@@ 失败 |@@@ 出错|失败数 = [1-9]|@@@ FAILED|@@@ [A-Z][A-Z-]*-FAIL' \
                | tail -n 10 >&2 || true
            audit_failures="$audit_failures $name"
        fi
        if [ "$retried" -gt 0 ]; then
            echo "--- 注意：$name 首次失败、重跑通过（记 :retried $retried）---" >&2
        fi
        report_entries+=("(:name \"$name\" :status $status :exit $code :duration-ms $duration :checks ${checks:-nil} :failures ${failures:-0} :retried $retried)")
        # DL1 D4：一行结束/耗时。start 行在 RUN_AUDIT 里；并行时先后交错，但每个
        # 审计各有一对，能直接看出「卡在谁身上」。
        say "=== audit end: $name status=$status exit=$code duration=${duration}ms retried=$retried ==="
    }

    # 这些审计不能并行：file-io 写临时文件/状态，chat-send 带离屏 frame；
    # 排干队列单独跑，避免目录/状态互踩。
    serial_audit() {
        case "$1" in
            file-io|chat-send) return 0 ;;
            *) return 1 ;;
        esac
    }

    # DL1 D4：单审计挂起上限默认 180s（EIKONAL_AUDIT_TIMEOUT 可调）。两个例外
    # 保留 900s：self-hosting 重编译 fasl、runtime-recovery 冷启动两个完整 SBCL。
    audit_timeout_for() {
        local name=$1 value="${EIKONAL_AUDIT_TIMEOUT:-180}"
        [ "$name" = self-hosting ] && value="${EIKONAL_SELF_HOSTING_TIMEOUT:-900}"
        [ "$name" = runtime-recovery ] && value="${EIKONAL_RUNTIME_RECOVERY_TIMEOUT:-900}"
        printf '%s' "$value"
    }

    run_serial_audit() {
        local name=$1
        shift
        local -a cmd=("$@")
        local out code attempts=0 retried=0 started_at ended_at
        local retries="${EIKONAL_AUDIT_RETRIES:-1}"
        local fasl_dir
        fasl_dir=$(private_fasl_for "$name")
        local -a fasl_env=("EIKONAL_FASL_DIR=$fasl_dir")
        local audit_timeout
        audit_timeout=$(audit_timeout_for "$name")
        # SDL2/CLIM 的离屏 teardown 偶尔在全部断言通过后 abort（C 侧 double-free，
        # 不是断言失败）。退出码失败重跑一次；断言失败不重跑。
        while :; do
            attempts=$((attempts + 1))
            started_at=$(date +%s%N)
            # EIKONAL_AUDIT_TIMEOUT / EIKONAL_AUDIT_NAME 也传给审计进程：
            # audit-support 的看门狗据此在 timeout 杀掉之前 dump 现场（DL1 D3）。
            out=$( cd "$eikonal/dev/audits" && \
                   env "${fasl_env[@]}" EIKONAL_STATE_DIR="$audit_state/" \
                   EIKONAL_GATE_LOCK_HELD=1 \
                   EIKONAL_AUDIT_TIMEOUT="$audit_timeout" \
                   EIKONAL_AUDIT_NAME="$name" \
                   timeout "$audit_timeout" "${cmd[@]}" 2>&1 ) && code=0 || code=$?
            ended_at=$(date +%s%N)
            printf '%s\n' "$out" | grep -E '@@@' | tail -n 5 || true
            [ "$code" -eq 0 ] && break
            if [ "$attempts" -le "$retries" ]; then
                printf '%s\n' "$out" > "$eikonal/dev/audits/_failure-$name.first.log"
                retried=$((retried + 1))
                echo "--- $name exit $code；重跑（$attempts/$retries）---" >&2
                sleep 1
            else
                break
            fi
        done
        process_audit_result "$name" "$code" "$out" "$started_at" "$ended_at" "$retried"
        rm -rf "$fasl_dir"
        # 注：不再补 re-prewarm。每审计私有 fasl 树之后，共享缓存只有 prewarm 写；
        # platform-self / self-hosting 的子进程都继承私有 EIKONAL_FASL_DIR，
        # self-hosting 还原源码时也还原 mtime，共享缓存不会被改脏。
    }

    queue_names=()
    queue_cmds=()
    declare -A slot_pid=() slot_dir=() slot_name=() slot_fasl=()
    running=0

    launch_queued() {
        local idx=$1 name=${queue_names[$idx]} dir fasl_dir audit_timeout
        dir=$(mktemp -d "$audit_state/job.XXXXXX")
        fasl_dir=$(private_fasl_for "$name")
        audit_timeout=$(audit_timeout_for "$name")
        slot_dir[$idx]=$dir
        slot_name[$idx]=$name
        slot_fasl[$idx]=$fasl_dir
        (
            date +%s%N > "$dir/start"
            cd "$eikonal/dev/audits" || { echo 1 > "$dir/code"; exit 0; }
            EIKONAL_FASL_DIR="$fasl_dir" EIKONAL_STATE_DIR="$dir/" \
                EIKONAL_GATE_LOCK_HELD=1 \
                EIKONAL_AUDIT_TIMEOUT="$audit_timeout" EIKONAL_AUDIT_NAME="$name" \
                timeout "$audit_timeout" \
                bash -c "${queue_cmds[$idx]}" > "$dir/out" 2>&1
            echo $? > "$dir/code"
            date +%s%N > "$dir/end"
        ) &
        slot_pid[$!]=$idx
        running=$((running + 1))
    }

    finish_parallel() {
        local pid=$1
        local idx=${slot_pid[$pid]:-}
        [ -z "$idx" ] && return 0
        local dir=${slot_dir[$idx]} name=${slot_name[$idx]} fasl_dir=${slot_fasl[$idx]:-}
        local code out started_at ended_at retried=0
        code=$(cat "$dir/code" 2>/dev/null || echo 1)
        out=$(cat "$dir/out" 2>/dev/null || true)
        started_at=$(cat "$dir/start" 2>/dev/null || date +%s%N)
        ended_at=$(cat "$dir/end" 2>/dev/null || date +%s%N)
        printf '%s\n' "$out" | grep -E '@@@' | tail -n 5 || true
        # 退出码失败重跑一次，和串行路径同一语义。第一次的输出单独留一份
        # （_failure-<name>.first.log），否则重跑成功就丢了现场。
        if [ "$code" -ne 0 ]; then
            printf '%s\n' "$out" > "$eikonal/dev/audits/_failure-$name.first.log"
        fi
        if [ "$code" -ne 0 ] && [ "${EIKONAL_AUDIT_RETRIES:-1}" -ge 1 ]; then
            retried=1
            echo "--- $name exit $code；重跑（1/1）---" >&2
            mkdir -p "$dir/retry"
            started_at=$(date +%s%N)
            local retry_timeout
            retry_timeout=$(audit_timeout_for "$name")
            out=$( cd "$eikonal/dev/audits" && \
                   EIKONAL_FASL_DIR="$fasl_dir" EIKONAL_STATE_DIR="$dir/retry/" \
                   EIKONAL_GATE_LOCK_HELD=1 \
                   EIKONAL_AUDIT_TIMEOUT="$retry_timeout" EIKONAL_AUDIT_NAME="$name" \
                   timeout "$retry_timeout" \
                   bash -c "${queue_cmds[$idx]}" 2>&1 ) && code=0 || code=$?
            ended_at=$(date +%s%N)
            printf '%s\n' "$out" | grep -E '@@@' | tail -n 5 || true
        fi
        process_audit_result "$name" "$code" "$out" "$started_at" "$ended_at" "$retried"
        rm -rf "$dir" "$fasl_dir"
    }

    # 只回收 audit 槽。group 进程也是同一个 shell 的后台子进程，`wait -n`
    # 可能先回收它们；以前这里无条件 running-1，会把 slot 数算少、drain 提前
    # 退出（2026-11-11 重叠调度第一版就漏了 4 个审计的结果）。非 slot 的 pid
    # 直接跳过（它已经被 wait 回收，后面收集 group 结果时 wait 会返回非零，
    # 那里本来就 `|| true`）。
    reap_one_parallel() {
        local pid idx
        while [ "$running" -gt 0 ]; do
            wait -n -p pid || true
            [ -z "${pid:-}" ] && return 1
            idx=${slot_pid[$pid]:-}
            if [ -n "$idx" ]; then
                running=$((running - 1))
                finish_parallel "$pid"
                return 0
            fi
        done
        return 1
    }

    enqueue_audit() {
        local name=$1
        shift
        local q idx
        printf -v q '%q ' "$@"
        queue_names+=("$name")
        queue_cmds+=("$q")
        idx=$(( ${#queue_names[@]} - 1 ))
        while [ "$running" -ge "$audit_jobs" ]; do
            reap_one_parallel || break
        done
        launch_queued "$idx"
    }

    drain_audits() {
        while [ "$running" -gt 0 ]; do
            reap_one_parallel || break
        done
    }

    run_audit() {
        local name=$1
        shift
        local -a cmd=("$@")
        if [ "$gate_core" = 1 ] && core_eligible "$name"; then
            local -a wrapped=()
            local inserted=0 _word
            for _word in "${cmd[@]}"; do
                if [ "$inserted" = 0 ] && [ "$_word" = sbcl ]; then
                    wrapped+=(sbcl --core "$core_path")
                    inserted=1
                else
                    wrapped+=("$_word")
                fi
            done
            if [ "$inserted" = 1 ]; then
                cmd=("EIKONAL_CORE=$core_path" "${wrapped[@]}")
            fi
        fi
        # --grouped 已经跑过的组成员不再单跑。
        if [ "${grouped_ran[$name]:-0}" = 1 ]; then
            return 0
        fi
        # --fast 的跳过必须在 run_audit 里生效（selection 只决定计数）。
        if [ "$fast_mode" = 1 ] && [ "$audit_only_active" = 0 ] \
           && [ "${fast_skip[$name]:-0}" = 1 ]; then
            return 0
        fi
        # --only / --changed 没选中的审计直接跳过；不占下标，进度数字保持连续。
        if ! audit_matches "$name"; then
            return 0
        fi
        audit_index=$((audit_index + 1))
        say "=== audit: $name ($audit_index/$audit_total) ==="
        if [ "$audit_jobs" -gt 1 ] && ! serial_audit "$name"; then
            enqueue_audit "$name" "${cmd[@]}"
        else
            # 串行审计要独占：self-hosting 会重编译 fasl，perf 审计怕 CPU 争抢。
            # 先排干并行队列，避免后台 worker 还在读/写同一个缓存。
            [ "$audit_jobs" -gt 1 ] && drain_audits
            run_serial_audit "$name" "${cmd[@]}"
        fi
    }

    # Cut 3b：分组 runner。成员由 dev/audits/groups.sexp 人工策展；只有整组
    # 成员都被选中（--only/--changed 语义）时才跑组，否则留给单跑。
    # 组：一个成员表 -> 一次 bootstrap + quickload。--jobs>1 时组之间也并行；
    # 每个组仍是独立镜像，成员共享该镜像。
    group_files() { python3 "$here/grouped-audits.py" --files "$1"; }
    group_names() { python3 "$here/grouped-audits.py" --names "$1"; }

    group_selected() {
        local group=$1 name
        for name in $(group_names "$group"); do
            audit_matches "$name" || return 1
        done
        return 0
    }

    group_has_fast_skip() {
        local member _n
        for member in $(group_names "$1"); do
            _n=$(basename "$member" .lisp)
            _n=${_n#check-}
            [ "${fast_skip[$_n]:-0}" = 1 ] && return 0
        done
        return 1
    }

    group_core_safe() {
        local member _n
        for member in $(group_names "$1"); do
            _n=$(basename "$member" .lisp)
            _n=${_n#check-}
            core_eligible "$_n" || return 1
        done
        return 0
    }

    run_group_process() {
        local group=$1 dir=$2 files
        files=$(group_files "$group") || return 0
        mkdir -p "$dir"
        local fasl_dir
        fasl_dir=$(private_fasl_for "group-$group")
        if [ "$gate_core" = 1 ] && group_core_safe "$group"; then
            ( cd "$here/audits" && \
              EIKONAL_CORE="$core_path" \
              EIKONAL_GROUP_FILES="$files" \
              EIKONAL_FASL_DIR="$fasl_dir" \
              EIKONAL_STATE_DIR="$dir/" \
              EIKONAL_AUDIT_TIMEOUT="${EIKONAL_GROUP_TIMEOUT:-600}" \
              EIKONAL_AUDIT_NAME="group-$group" \
              timeout "${EIKONAL_GROUP_TIMEOUT:-600}" \
              sbcl --core "$core_path" --non-interactive --load ../grouped-audits.lisp ) > "$dir/out" 2>&1
        else
            ( cd "$here/audits" && \
              EIKONAL_GROUP_FILES="$files" \
              EIKONAL_FASL_DIR="$fasl_dir" \
              EIKONAL_STATE_DIR="$dir/" \
              EIKONAL_AUDIT_TIMEOUT="${EIKONAL_GROUP_TIMEOUT:-600}" \
              EIKONAL_AUDIT_NAME="group-$group" \
              timeout "${EIKONAL_GROUP_TIMEOUT:-600}" \
              sbcl --non-interactive --load ../grouped-audits.lisp ) > "$dir/out" 2>&1
        fi
        local rc=$?
        echo "$rc" > "$dir/code"
        rm -rf "$fasl_dir"
        return "$rc"
    }

    process_group_result() {
        local group=$1 dir=$2 code out names name audit_name status checks failures ms retried=0
        local found="" entry_status
        code=$(cat "$dir/code" 2>/dev/null || echo 1)
        out=$(cat "$dir/out" 2>/dev/null || true)
        printf '%s\n' "$out" | grep -E '@@@ GROUP-(RESULT|SUMMARY)' | tail -n 20 || true
        # 组进程退出码失败重跑一次；断言失败不重跑。
        if [ "$code" -ne 0 ] && [ "${EIKONAL_AUDIT_RETRIES:-1}" -ge 1 ]; then
            retried=1
            echo "--- group $group exit $code；重跑（1/1）---" >&2
            sleep 1
            run_group_process "$group" "$dir/retry"
            code=$(cat "$dir/retry/code" 2>/dev/null || echo 1)
            out=$(cat "$dir/retry/out" 2>/dev/null || true)
            printf '%s\n' "$out" | grep -E '@@@ GROUP-(RESULT|SUMMARY)' | tail -n 20 || true
        fi
        names=$(group_names "$group")
        while read -r name status checks failures ms; do
            [ -z "$name" ] && continue
            audit_name=$(basename "$name" .lisp)
            audit_name=${audit_name#check-}
            found="$found $audit_name"
            grouped_ran[$audit_name]=1
            audit_index=$((audit_index + 1))
            entry_status=:ok
            if [ "$status" != 0 ]; then
                entry_status=:failed
                audit_failures="$audit_failures $audit_name"
            fi
            report_entries+=("(:name \"$audit_name\" :status $entry_status :exit $status :duration-ms ${ms:-nil} :checks ${checks:-nil} :failures ${failures:-0} :retried $retried)")
        done <<< "$(printf '%s\n' "$out" | sed -n 's/^@@@ GROUP-RESULT //p')"
        # 组进程崩了、某个成员没留下结果：按失败记，不能静默漏审计。
        for name in $names; do
            case " $found " in *" $name "*) continue ;; esac
            grouped_ran[$name]=1
            audit_index=$((audit_index + 1))
            audit_failures="$audit_failures $name(group-crash)"
            report_entries+=("(:name \"$name\" :status :failed :exit ${code:-1} :duration-ms nil :checks nil :failures nil :retried $retried)")
        done
        if [ "$code" -ne 0 ]; then
            printf '%s\n' "$out" > "$eikonal/dev/audits/_failure-group-$group.log"
            echo "--- group $group full output: dev/audits/_failure-group-$group.log" >&2
        fi
        return 0
    }

    run_group() {
        local group=$1 dir
        group_selected "$group" || return 0
        dir="$audit_state/group-$group"
        say "=== group: $group（$(group_names "$group" | wc -l) 个审计，一个镜像） ==="
        run_group_process "$group" "$dir"
        process_group_result "$group" "$dir"
    }

    # 并行前把审计会用到的系统各编译一次：多个 worker 同时 quickload 一个还没
    # 编译的包会抢写同一份 fasl，输的一方会 load 到半成品（COMMAND-ALREADY-PRESENT
    # 就是这么来的）。预热在主进程之外串行做，worker 只读 fasl。
    #
    # 系统清单从审计脚本自己的 quickload 里取，不再手维护：2026-11-10 的
    # chat-document / document-unification 失败就是清单漏了 eikonal.editor
    # （95 个审计都在用它），两个 worker 同时冷编译 completion.lisp。
    prewarm_audit_packages() {
        local systems list=""
        systems=$(
            { grep -rhoE 'ql:quickload "[^"]+"' "$eikonal/dev/audits" \
                  | sed 's/.*"\(.*\)"/\1/'
              # 固定名单兜底：审计里动态拼的系统名或跨仓入口。
              printf '%s\n' eikonal.api eikonal.chat.harness eikonal.markdown \
                  eikonal.eikon eikonal.image eikonal.math \
                  eikonal.pdf eikonal.smex; } \
            | sort -u)
        for _system in $systems; do
            list="$list \"$_system\""
        done
        timeout "${EIKONAL_PREWARM_TIMEOUT:-300}" sbcl --non-interactive \
            --load "$here/bootstrap.lisp" \
            --eval "(handler-bind ((warning (function muffle-warning))) (dolist (s (list$list)) (ignore-errors (ql:quickload s :silent t))))" \
            > "$eikonal/_eikonal-fasl/audit-prewarm.log" 2>&1
    }

    if [ "$audit_jobs" -gt 1 ]; then
        say "=== audit prewarm: 编译审计会用到的包 ==="
        if ! prewarm_audit_packages; then
            # 预热失败就别放并行 worker 出去：它们会互相抢 fasl，红得莫名其妙。
            echo "=== audit prewarm 失败：并行会抢同一份 fasl，中止（日志 _eikonal-fasl/audit-prewarm.log） ===" >&2
            exit 1
        fi
    fi

    if [ "$grouped_mode" = 1 ]; then
        mapfile -t group_list < <(python3 "$here/grouped-audits.py" --list)
        if [ "$audit_jobs" -gt 1 ]; then
            declare -A group_dir=()
            group_pids=()
            group_names_started=()
            # 先标 grouped_ran 再启动：成员不会再被 audit 循环当 solo 排一遍。
            # 结果处理推迟到 audit 循环之后（这里不 wait），让 4 个 group 镜像与
            # 后面的串行/并行审计重叠——group 阶段只占 4 个槽，串行阶段只占 1 个。
            for _group in "${group_list[@]}"; do
                group_selected "$_group" || continue
                # 有成员被 --fast 跳过时整组不跑，让成员单跑，跳过逻辑才生效。
                if [ "$fast_mode" = 1 ] && [ "$audit_only_active" = 0 ] \
                   && group_has_fast_skip "$_group"; then
                    continue
                fi
                for _name in $(group_names "$_group"); do
                    _audit_name=$(basename "$_name" .lisp)
                    _audit_name=${_audit_name#check-}
                    grouped_ran[$_audit_name]=1
                done
                group_dir[$_group]="$audit_state/group-$_group"
                group_names_started+=("$_group")
                say "=== group: $_group（$(group_names "$_group" | wc -l) 个审计，一个镜像） ==="
                ( run_group_process "$_group" "${group_dir[$_group]}" ) &
                group_pids+=($!)
            done
        else
            for _group in "${group_list[@]}"; do
                run_group "$_group"
            done
        fi
    fi


    # 审计按注册顺序跑；并行 worker 用 --jobs 控制。
    # 2026-11-23 大幅收缩：只留 8 条核心行为审计。
    # 判据：document 数据完整性 / 写路径 / API 契约 / agent 工具面 /
    # 基础文件与编辑操作。其余审计已退役，不再随门禁维护。
    run_audit document-model sbcl --non-interactive --load check-document-model.lisp
    run_audit document-transaction sbcl --non-interactive --load check-document-transaction.lisp
    run_audit document-paths sbcl --non-interactive --load check-document-paths.lisp
    run_audit document-bypass sbcl --non-interactive --load check-document-bypass.lisp
    run_audit document-shape sbcl --non-interactive --load check-document-shape.lisp
    run_audit tree-editing sbcl --non-interactive --load check-tree-editing.lisp
    run_audit file-io sbcl --non-interactive --load check-file-io.lisp
    run_audit api-surface sbcl --non-interactive --load check-api-surface.lisp

    # 手动审计：只在 --only 点名时跑（不占日常 8 条）。用数组调用是为了不被
    # 文件头按 `run_audit <name>` 字面量提取进默认名单。
    if [ "$audit_only_active" = 1 ]; then
        _manual_cmd=(eikon-latex-compile sbcl --non-interactive
                      --load check-eikon-latex-compile.lisp)
        run_audit "${_manual_cmd[@]}"
        _manual_cmd=(export-pane-svg sbcl --non-interactive
                      --load check-export-pane-svg.lisp)
        run_audit "${_manual_cmd[@]}"
        _manual_cmd=(approval-choice sbcl --non-interactive
                      --load check-approval-choice.lisp)
        run_audit "${_manual_cmd[@]}"
        _manual_cmd=(math-glyph-fallback sbcl --non-interactive
                      --load check-math-glyph-fallback.lisp)
        run_audit "${_manual_cmd[@]}"
        _manual_cmd=(caret-repaint sbcl --non-interactive
                      --load check-caret-repaint.lisp)
        run_audit "${_manual_cmd[@]}"
    fi

    drain_audits

    # 收 group 结果（启动时只标了 grouped_ran，没等）：与上面的串行/并行审计重叠。
    if [ "$grouped_mode" = 1 ] && [ "$audit_jobs" -gt 1 ]; then
        for _index in "${!group_pids[@]}"; do
            _group=${group_names_started[$_index]}
            wait "${group_pids[$_index]}" || true
            process_group_result "$_group" "${group_dir[$_group]}"
        done
    fi
fi

if [ -n "$audit_failures" ]; then
    say "=== AUDIT-FAILURES:$audit_failures ==="
    exit 1
fi

say "=== CHECK-ALL-OK ==="
