#!/bin/sh
# dev/tools/install-nightly.sh --- 给 nightly 门禁装定时器（Q2-B4）。
#
# 为什么不在仓库里直接跑：nightly 要的是「每天到点自动跑」，不是门禁的一部分。
# 这个脚本只做一件事：把 dev/tools/nightly-gate.py --once 交给系统调度器
# （优先 systemd user timer，其次 crontab），并把仓库路径写死在 unit 里。
#
# 用法：
#   dev/tools/install-nightly.sh                 # 03:30，自动选 systemd / cron
#   dev/tools/install-nightly.sh --at 04:15     # 改时间
#   dev/tools/install-nightly.sh --print         # 只打印会写什么，不动系统
#   dev/tools/install-nightly.sh --uninstall     # 摘掉
#
# 说明：写入 ~/.config/systemd/user/ 或 crontab 属于仓库外的机器状态；脚本不会
# 自己跑，什么时候装由你自己决定。装完先 `dev/tools/nightly-gate.py --once`
# 手动跑一次，确认报告落在 dev/reports/。
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)

at_time="03:30"
mode="auto"
while [ $# -gt 0 ]; do
    case "$1" in
        --at) at_time=${2:?}; shift 2 ;;
        --print) mode="print"; shift ;;
        --uninstall) mode="uninstall"; shift ;;
        -h|--help)
            sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "install-nightly: 不认识的参数 $1" >&2; exit 2 ;;
    esac
done

case "$at_time" in
    [0-2][0-9]:[0-5][0-9]) ;;
    *) echo "install-nightly: --at 要 HH:MM（拿到 $at_time）" >&2; exit 2 ;;
esac
hour=${at_time%:*}
minute=${at_time#*:}
# systemd 的 OnCalendar 不认前导零以外的花活；cron 认 5 段。
clean_hour=$(printf '%d' "$hour")
clean_minute=$(printf '%d' "$minute")

config_home=${XDG_CONFIG_HOME:-$HOME/.config}
unit_dir="$config_home/systemd/user"
service="$unit_dir/eikonal-gate.service"
timer="$unit_dir/eikonal-gate.timer"
cron_marker="# eikonal-nightly"

# 这台机器可能是 SSH/无 bus 会话：探测和调用都要超时，别把安装脚本挂死。
systemd_user_available() {
    timeout 3 systemctl --user show-environment >/dev/null 2>&1
}

cron_available() {
    timeout 3 crontab -l >/dev/null 2>&1 \
        || timeout 3 crontab -l 2>&1 | grep -q "no crontab"
}

write_units() {
    mkdir -p "$unit_dir"
    cat >"$service" <<EOF
[Unit]
Description=eikonal nightly gate（dev/tools/nightly-gate.py --once）
After=network.target

[Service]
Type=oneshot
WorkingDirectory=$root
ExecStart=$root/dev/tools/nightly-gate.py --once --jobs 4
Nice=10
EOF
    cat >"$timer" <<EOF
[Unit]
Description=eikonal nightly gate timer

[Timer]
OnCalendar=*-*-* $clean_hour:$clean_minute:00
Persistent=true

[Install]
WantedBy=timers.target
EOF
}

print_plan() {
    echo "# 仓库：$root"
    if systemd_user_available; then
        echo "# 方式：systemd user timer"
        echo "--- $service"
        cat <<EOF
[Service]
Type=oneshot
WorkingDirectory=$root
ExecStart=$root/dev/tools/nightly-gate.py --once --jobs 4
EOF
        echo "--- $timer"
        echo "OnCalendar=*-*-* $clean_hour:$clean_minute:00"
        echo "Persistent=true"
    else
        echo "# 方式：crontab（systemd user bus 不可用）"
        echo "$clean_minute $clean_hour * * * cd $root && dev/tools/nightly-gate.py --once >> dev/reports/cron.log 2>&1 $cron_marker"
    fi
}

uninstall() {
    if [ -f "$timer" ] || [ -f "$service" ]; then
        timeout 5 systemctl --user disable --now eikonal-gate.timer 2>/dev/null || true
        rm -f "$timer" "$service"
        timeout 5 systemctl --user daemon-reload 2>/dev/null || true
        echo "install-nightly: 已删除 systemd user timer"
    fi
    if crontab -l 2>/dev/null | grep -q "$cron_marker"; then
        crontab -l 2>/dev/null | grep -v "$cron_marker" | crontab -
        echo "install-nightly: 已从 crontab 摘掉"
    fi
}

case "$mode" in
    print) print_plan; exit 0 ;;
    uninstall) uninstall; exit 0 ;;
esac

if systemd_user_available; then
    write_units
    timeout 5 systemctl --user daemon-reload
    timeout 5 systemctl --user enable --now eikonal-gate.timer
    echo "install-nightly: systemd user timer 已装（$at_time）"
    echo "  看状态：systemctl --user list-timers eikonal-gate.timer"
elif cron_available; then
    current=$(timeout 3 crontab -l 2>/dev/null | grep -v "$cron_marker" || true)
    {
        [ -n "$current" ] && printf '%s\n' "$current"
        printf '%s %s * * * cd %s && dev/tools/nightly-gate.py --once >> dev/reports/cron.log 2>&1 %s\n' \
               "$clean_minute" "$clean_hour" "$root" "$cron_marker"
    } | timeout 3 crontab -
    echo "install-nightly: crontab 已装（$at_time）"
    echo "  看状态：crontab -l | grep eikonal-nightly"
else
    echo "install-nightly: 这台机器上没有可用的 systemd user bus 或 crontab。" >&2
    echo "  可以手动把下面这行放进你自己的调度器：" >&2
    print_plan >&2
    exit 1
fi
