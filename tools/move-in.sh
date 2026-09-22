#!/bin/sh
# 把各项目搬进 eikonal/，并清掉子仓库的 .git。
#
# 用户要求「合并成一个 eikonal 仓库、不另存备份」——历史已经先用
# tools/import-history.sh 抓进本仓库的 import/<名字> 标签里了 ✓，所以这里
# 可以安全地删掉子仓库的 .git。
#
# 明确不动：svg/、dsh/（别的项目）、lem/（另一个编辑器）、
#           _dsh-fasl/、_second-climacs-fasl/、system-index.txt（缓存与索引）。
#
# 用法： sh eikonal/tools/move-in.sh        （在 local-projects/ 下执行）
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
EIKONAL="$ROOT/eikonal"

if [ -e "$EIKONAL/Code" ]; then
    echo "eikonal/Code 已存在——看起来已经搬过了，停止（避免重复移动）。"
    exit 1
fi

# climacs-2 是主体：内容直接铺在 eikonal/ 下（其 .git 不要，历史已在 import/Second-Climacs）。
echo "== 搬主体 Second-Climacs（去掉 .git）"
rm -rf "$ROOT/Second-Climacs/.git"
for entry in "$ROOT"/Second-Climacs/* "$ROOT"/Second-Climacs/.gitattributes \
             "$ROOT"/Second-Climacs/.github "$ROOT"/Second-Climacs/.gitignore; do
    [ -e "$entry" ] || continue
    case "$(basename "$entry")" in
        .git) continue ;;
    esac
    mv "$entry" "$EIKONAL/"
done
rmdir "$ROOT/Second-Climacs" 2>/dev/null || true

# 其余项目：各自一个 eikonal.<名字>/ 目录。
echo "== 搬辅助项目"
for pair in \
    "McCLIM:eikonal.mcclim" \
    "esclados:eikonal.esclados" \
    "cluffer:eikonal.cluffer" \
    "cluffer-emacs-compatibility:eikonal.cluffer-emacs-compatibility" \
    "concrete-syntax-tree:eikonal.concrete-syntax-tree" \
    "eclector:eikonal.eclector" \
    "incrementalist:eikonal.incrementalist" \
    "spell:eikonal.spell" \
    "stealth-mixin:eikonal.stealth-mixin" \
    "text.editing:eikonal.text.editing" \
    "trucler:eikonal.trucler" \
    "typesetting:eikonal.typesetting" \
    "utilities.print-items:eikonal.utilities.print-items" \
    "utilities.print-tree:eikonal.utilities.print-tree" \
    "bitfield-20211230-git:eikonal.bitfield" \
    "clouseau-stub:eikonal.clouseau-stub"
do
    src=${pair%%:*}; dst=${pair##*:}
    [ -d "$ROOT/$src" ] || { echo "  跳过 $src（不存在）"; continue; }
    rm -rf "$ROOT/$src/.git"
    mv "$ROOT/$src" "$EIKONAL/$dst"
    echo "  $src → eikonal/$dst"
done

# cl-sdl2 不在工作区，它在 Quicklisp 的 dist 里（没有 .git），复制进来。
echo "== 复制 cl-sdl2"
SDL2_SRC=/home/crf/.quicklisp/dists/quicklisp/software/cl-sdl2-20231021-git
if [ -d "$SDL2_SRC" ]; then
    cp -a "$SDL2_SRC" "$EIKONAL/eikonal.sdl2"
    echo "  $SDL2_SRC → eikonal/eikonal.sdl2"
else
    echo "  找不到 $SDL2_SRC"
fi

# bitfield 原来在 local-projects 下是个指到 bitfield-20211230-git/code/.. 的符号链接，
# 搬完目标就没了 ✗ —— 重建一个指向新位置的（ASDF 靠它把系统当成一个项目看待）。
if [ -L "$ROOT/bitfield" ]; then
    rm -f "$ROOT/bitfield"
fi
if [ -d "$EIKONAL/eikonal.bitfield/code" ]; then
    ln -s "eikonal/eikonal.bitfield/code/.." "$ROOT/bitfield"
    echo "  重建符号链接 bitfield → eikonal/eikonal.bitfield/code/.."
fi

echo
echo "== 结果"
ls -A "$EIKONAL" | head -30
echo "..."
echo "eikonal 下 .asd 共 $(find "$EIKONAL" -name '*.asd' | wc -l) 个"
