# ST1 — 交互启动速度

> 状态：**completed**；2026-11-13 建立，同日复测并收口。
> 建立时的问题：`./run.sh` 默认源码启动 **1m34.7s**；`--core` **2.8s**，带默认 9 包 13.5s。
> 2026-11-13 warm 复测：源码 **7.5s**、`--core` **3.5s**、单独 bootstrap **2.3s**——
> 1m34 是 pull 后首次编译的**冷缓存**数字，不是 warm 常态（见 §1、§8）。
> 结论：warm 已满足 ≤15s；**不启用默认自动 core**；`--core` 改为「预检 + 过期/损坏回退源码」。
> 上位：[GS1](2026-11-GS1-gate-speed.md)（门禁/审计速度）、[RP1](2026-11-RP1-repl-image.md)（core）、
> [LM1](2026-11-LM1-lisp-mode.md)（宿主 Lisp 模式）。
> 相关：[run.sh](../../run.sh)、[run.lisp](../../run.lisp)、
> [dev/make-core.lisp](../../dev/make-core.lisp)、[dev/bootstrap.lisp](../../dev/bootstrap.lisp)、
> [dev/startup-matrix.sh](../../dev/startup-matrix.sh)。

## 0. 一句话

让**交互启动**在 warm 下 ≤15 秒，同时保证源码改动后不会静默加载旧 image；
测试/门禁仍走源码路径。

## 1. 实测（2026-11-13，warm；`dev/startup-matrix.sh`）

| 启动方式 | cold（pull 后首次） | warm |
| :--- | :--- | :--- |
| `EIKONAL_RUN=0 ./run.sh`（无包，chat0） | 约 1m30（重新编译失效 fasl） | **4.2s** |
| `EIKONAL_RUN=0 ./run.sh`（默认 9 包 + chat） | **1m34.7s**（建立时首次） | **7.5s** |
| `... --core`（无包，chat0） | — | **0.28s** |
| `... --core`（默认 9 包 + chat） | — | **3.5s** |
| 单独 `dev/bootstrap.lisp` | — | **2.3s** |

`EIKONAL_RUN=0` 不含 frame（真开窗约 +1s）；core 行含 run.sh 的 0.2s 预检。
冷数字是「所有 fasl 失效」的一次性编译成本，core 也要先编译才能 dump，因此 core
并不能消除冷启动——它优化的是 warm。

## 2. 原因

- 冷启动的 1m30 主要是 **ASDF 编译**（pull 后源码大面积失效），不是 workspace 扫描：
  扫描完的 warm bootstrap 只要 **2.3s**。
- `--core` 跳过编译与扫描，剩下 core 恢复（约 0.2s）+ 包加载（约 1.5s）+ chat 后端（约 1.7s）。
- `.sbclrc` 与 bootstrap 曾经各加载一次 Quicklisp；2026-11-13 起 `run.sh` 传 `--no-userinit`，
  bootstrap 先加载 Quicklisp 再读任何 UIOP 形式，日志不再有重复 setup。
- `--core` + 开窗曾经必崩：`eikonal.sdl2::*user-event-id*` 是 `cffi:foreign-alloc` 的
  `SDL_atomic_t`，foreign heap 不随 core dump，恢复后 `SDL_AtomicAdd` 写悬垂指针
  （`SB-SYS:MEMORY-FAULT-ERROR`）。已在 `eikonal.clim` 用 SBCL `*init-hooks*` 重建，见 §8。

## 3. 目标与非目标

**目标：**

- 交互 `./run.sh` warm 启动 **≤15s**（含默认 9 包）；
- core 过期时**不能静默使用**：自动回退源码或提示重建；
- `EIKONAL_RUN=0`、门禁、审计仍默认源码，行为不变；
- 失败可解释：core 缺失/过期/损坏有明确提示。

**非目标：**

- 不把 core 当默认测试路径；
- 不改 editor 行为；
- 不做后台常驻进程/远程服务；
- 不为了启动速度跳过包/聊天后端。

## 4. 工作流

> 2026-11-13 完成情况：A/C/E 完成；B 收窄为 `--core` 预检（不做默认自动 core）；
> D 不做（warm 包加载约 1.5s）。见 §8。

### ST1-A — 启动矩阵

- 分别测：无包/默认包、chat on/off、source/core、warm/cold；
- 拆出 `.sbclrc` 双重加载、bootstrap 扫描、package 加载、frame 初始化各段；
- 记录 `EIKONAL_QUICKLISP_HOME` 是否影响启动。

出口：一张启动耗时表，确定 15s 的可行路径。

### ST1-B — 交互自动 core

- 只对 `EIKONAL_RUN=1` 启用自动 core；
- 判断新鲜度：
  - 优先用 `image-status` 的 source hash；
  - 退化方案：core mtime 与 `code/**/*.lisp`、`*.asd`、`run.lisp` 比较；
- 提供 `--source` / `EIKONAL_CORE=0` 强制源码；
- stale 时**回退源码**，不自动重建（重建 1m30，不能藏在启动里）；
- 失败（core 损坏）回退源码并打印一行原因。

出口：`./run.sh` warm 到 15s 内；stale 测试能强制源码；`EIKONAL_RUN=0` 不受影响。

### ST1-C — Quicklisp 双重加载

- `.sbclrc` 与 bootstrap 都加载 setup，产生 redefinition warnings；
- 试 `--no-userinit` + bootstrap 自己 `require :asdf`；
- 关键顺序：先设 checkout/fasl/output translations，再加载 Quicklisp；
- 若启用 `EIKONAL_QUICKLISP_HOME`，要确保 `*quicklisp-home*` 不被 `.sbclrc` 的
  `defvar` 固定住。

出口：启动日志无重复 setup 警告；可选用 workspace 内可写 Quicklisp。

### ST1-D — 包加载

- 9 个默认包约 10s；看是否可并行/预编译/延迟到首次使用；
- 不在启动阶段加载未打开文档需要的包；
- 包加载失败不能让整个 editor 起不来。

出口：默认包启动 ≤10s；包系统行为有审计覆盖。

### ST1-E — 验收

- 交互 `./run.sh` warm ≤15s；
- `EIKONAL_RUN=0 ./run.sh` 仍走源码并 BUILD-OK；
- stale core 测试：改一个 `.lisp` 后启动必须走源码或提示；
- `check-lisp-mode` / self-hosting / 全量不回归。

## 5. 顺序

1. ST1-A 测矩阵；
2. ST1-C 去双重加载；
3. ST1-B 自动 core + stale；
4. ST1-D 包加载；
5. ST1-E 收口。

## 6. 文件所有权

- `run.sh`、`run.lisp`；
- `dev/make-core.lisp`、`dev/bootstrap.lisp`、`dev/bootstrap-body.lisp`；
- `documentation/archive/2026-11-ST1-startup-fast.md`、`dev/README.md` 的启动段；
- 不改 editor 行为/API。

## 7. 验收结果（2026-11-13）

| 判据 | 结果 |
| :--- | :--- |
| warm 交互启动 **≤15s**（默认包） | **7.5s**（源码，默认 9 包 + chat）；`--core` **3.5s** |
| stale core 不静默使用 | `--core` 预检：core 能恢复 + `image-status` + clim mtime；失败打印 `CORE-STALE: <原因>` 并回退源码 |
| `EIKONAL_RUN=0` 源码启动仍 `BUILD-OK` | 是（默认 / `--source` / `EIKONAL_CORE=0` 都验过） |
| 无新增 redefinition warnings | 是（`--no-userinit` + `:quicklisp` feature guard） |
| 全量门禁不回归 | `--full --grouped --jobs 8`：当时 136 项，**223–229s**，0 失败 0 重跑 |
| core + 开窗 | 从 core 跑 `check-document-window` 36/36；offscreen 窗口 30s 不崩（真实 X11 待人确认） |

## 8. 结果（滚动）

### 2026-11-13 — 复测与收口

- `dev/startup-matrix.sh` 落地：warm 源码 4.2 / 7.5s、core 0.28 / 3.5s；单独 bootstrap 2.3s。
- 纠正口径：1m34 / 1m18 是 pull 后冷编译，不是 warm；workspace 扫描不是主因。
- `run.sh`：`--core` 先做 0.2s 预检（core 能恢复 + `image-status` 不 stale + clim mtime）；
  失败回退源码并打印原因。新增 `--source`；`EIKONAL_CORE=0` 关 core；`EIKONAL_CORE=/path`
  覆盖路径。不再 export `EIKONAL_CORE`（子进程自己判新鲜），改用 `EIKONAL_LAUNCH_CORE=1/0`
  告诉 run.lisp / bootstrap 本进程是否来自 core。
- `run.lisp`：core 分支按 `EIKONAL_LAUNCH_CORE` 判断；保留老 `EIKONAL_CORE` 手工探针用法。
- `dev/bootstrap-body.lisp` / `dev/child-bootstrap.lisp`：先用纯 CL + `SB-EXT` 加载
  Quicklisp，再读 UIOP 形式（`--no-userinit` 下 UIOP 还不存在）；支持 `EIKONAL_QUICKLISP_HOME`。
- **不做默认自动 core**：warm 源码已 7.5s；自动 core 只省约 3.9s，而 hash 含 HEAD，
  每次 commit 都会过期；`image-status` 只覆盖 eikonal，clim 还得靠 mtime。等启动真的
  回退时再另立。
- eikonal.clim：`sdl2/src/events.lisp` 用 `sb-ext:*init-hooks*` 重建 `*user-event-id*`，
  修掉 core + 开窗的 `MEMORY-FAULT`（commit 记在 `COMPATIBILITY.md`）。
- 验收：当时全量门禁 136/136、223–229s；`check-eval-protocol` 24/24 连跑 3 次；
  `check-init-file` 11/11；`check-document-window` 源码 36/36、core 36/36。

### 2026-11-13 — 诊断（建立时）

- 默认源码 1m34.7s；`--core` 2.8s；core + 包 13.5s；
- 当时判断主因是 bootstrap workspace 扫描（warm 复测后修正为冷编译）；
- 已确认 `.sbclrc` 会预加载 Quicklisp，影响 `EIKONAL_QUICKLISP_HOME`；
- 未改默认启动行为。

## 9. 阻塞（已清）

- core 过期判断：`image-status`（eikonal 内容）+ clim mtime + core 恢复探测；覆盖 meta
  缺失、core 损坏、HEAD/source hash 变化。
- Quicklisp home：`--no-userinit` + bootstrap 自加载后 `EIKONAL_QUICKLISP_HOME` 生效；
  审计/门禁仍由 `.sbclrc` 先加载默认 home（文档已写明）。
- 包加载：warm 默认包约 1.5s、chat 约 1.7s，收益小于「不跳过包/后端」的约束，不做。
