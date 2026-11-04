#!/bin/sh
# 审计：工具链版本快照 vs 当前环境（Q1-B4）。**只报告，不判红**。
#
#   dev/audits/check-versions.sh
#
# 为什么只报告：换机器/升级 SBCL 本来就会让版本变，那不该拦住一次提交；但「环境不对」
# 又是最费时间的排查方向（字体度量、SDL2 行为、输入法）。所以把差异打印出来，让人一眼
# 看出「这台机器和记录不一致」，而不是等一个像素级审计莫名其妙地红。
#
# 唯一会失败的情况：dev/versions.sexp 丢了或读不出 :recorded —— 没有基线就没法比对。
set -u

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/../.." && pwd)
snapshot="$eikonal/dev/versions.sexp"
failures=0

if [ ! -f "$snapshot" ]; then
    echo "@@@ 失败 缺 dev/versions.sexp（工具链基线）"
    exit 1
fi

recorded=$(sed -n 's/.*:recorded "\([^"]*\)".*/\1/p' "$snapshot" | head -n 1)
if [ -z "$recorded" ]; then
    echo "@@@ 失败 dev/versions.sexp 里读不出 :recorded"
    exit 1
fi

recorded_field() {
    sed -n "s/.*:$1 \"\([^\"]*\)\".*/\1/p" "$snapshot" | head -n 1
}

current_sbcl=$(sbcl --version 2>/dev/null | sed 's/^SBCL //')
current_dist=$(sed -n 's/^version: *//p' "$HOME/.quicklisp/dists/quicklisp/distinfo.txt" 2>/dev/null | head -n 1)
current_sdl2=$(sdl2-config --version 2>/dev/null || pkg-config --modversion sdl2 2>/dev/null)
current_fcitx=$(fcitx5 --version 2>/dev/null | head -n 1)
current_os=$(sed -n 's/^PRETTY_NAME="\(.*\)"/\1/p' /etc/os-release 2>/dev/null)
current_kernel=$(uname -r)

report() {
    field=$1
    current=$2
    recorded_value=$(recorded_field "$field")
    if [ -z "$current" ]; then
        printf '@@@ 通过 %-14s 记录=%s 当前=探测不到\n' "$field" "${recorded_value:-?}"
    elif [ "$current" = "$recorded_value" ]; then
        printf '@@@ 通过 %-14s %s\n' "$field" "$current"
    else
        printf '@@@ 通过 %-14s 记录=%s 当前=%s（不一致：只报告，不判红）\n' \
            "$field" "${recorded_value:-?}" "$current"
    fi
}

echo "@@@ 版本快照采样于 $recorded"
report os "$current_os"
report kernel "$current_kernel"
report sbcl "$current_sbcl"
report quicklisp-dist "$current_dist"
report sdl2 "$current_sdl2"
report fcitx "$current_fcitx"
printf '@@@ 通过 %-14s %s\n' fonts "$(recorded_field fonts)"

echo "@@@ 检查数 = 9，失败数 = $failures（版本差异只报告，不算失败）"
exit 0
