# eikonal.clim：CLIM fork 的锁点与本地改动（F5）

> 状态：current；最后核对：2026-12-11（CG4.0/CG4.6 收口）。`eikonal.clim` 是编辑器依赖的 CLIM fork；本文记录
> **锁在哪个 commit、本地改了什么、最小冒烟怎么跑、跟不跟上游**。基线事实以
> `COMPATIBILITY.md` 的「三份 checkout」表为准，本文不复制 commit 号以外的数字。

## 0. 一句话

`eikonal.clim` 是 **McCLIM 的单后端裁剪 fork**，改名/精简后**不打算合回上游**；
上游变更只在「明确收益 + 冒烟通过」时手动 cherry-pick，不跟分支。

## 1. 锁点

- 人工核对基线：`93766bc`（2026-12-03；`COMPATIBILITY.md` 同一行）。
- 当前开发树 HEAD 以 `git -C ../eikonal.clim rev-parse --short HEAD` 为准（2026-12-11 时
  `23ad686`；2026-12-10 的能力矩阵/测试计数提交 `f6a578d` 之下含
  `ab01c6b` 的 CG2.1 accept/focus 与 pointer dispatch 修复、`cd05178`、CG1.6
  manual rack、CG1.5 event queue/pointer context）。
  `dev/deps.sexp` 的 pin 在 CG4.0/CG4.6 已从 `7ba3cac` 前进到 `f6a578d`，2026-12-11
  又随 `make pin` 前进；HEAD 与 pin 是否相等读 `check-compatibility.py`，本文不再抄。
- 核对方式（只报告，不判定）：

  ```sh
  python3 dev/probes/check-compatibility.py
  # eikonal.clim 行会显示 baseline 与 HEAD 的差；不相等是信息，先决定是否重跑探针
  ```

- 换锁点（cherry-pick、手动修、重新裁剪）之后必须：更新
  `COMPATIBILITY.md` 的 `eikonal.clim` 行 → 跑上面的探针确认 `same` → 跑
  §3 的最小冒烟 → 在本文 §2 记一行改了什么。

## 2. 本地改了什么（按类分组）

从 fork 快照（`7ee8af1 Standalone McCLIM fork`）以来的提交数与内容用
`git -C ../eikonal.clim rev-list --count 7ee8af1..HEAD` / `git log` 读（2026-12-11
时为 121 个），主要五类：

| 类别 | 代表提交 | 内容 |
| --- | --- | --- |
| 改名 / 裁剪 | `de678a2`、`7905ad5`、`3e95bca` | 系统/包统一 `eikonal.clim*`；删无消费者的后端与兼容 alias |
| 收编 cl-sdl2 | `7c94e48` | SDL2 绑定并入 `sdl2/`（系统 `eikonal.sdl2`），不再有独立 checkout |
| SDL2 后端 / 事件 / graft | `320c25f`、`049e365`、`56a2de1`、`59303d9` | teardown 竞态、事件循环、修饰键逻辑字符、ungraft 后重画放弃 |
| 字体 | `76124b2`、`d60261d`、`e2632fb`、`b1b99a1` | FreeType（CFF/OpenType CJK）与 zpb-ttf 兜底、`:bold-italic` 别名、位图通道归一化 |
| 输入法 / 文档 | `72d4c0b`、`b4d41af`、`8da783a` 等 | 把 caret 位置交给输入法、应用自绘 composition；上游文档打包进 archive |
| accept / 输入编辑 | 2026-12-08 CG1.0 | 迷你缓冲的自研副本曾调用已不存在的 `CLIMI::HANDLE-EMPTY-INPUT`（被误诊成“CLIM accept 不可用”）；改用同文件里的本地宏，并用 16 项探针验证 `accept 'integer` 在扩展输入流上可用、公共封装已导出。见 [clim-foundation.md](clim-foundation.md)。 |
| 帧几何（2026-12-11） | 2026-12-11 工作树 | `LAYOUT-FRAME` 不给尺寸时，对已 graft 的 frame 按窗口现有尺寸排，不再把顶层 sheet resize 成 `compose-space` 的首选尺寸（旧行为让 sheet 比窗口高，SDL2 后端整帧缩到窗口，1px 弧/光标被重采样吃掉）；`COPY-TEXTURE-TO-OUTPUT` 检测到 texture > window 时 warn 一次，不静默吞掉。见 bug ledger `documentation/archive/2026-12-archive-batch16.tar.gz` 包内 `2026-12-11-gui-frame-geometry.md`。 |
| accept / 焦点 / 布局 | `90f79b1`、`cd05178`、`44a064f`、`a576a20` | CG2.1：`stream-input-wait` 把 pointer press 先交给 input context、`stream-read-char` 不再丢 pointer handler；`with-input-focus` 在 input context 活动时锁键盘焦点。`44a064f` 收尾 accept/focus 与 pointer 分派；`ab01c6b` 只更新 README 测试计数，`f6a578d` 更新能力矩阵与计数。CG1.6：`manual-hrack/vrack-pane` 作为 split 的 placement adapter。 |

更细的逐条提交用 `git -C ../eikonal.clim log --oneline` 读，不在这里复制。

## 2.1 ESA 收编（CG1.7）

原 `eikonal/esclados/` 的 12 个模块（utilities、info-pane、pane、buffer、
command-table-manipulation、minibuffer、command-parser、command-processing、
keyboard-macros、frame、standard-key-bindings、top-level）已搬到本仓的
`esa/`，包名统一为 `eikonal.clim.esa.*`；`eikonal` 仓不再有 `esclados/`。
`esa/eikonal.clim.esa.asd` 是**一个**系统，按原顺序装入 12 个模块的 30 个文件
（不再有模块级 `.asd`），并带 `eikonal.clim.esa/tests`；ESA 只依赖
`eikonal.clim`，eikonal 侧只依赖 `eikonal.clim.esa`。

## 3. 最小冒烟

**窗口栈冒烟（离屏，5 项）**：

```sh
make smoke     # SDL_VIDEODRIVER=offscreen；frame 起、开/插入/撤销/存回盘上
# @@@ SMOKE-OK，5 项 0 失败
```

2026-12-03 实测：`SMOKE-OK`（5/5）。这是唯一需要窗口栈的检查，不进 `make test`。

**纯加载冒烟**（没有 SDL 的机器）：

```sh
sbcl --non-interactive --load dev/bootstrap.lisp \
  --eval '(ql:quickload "eikonal.clim" :silent t)'
```

## 4. 决定：冻结，不跟上游

- 树已改名/裁剪，与上游 McCLIM 的分支差异是**结构性的**，合并回上游或定期 rebase
  都会把改名/删模块重新翻出来；收益是零（没有第二个消费者）。
- 上游修 bug 时按「明确收益 + §3 冒烟」手动 cherry-pick；cherry-pick 的提交在 §2
  表里补一行，不引入上游分支。
- `sdl2/` 是 vendored fork，同样不单独立 checkout；换绑定版本等同于换锁点。

## 5. 相关

- 基线表：[../COMPATIBILITY.md](../COMPATIBILITY.md)
- 当前能力矩阵：`../eikonal.clim/documentation/clim-capabilities.md`
- 架构取舍：[architecture.md](architecture.md) §1.4
