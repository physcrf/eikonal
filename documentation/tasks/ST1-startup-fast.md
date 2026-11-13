# ST1 — 交互启动速度

> 状态：**design**；2026-11-13 建立。
> 问题：`./run.sh` 默认源码启动实测 **1m34.7s**（无包）；`--core` **2.8s**，
> 带默认 9 个包 **13.5s**。启动慢的主因是每次 `dev/bootstrap.lisp` 扫描 workspace。
> 上位：[GS1](GS1-gate-speed.md)（门禁/审计速度）、[RP1](RP1-repl-image.md)（core）、
> [LM1](LM1-lisp-mode.md)（宿主 Lisp 模式）。
> 相关：[run.sh](../../run.sh)、[run.lisp](../../run.lisp)、
> [dev/make-core.lisp](../../dev/make-core.lisp)、[dev/bootstrap.lisp](../../dev/bootstrap.lisp)。

## 0. 一句话

让**交互启动**默认接近 `--core` 的 3–15 秒，同时保证源码改动后不会静默加载旧 image；
测试/门禁仍走源码路径。

## 1. 实测（2026-11-13）

| 启动方式 | 时间 |
| --- | --- |
| `EIKONAL_RUN=0 EIKONAL_CHAT=0 EIKONAL_PACKAGES=0 ./run.sh` | **1m34.7s** |
| 同上 + `--core` | **2.8s** |
| `EIKONAL_RUN=0 EIKONAL_CHAT=0 ./run.sh --core`（默认 9 包） | **13.5s** |
| 单独 `dev/bootstrap.lisp`（warm） | **1m18s** |

冷启动首次可能更久（实测一次 4 分钟，文件系统缓存冷）；warm 约 1m20。

## 2. 原因

默认 `run.sh`：

1. `.sbclrc` 先加载 `~/.quicklisp/setup.lisp`；
2. `dev/bootstrap.lisp` 再加载一次 setup；
3. 扫描 workspace，注册所有 `.asd` 目录；
4. 设置 fasl 重定向；
5. `quickload eikonal.editor`；
6. 再按需加载包。

第 3 步约 80s，是主要成本。`--core` 直接 `sbcl --core`，bootstrap 走 core 分支跳过扫描，
所以无包 2.8s；包加载再加约 10s。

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
- `documentation/tasks/ST1-startup-fast.md`、`dev/README.md` 的启动段；
- 不改 editor 行为/API。

## 7. 验收判据

- warm 交互启动 **≤15s**（默认包）；
- stale core 不静默使用；
- `EIKONAL_RUN=0` 源码启动仍 `BUILD-OK`；
- 无新增 redefinition warnings；
- 全量门禁不回归。

## 8. 结果（滚动）

### 2026-11-13 — 诊断

- 默认源码 1m34.7s；`--core` 2.8s；core + 包 13.5s；
- 主因 bootstrap workspace 扫描约 1m18；
- 已确认 `.sbclrc` 会预加载 Quicklisp，影响 `EIKONAL_QUICKLISP_HOME`；
- 未改默认启动行为。

## 9. 阻塞

- core 过期判断需要 source hash 或 mtime 策略；不能只靠“文件存在”。
- `.sbclrc` 的 Quicklisp 预加载使自定义 Quicklisp home 需要额外处理。
- 包加载 10s 是否可压，需要逐包测。
