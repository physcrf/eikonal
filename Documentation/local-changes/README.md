# local-changes — 三个仓库本地改动的快照

生成时间：2026-09-20。这些 diff 已经在各仓库本地提交（**没有 push**）。

| 仓库 | 改动基线 | 已提交为 | patch |
|---|---|---|---|
| Second-Climacs | `6cf7c3d` | `cf29b91` GUI/输入/渲染修复<br>`141b326` 核心与语言扩展解耦 | `second-climacs.patch` |
| McCLIM | `9448ae2` | `94f1cd1` 删除自带的 Climacs 应用<br>`38a4d2b` SDL2 后端输入/渲染修复 | `mcclim.patch` |
| esclados | `61e2698` | `d944e88` 适配 SDL2 输入层 + minibuffer 高度 | `esclados.patch` |

patch 是从「改动基线」出发的 `git diff`，所以它既等于提交前的工作区内容，
也可以在别的干净 checkout 上 `git apply` 复现这组改动。

## 怎么用

```sh
# 看某个仓库当前相对 HEAD 的改动（工作区根 = /home/crf/.quicklisp/local-projects）
git -C /home/crf/.quicklisp/local-projects/McCLIM status --short
git -C /home/crf/.quicklisp/local-projects/McCLIM log --oneline -3

# 在干净 checkout 上复现（以 McCLIM 为例）
git -C <clean-mcclim> apply /path/to/mcclim.patch

# 重新生成快照
git -C <repo> diff <基线> > <repo>.patch
```

## 注意

- 快照只包含**已跟踪文件**的改动。Second-Climacs 里新增的文件——`run.sh`、
  `run.lisp`、`second-climacs-extensions.asd`、`Documentation/local-progress.md`、
  本目录——是后面的那个提交（见 `git log -1`），不在 patch 里；它们的完整内容
  就在仓库中。
- 各仓库改动的**理由**（每个文件为什么改）记在 `../local-progress.md` 的 §3，
  这里只放 diff 本身，避免两处重复维护。
- 三个仓库都只做了本地提交，远端没有任何变化。
