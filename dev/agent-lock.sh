#!/usr/bin/env bash
# agent-lock.sh --- 弱锁：同一棵工作树上的多个 agent 会话别同时改。
#
#   ./dev/agent-lock.sh acquire "改光标记录"   # 拿锁
#   ./dev/agent-lock.sh status                 # 看谁拿着
#   ./dev/agent-lock.sh release                # 放锁（只放自己的）
#   ./dev/agent-lock.sh release --force        # 清掉别人的（慎用）
#
# 为什么是**弱锁**：DSH 与会话各跑各的进程，谁都可以直接 sed/写盘；仓库里没有
# 守门人。这里只做两件事：一条写在 .git/ 里的租约（owner / pid / 时间 / 备注），
# 和一个统一的 acquire/release 口令。遵守它，两个会话就不会像 2026-12-11 那样
# 互相把对方的复现修绿、再各自以为对方没定位到。
#
# 锁是一个目录（mkdir 原子），里面放 owner 文件；租约 30 分钟自动过期
# （AGENT_LOCK_TTL 秒），进程死了/会话忘了 release 都不会永久占着。锁在 .git/
# 下，不进 git status，也不会被提交。
#
# 环境：
#   AGENT_LOCK_SESSION  锁的主人（默认 $DSH_SESSION_ID，否则 shell pid）
#   AGENT_LOCK_WAIT     acquire 最多等几秒（默认 0；设 600 就是软排队）
#   AGENT_LOCK_TTL      租约过期秒数（默认 1800）
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
lock="$root/.git/agent-worktree.lock"
owner="${AGENT_LOCK_SESSION:-${DSH_SESSION_ID:-shell-$$}}"
wait_seconds="${AGENT_LOCK_WAIT:-0}"
ttl="${AGENT_LOCK_TTL:-1800}"

read_field() {
    # 第 N 行（1-based）；没有就是空。
    sed -n "${1}p" "$lock/owner" 2>/dev/null | tr -d '\n'
}

lock_time() {
    read_field 3
}

is_stale() {
    local t
    t=$(lock_time)
    case "$t" in
        ''|*[!0-9]*) return 0 ;;
    esac
    [ $(($(date +%s) - t)) -ge "$ttl" ]
}

status() {
    if [ ! -d "$lock" ]; then
        echo "free"
        return 0
    fi
    local session pid time note age
    session=$(read_field 1)
    pid=$(read_field 2)
    time=$(lock_time)
    note=$(read_field 4)
    age=$(($(date +%s) - ${time:-0}))
    if is_stale; then
        echo "stale  session=$session pid=$pid age=${age}s note=$note"
    else
        echo "held   session=$session pid=$pid age=${age}s note=$note"
    fi
}

acquire() {
    local note="${1:-working tree edit}"
    local deadline
    deadline=$(($(date +%s) + wait_seconds))
    while :; do
        if mkdir "$lock" 2>/dev/null; then
            {
                printf '%s\n' "$owner"
                printf '%s\n' "$$"
                printf '%s\n' "$(date +%s)"
                printf '%s\n' "$note"
            } > "$lock/owner"
            echo "acquired: session=$owner pid=$$ note=$note"
            return 0
        fi
        # 目录已存在：看它是不是过期/死进程。
        if is_stale; then
            rm -rf "$lock"
            continue
        fi
        local session pid
        session=$(read_field 1)
        pid=$(read_field 2)
        if [ "$session" = "$owner" ]; then
            # 同一个会话重复 acquire：续租，不报错。
            printf '%s\n%s\n%s\n%s\n' "$owner" "$$" "$(date +%s)" "$note" > "$lock/owner"
            echo "acquired (renewed): session=$owner note=$note"
            return 0
        fi
        if [ "$(date +%s)" -ge "$deadline" ]; then
            echo "busy: session=$session pid=$pid age=$(($(date +%s) - $(lock_time)))s note=$(read_field 4)" >&2
            echo "  run './dev/agent-lock.sh status'; AGENT_LOCK_WAIT=600 to queue." >&2
            return 1
        fi
        sleep 2
    done
}

release() {
    local force=0
    [ "${1:-}" = "--force" ] && force=1
    if [ ! -d "$lock" ]; then
        echo "released: (free)"
        return 0
    fi
    local session
    session=$(read_field 1)
    if [ "$force" -eq 1 ] || [ "$session" = "$owner" ] || is_stale; then
        rm -rf "$lock"
        echo "released: session=$owner"
        return 0
    fi
    echo "not yours: held by $session (release --force to override)" >&2
    return 1
}

case "${1:-status}" in
    acquire) acquire "${2:-}" ;;
    release) release "${2:-}" ;;
    status) status ;;
    *) echo "usage: $0 acquire [note] | release [--force] | status" >&2; exit 2 ;;
esac
