#!/usr/bin/env bash
# 干净环境冷启动：build 镜像 → 构建 + 离屏冒烟（Q1-B1/B2）。
#
#   dev/bootstrap-container.sh                 # 挂当前工作区（最快，验证工具链）
#   dev/bootstrap-container.sh --clone         # 从 git 远端 clone 三个仓（真正的空机器）
#   dev/bootstrap-container.sh --engine podman # 指定容器运行时
#   dev/bootstrap-container.sh --dry-run       # 只打印将执行的命令
#
# 每一步都打时间戳、最后给一张表；整条日志落 dev/.bootstrap.log（gitignore）。
# 判据：两步都 exit 0，总耗时 ≤ 30 分钟（Q1-B1）。
#
# 为什么两个步骤放进同一个容器：构建出来的是容器里的 `/workspace`，换一次 `run`
# 就没了；`--clone` 模式下源码本来就在容器里，必须一条命令做完。
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
log="$eikonal/dev/.bootstrap.log"
image="eikonal-bootstrap"
engine=""
mode=mount
dry_run=0

while [ $# -gt 0 ]; do
    case "$1" in
        --clone) mode=clone ;;
        --engine)
            [ $# -ge 2 ] || { echo "--engine 需要一个名字" >&2; exit 2; }
            engine="$2"; shift ;;
        --dry-run) dry_run=1 ;;
        -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
    shift
done

if [ -z "$engine" ]; then
    if command -v docker >/dev/null 2>&1; then
        engine=docker
    elif command -v podman >/dev/null 2>&1; then
        engine=podman
    else
        echo "=== 没有容器运行时（docker/podman 都不在 PATH 里）===" >&2
        echo "    这台机器上无法实测；容器脚本本身仍可 review。" >&2
        exit 2
    fi
fi

# 容器里跑的那一段：带计时，最后打表。
read -r -d '' inner <<'INNER'
set -uo pipefail
start=$(date +%s)
step_start=$start
names=()
seconds=()
say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }
stamp() {
    now=$(date +%s)
    names+=("$1")
    seconds+=("$((now - step_start))")
    step_start=$now
}

say "=== 1/2 构建（EIKONAL_RUN=0 ./run.sh）==="
( cd /workspace/eikonal && EIKONAL_RUN=0 ./run.sh ) || { echo "=== 构建失败 ==="; exit 1; }
stamp "构建"

say "=== 2/2 离屏冒烟（两条审计）==="
( cd /workspace/eikonal && SDL_VIDEODRIVER=offscreen \
    ./dev/check-all.sh --only 'caret-repaint,main-surface' ) \
    || { echo "=== 离屏冒烟失败 ==="; exit 1; }
stamp "离屏冒烟"

total=$(( $(date +%s) - start ))
say ""
say "=== 冷启动耗时 ==="
printf '| 步骤 | 秒 |\n| --- | --- |\n'
for index in "${!names[@]}"; do
    printf '| %s | %s |\n' "${names[$index]}" "${seconds[$index]}"
done
printf '| **合计** | **%s** |\n' "$total"
if [ "$total" -le 1800 ]; then
    say "=== BOOTSTRAP-OK（${total}s ≤ 1800s）==="
    exit 0
fi
say "=== BOOTSTRAP-SLOW（${total}s > 1800s）==="
exit 1
INNER

build_cmd=("$engine" build -f "$eikonal/dev/Containerfile" -t "$image" "$eikonal")

if [ "$mode" = clone ]; then
    # 远端地址取本机 checkout 的 origin：clone 出来的和本机是同一份代码。
    envs=()
    for repo in eikonal eikonal.clim eikonal.harness; do
        remote=$(git -C "$workspace/$repo" remote get-url origin 2>/dev/null) \
            || { echo "=== $repo 没有 origin，--clone 用不了；去掉 --clone 用挂载 ==="; exit 1; }
        envs+=(-e "REMOTE_$repo=$remote")
    done
    clone_cmd="set -e
mkdir -p /workspace
for repo in eikonal eikonal.clim eikonal.harness; do
  url_var=REMOTE_\$repo
  git clone \"\${!url_var}\" /workspace/\$repo
done"
    run_cmd=("$engine" run --rm --network host
             -v "${SSH_AUTH_SOCK:-/dev/null}:/ssh-agent" -e SSH_AUTH_SOCK=/ssh-agent
             "${envs[@]}" "$image" bash -lc "$clone_cmd
$inner")
else
    run_cmd=("$engine" run --rm -v "$workspace:/workspace" "$image" bash -lc "$inner")
fi

if [ "$dry_run" = 1 ]; then
    printf 'build: %s\n' "${build_cmd[*]}"
    printf 'run:   %s\n' "${run_cmd[*]}"
    exit 0
fi

{
    printf '%s === bootstrap start %s engine=%s mode=%s ===\n' \
        "$(date '+%H:%M:%S')" "$(date '+%Y-%m-%d %H:%M:%S')" "$engine" "$mode"
    "${build_cmd[@]}" || { echo "=== build 失败 ==="; exit 1; }
    "${run_cmd[@]}"
    status=$?
    printf '%s === bootstrap end status=%s ===\n' "$(date '+%H:%M:%S')" "$status"
    exit "$status"
} 2>&1 | tee -a "$log"
