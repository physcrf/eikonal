# PK1 · 打包与发布演练：让 1.0.0 真的能装（design）

> 状态：**completed**（2026-12-08：PK1.0 归档脚本、PK1.1 发布演练、PK1.2
> tag 与 pin 全部完成）。来源：日终评审——1.0.0 已发布，
> 但按文档跑 `make archive` 会在第一个包就失败；六个包没有 `v1.0.0` tag。
> 相关：[../releases/1.0.0.md](../releases/1.0.0.md)、[../../dev/build-package-archive.sh](../../dev/build-package-archive.sh)、
> [../../COMPATIBILITY.md](../../COMPATIBILITY.md)、[RF1-regression-fixes.md](RF1-regression-fixes.md)。

**一句话**：发布说明引用的自查（`release-check`）已随检查器删除；本线把“能装”
重新变成一条**可执行**的手工清单，而不是文档里的命令。

## 0. 现状（2026-12-07 静态核对）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 归档脚本期待 `dist/<name>-0.1.0`，六个包 `VERSION := 1.0.0`，`make dist` 产出 `<name>-1.0.0` | `dev/build-package-archive.sh:22-28`、`eikonal.markdown/Makefile:6,15-19` | `make archive` 第一个包 `exit 1` |
| 脚本 `--load "$here/check-package-archive.lisp"`，该文件在 `dev/probes/` | `dev/build-package-archive.sh:37-38` | 即使版本对上，最后一步也找不到文件 |
| pdf / latex / ebib 的 Makefile 没有 `dist` 目标 | `eikonal.pdf/Makefile`、`eikonal.latex/Makefile`、`eikonal.ebib/Makefile` | 归档脚本对三个包必然失败 |
| 六个包清单 `:version "1.0.0"`，最新 tag 仍是 `v0.8.0` | 各仓 `git tag` | “核心与六包统一 1.0.0”只在清单字段，不在历史里 |
| `release-check` 已删（2026-12-07），发布步骤只在 release note 里 | `Makefile`、`documentation/releases/1.0.0.md` | 没有可执行的发布清单 |

## 1. 工作项

### PK1.0 修归档脚本（0.5 窗）

- `build-package-archive.sh` 从每个包清单/`Makefile` 读版本，不写死 `0.1.0`；
  找不到版本就报错退出，不猜。
- 补 pdf / latex / ebib 的 `dist` 目标（照 markdown 的模板，产物目录
  `dist/<name>-<version>/`）。
- 归档后的校验脚本路径改成 `dev/probes/check-package-archive.lisp`，并让它能
  单独 `sbcl --load` 跑；`archive-contents.sexp` 的版本与目录名一致。
- 验收：`make archive` 退出 0；产物目录里有六个包与一份 `archive-contents.sexp`；
  重复跑两次结果一致（幂等）。

### PK1.1 发布演练（1 窗）

- 在干净 checkout（`dev/fresh-checkout.sh --pin`，RF1.4）上按
  `documentation/runbook.md` 走一遍：构建 → `make test` → `make smoke` →
  `make archive` → 用产物装进一个临时 Quicklisp 前缀并加载一个包。
- 把命令、结果、耗时写进 `documentation/releases/1.0.0-rehearsal.md`（或下一次
  发布说明的“验证”节）；失败就修脚本，不改记录。
- 验收：一台干净机器按文档一条条复制能走完；任何一步失败都有明确的失败信息。

### PK1.2 tag 与 pin（0.5 窗）

- 验证通过后给六个包打 `v1.0.0`（与核心同版）；`dev/deps.sexp` 记“本次发布
  组合”的实际 commit，`COMPATIBILITY.md` 同一份表。
- 验收：`git tag -l v1.0.0` 在七个仓都存在；`deps.sexp` 的 commit 都能
  `git cat-file -e` 找到；release note 引用的 pin 与 `deps.sexp` 一致。

## 2. 不做

- 不恢复 `make release-check`、不新增发布门禁；发布仍是作者显式决定。
- 不为归档脚本做通用包管理器；只覆盖当前六个包。
- 不移动包仓历史；tag 打在当前 HEAD 上，说明发布组合即可。

## 3. 依赖

PK1.0 独立；PK1.1 依赖 RF1.4 的 `fresh-checkout --pin`；PK1.2 在 PK1.1 之后。

## 4. 实施记录（2026-12-08）

### PK1.0 归档脚本（完成）

- `dev/build-package-archive.sh` 从每个包的 `Makefile` 读 `VERSION`（写死
  `0.1.0` 会让第一个包就失败），读不到就报错；产物目录用真实版本
  `dist/<name>-<version>/`；校验脚本路径改为
  `dev/probes/check-package-archive.lisp`（原先少了 `probes/`）。
- `check-package-archive.lisp` 的 bootstrap 载入路径修正（它在
  `dev/probes/`，bootstrap 在 `dev/`）。
- `eikonal.latex` / `eikonal.ebib` / `eikonal.pdf` 补 `dist` 目标（照
  markdown/math/eikon 的模板；ebib 额外带 `page`、`ui`）。
- 验收：`make archive` **退出 0**，`archive-contents.sexp` 六个包版本都是
  `1.0.0`；`check-package-archive.lisp` 六包全部安装成功
  （`PACKAGE-ARCHIVE-OK`）；连续跑两次 `dist/archive` 文件清单与 sha256 完全
  相同（幂等）。

### PK1.1 发布演练（完成，2026-12-08）

记录在 [documentation/releases/1.0.0-rehearsal.md](../releases/1.0.0-rehearsal.md)：

| 步骤 | 结果 | 耗时 |
| :--- | :--- | ---: |
| `dev/fresh-checkout.sh --head` | BUILD-OK（从零 34s） | 37s |
| `EIKONAL_RUN=0 ./run.sh` | BUILD-OK（缓存，0 own warnings） | 7s |
| `make test` | TEST-OK（document/typesetting/chat + 4 检查） | 6s |
| `make smoke` | 22/0，SMOKE-OK | 14s |
| `make archive` | PACKAGE-ARCHIVE-OK（六包可装） | 3s |
| 临时前缀装 `markdown` | `INSTALLED=T`、`LOADED=T` | ~2s |

偏差：演练时 `deps.sexp` 还 pin 在旧组合，所以干净构建用了 `--head`；
PK1.2 之后 pin 已更新成演练组合。

### PK1.2 tag 与 pin（完成，2026-12-08）

- 六个包仓（markdown/math/eikon/latex/ebib/pdf）打 **`v1.0.0`**（annotated）；
- `dev/deps.sexp`：`eikonal 1a3a01bc` / `eikonal.clim 7ba3cac` /
  `eikonal.harness bdf609a`；`COMPATIBILITY.md` 三仓表同步；
- `check-compatibility.py`：clim/harness PIN-OK；eikonal `PIN-AHEAD +1` 仅因
  记录提交在 pin 之后（探针只报告）；
- 每个 pin 在各自仓 `git cat-file -e` 可解析；七个仓 `git tag -l v1.0.0` 都有。
