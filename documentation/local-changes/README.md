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
# 在干净 checkout 上复现（以 McCLIM 为例）
git -C <clean-mcclim> apply /path/to/mcclim.patch

# 重新生成快照（需要那个 checkout 与它的基线提交）
git -C <repo> diff <基线> > <repo>.patch
```

注意：这里的 patch 打的是**精简前**的布局（`Code/GUI/...`、`second-climacs-*`）。
三个子项目现在是本仓库下的 `mcclim/`、`esclados/` 等目录，各自的 `.git` 已删除
（历史用 `tools/import-history.sh` 抓成 `import/<名字>` 标签），所以本仓库里
**不能再** `git -C mcclim ...`；这些 patch 只对仓库外的干净 checkout 有意义。

## 注意

- 快照只包含**已跟踪文件**的改动。主体里新增的文件——`run.sh`、`run.lisp`、
  `eikonal.extensions.asd`、`documentation/local-progress.md`、本目录——不在 patch 里；
  它们的完整内容就在仓库中。
- 各仓库改动的**理由**（每个文件为什么改）记在 `../local-progress.md` 的 §3，
  这里只放 diff 本身，避免两处重复维护。
- 三个仓库当时都只做了本地提交，远端没有任何变化。
