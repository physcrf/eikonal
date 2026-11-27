# GS1 — Gate 速度与全量回归

> 状态：**completed**；2026-11-13 建立，同日收口。
> **排序按 AI 收益**：agent 每次改完都要跑门禁；全量从 15 分钟退到 56 分钟，
> 直接抬高每个 edit → test 循环的成本。
> **结论（2026-11-13 warm 复测，当时 136 项；现 140 项）**：`--full --grouped --jobs 8` 136 项、**223–229s**、
> 0 失败 0 重跑——15 分钟目标已满足。文档里的 56m16 / 50m22 是**冷 fasl 缓存**
> （pull 后全部重编译）的数字；warm 下单个 bootstrap 只有 2.3s。唯一真红是
> `run-test` 同秒文件名撞车，已修（见 §7）。
> 上位：[status.md](../status.md)、[2026-11-engineering-roadmap.md](2026-11-engineering-roadmap.md)
> §Q2（验证可信 / 失败可见 / 面积）、[RP1](2026-11-RP1-repl-image.md)（agent 的 eval/test 闭环）、
> [LM1](2026-11-LM1-lisp-mode.md)（宿主 Lisp 模式）。
> 相关：[dev/README.md](../../dev/README.md)「分组审计 / 并行审计」、
> [dev/check-all.sh](../../dev/check-all.sh)、[dev/audits/groups.sexp](../../dev/audits/groups.sexp)、
> [make-core.lisp](../../dev/make-core.lisp)。

## 0. 一句话

先解释并复现「旧 15 分钟 → 当前 56 分钟」的差异，再把全量门禁拉回可接受时间；
**不能靠删审计或放宽断言换速度**。

## 1. 现状（2026-11-13 实测）

### 1.1 全量

- 命令：`./dev/check-all.sh --full --grouped --jobs 8`
- **warm 复测（2026-11-13）**：**223s**（19:44:47→19:48:30）与 **229s**（19:50:46→19:54:35），
  均 136 项、**0 失败 0 重跑**。
- 冷缓存（pull 后首次 / 隔离缓存）：56m16s（131/136）、修复后 50m22s（134/136）。
  差异来自全量重编译，不是审计本身变慢。
- 旧基线（2026-11-10，127 个审计）：8 路 **6m25s**；grouped 串行 **14m53s**。

### 1.2 关键耗时事实

| 事实 | 数字 / 依据 |
| :--- | :--- |
| 单次 `dev/bootstrap.lisp` | warm **2.3s**；冷（fasl 全失效）约 **1m30** |
| 单审计 `check-lisp-mode` | warm 约 **2–5s**（bootstrap 2.3s + 检查）；组内 0.9s |
| 全量中单审计数量 | **86** 个（50 个进组，136 − 50） |
| 分组 `editor-core`（16 个） | warm 源加载约 **30s**；core 手动约 30s |
| 单审计从 core 启动 | **0.28s**（无包；`check-lisp-mode` 47/47） |
| `self-hosting` | warm **27.9s**（冷缓存时才 7m43） |
| `image-animation-*` | 已解包 `salza2` 等依赖，2026-11-13 复跑 7/7、11/11 绿 |

### 1.3 已知不是原因

- lisp-mode 只多 1 个审计；组内 **207ms / 47 checks**，不解释任何分钟级差异。
- 单审计检查和分组检查数字正常；冷缓存的成本是进程启动 + **重编译**，不是断言。

### 1.4 已知硬限制（2026-11-13 修订）

- core + frame 曾必崩：`eikonal.sdl2::*user-event-id*` 的 foreign 指针不随 core dump；
  已在 eikonal.clim 用 `sb-ext:*init-hooks*` 重建，`check-document-window` 从 core 36/36。
- 但 gate **不接 core**：warm 全量约 230s，远低于 15m，不承担审计分类风险。
- core 失败回退源加载会重新付 2.3s（warm），可接受；冷缓存下不划算。

## 2. 目标与非目标

**目标：**

- 复现旧 15 分钟基线的条件，或给出当前树的真实新基线；
- 全量 **全绿**，`CHECK-ALL-OK`，无失败重跑；
- warm cache、`--jobs 8` 下全量 **≤15 分钟**；若不可达，给出每一段的账和明确取舍；
- 保留 136 个审计的覆盖，不删审计、不放宽断言换速度。

**非目标：**

- 不做全量 core（SDL 审计不安全）；
- 不改 document/事务/绘制路径；
- 不把门禁拆成“只跑子集”当全量；
- 不为了 15 分钟把串行审计移出名单而不验证。

## 3. 工作流

### GS1-B — 基线复现（先做）

目的：确认 15 分钟是**同一棵树、同一 warm cache、同一 8 路**下的真实数字。

- 用旧 commit（session 前，`1ee041e9` 量级）建 worktree；
- 预热 `_eikonal-fasl/user-cache`（旧 gate 的 private-fasl 会 hardlink 它）；
- 跑 `--full --grouped --jobs 8`，记录：
  - 总墙钟；
  - 每个审计 duration；
  - 串行段、组段、prewarm、structure/build；
- 如果旧树也只能 50 分钟，说明 15 分钟来自不同缓存/机器条件，当前目标要重定。

出口：一张 old/current 对照表，写清差异来自哪里。

### GS1-C — core 安全分类

目的：只对 **headless** 审计用 core；SDL/CLIM 继续源加载。

- 以当时 32 个 core 失败项为起点，建立 `core-unsafe` 名单；
- 规则优先静态可判：
  - 创建 frame/port/graft、`SDL_VIDEODRIVER`、`make-editor-frame`、窗口/输入审计 → unsafe；
  - 纯 document/model/API/headless 检查 → safe；
- safe 审计：`sbcl --core ...` + `EIKONAL_CORE`；
- unsafe 审计：源码启动，**不注入 core**；
- core 失败只允许**一次**源回退，回退开销要计入预算；
- core dump 前清 `*EIKONAL-BOOTSTRAP-LOADED*`（已修，`43888e0c`）。

出口：
- `check-lisp-mode` 从 core 跑 47/47、<2s；
- `editor-core` 组从 core 跑 16/16、<1min；
- 全量中 safe 审计无 SDL 崩溃；unsafe 审计全部走源。

### GS1-D — 分组与并行

- 把更多**同基座、headless、不污染全局**的审计编进组；
- 现有组：document-core 14、typesetting 4、chat-model 6、eval-core 10、editor-core 16；
- 新组先按 `groups.sexp` 规则人工策展，逐项与单跑对拍；
- 检查 `--jobs 8` 的实际并行度：串行名单、组进程、private fasl 复制是否把槽占满；
- 目标：单审计进程数下降，组内 bootstrap 只付一次。

出口：groups.sexp 更新；`--full` 的进程数/总 CPU 时间有记录。

### GS1-E — 失败与环境

- `self-hosting`：已修 `editor-window` 签名错误，3/3、7m43s；900s 超时已加；
  - 仍要查 7m43 是否可压（cold build / `make check` 是否重复）；
- `image-animation-render` / `surface`：
  - 当前是 Quicklisp 只读缓存（`salza2-2.1.tgz`）；
  - 方案：workspace 内可写 Quicklisp 缓存，或预装 salza2；
  - 不接受“审计跳过”；
- `platform-query` / `chat-interrupt`：`C-c C-c` 冲突已修（compile 改 `C-c C-m`），
  两个审计已单独复跑通过；全量待重跑确认。

出口：全量 0 失败，失败重跑数 0。

### GS1-F — 验收与记账

每次全量写清：

- wall clock；
- selected / ok / failed / retried；
- 96 个单审计的 bootstrap 总成本；
- 串行段、组段、structure/build、prewarm 各占多少；
- 与旧 15 分钟对照。

出口：`dev/gate-report.sexp` + [dev/README.md](../../dev/README.md) 更新；
本文件「结果」一节写数字。

## 4. 顺序

1. **GS1-B** 基线复现（没有它，15 分钟只是传说）；
2. **GS1-E** 先让全量可绿（self-hosting / image / C-c）；
3. **GS1-C** core 安全分类（headless 提速）；
4. **GS1-D** 分组/并行（减少进程）；
5. **GS1-F** 收口。

## 5. 文件所有权

本任务只动：

- `dev/check-all.sh`、`dev/audits/groups.sexp`、`dev/audits/*` 中与本任务相关的审计；
- `dev/make-core.lisp`、`dev/bootstrap.lisp`、`dev/bootstrap-body.lisp`；
- `dev/README.md`、本文件、`documentation/status.md` 的必要数字；
- 必要时 `code/gui/clim-esa/eval*.lisp` 的 core-safe 相关实现。

不碰 document/事务/绘制/API 契约；不改 `eikonal.api` 导出（除非另立任务）。

## 6. 验收判据

- `./dev/check-all.sh --full --grouped --jobs 8`：**CHECK-ALL-OK**，0 失败；
- warm cache 下总墙钟 **≤15m**（达不到则在本文件写清每段账和阻塞，不静默）；
- `check-lisp-mode` 从 core 仍 **47/47**；
- SDL/CLIM 审计没有 core 内存崩溃；
- `dev/gate-report.sexp` 的 `:selected 136`、`:exit 0`；
- `check-commit-trailers --strict` 0 missing。

## 7. 结果（滚动）

### 2026-11-13 — 第一片

已完成：

- `bootstrap.lisp` 幂等化；分组镜像只付一次 bootstrap；
- `check-lisp-mode` 加入 `editor-core` 组；
- `eval.lisp` / `eval-commands.lisp` 拆分，文件大小 / ignore-errors 棘轮通过；
- `C-c C-c` 冲突修复（compile 改 `C-c C-m`）；
- `self-hosting` 的 `editor-window` 签名修复；`self-hosting` 3/3、7m43s；
- 新增 `eval-core` 组（10 个 headless 审计，与单跑对拍 10/10、0 失败）；
- 手动 core：单审计 0.9s、`editor-core` 组约 30s；
- core 全量实验证明 SDL 审计不安全，已回滚 gate 的 `--core` 实验。

未完成：

- 全量 15 分钟未复现；最近完整全量 56m16s（修复前，5 失败）；
- 修复后全量已跑：50m22s、134/136，只剩 image 两个；
- image-animation 的 Quicklisp 只读缓存未修；当前缺 `salza2` / `zpng` /
  `skippy` / `ieee-floats` 等归档；
- `self-hosting` 7m43 仍偏慢；
- core 安全名单未接回 gate。

### 2026-11-13 — 修复后全量

- `--full --grouped --jobs 8`：**50m22s**（15:55:12 → 16:45:34）；
- 136 个审计，134 过 / 2 失败；
- 只剩 `image-animation-render` / `image-animation-surface`；
- `self-hosting` 已通过（约 7m43，无超时重跑）；
- 相比修复前 56m16s / 5 失败，减少约 6 分钟和 3 个失败。

### 2026-11-13 — 基线尝试

用旧 commit `1ee041e9`（session 前）建 worktree，并把当前 `user-cache` 硬链过去：

- 跑到 6/134 时 `self-hosting` 仍是 300s timeout（exit 124）；
- 因此这个 commit 上不能复现 14m53；旧记录更可能对应更早的
  self-hosting/审计集，或不同超时/缓存条件；
- GS1-B 下一步要找 **2026-11-10 当天的 commit**，而不是假设 `1ee041e9` 就是基线。

## 7.1 收口（2026-11-13）

1. **image 依赖缓存**：环境里 `salza2` / `zpng` / `skippy` / `ieee-floats` 已解包到
   `~/.quicklisp/dists/quicklisp/software/`，两条 image 审计单独复跑 7/7、11/11 绿；
   不再需要可写 Quicklisp home 才能过。`EIKONAL_QUICKLISP_HOME` 仍作为可选开关保留。
2. **启动**另立 [ST1](2026-11-ST1-startup-fast.md)：warm 源码 7.5s、core 3.5s；目标已满足，
   只修了 `--core` 预检与 core + 开窗崩溃。
3. **headless core 接 gate**：**不做**——warm 全量约 230s，远低于 15m；不承担
   审计分类（safe/unsafe）的风险。
4. 全量重跑：136 项、229s、0 失败 0 重跑，见下。

### 2026-11-13 — warm 全量（真实 checkout，收口）

- `--full --grouped --jobs 8`：**223s**（19:44:47→19:48:30）与 **229s**（19:50:46→19:54:35），
  136 项，**0 失败 0 重跑**，
  `CHECK-ALL-OK`。
- 冷缓存对照：同一命令在 pull 后 / 隔离缓存下 50m22、56m16——差异是全量重编译，
  不是审计变慢；warm 下单个 `dev/bootstrap.lisp` 只有 2.3s。
- 唯一真红（修复前）：eval-core 组的 `check-eval-protocol`。`run-test` 文件名只含
  「系统名 + 秒」，同秒两次调用撞 `.log`（`:if-exists :error` → `FILE-EXISTS`）。
  已改成系统名 + 秒 + PID + 进程内计数器；审计加 1 项 stamp 唯一性断言，
  24/24 连跑 3 次绿。
- `self-hosting` warm **27.9s**（不是 7m43）：它内部的 `make check` 也吃 warm fasl。
- image-animation 两条：Quicklisp 依赖已解包，单独复跑绿。

## 8. 阻塞（已清）

- 旧 15 分钟基线：warm 复测直接约 230s，15m 目标已满足；不再需要旧 worktree 对照。
- SDL/CLIM 与 core：崩溃根因是 `*user-event-id*` 的 foreign 指针，已在 eikonal.clim
  用 init hook 修掉；但 gate 仍不接 core（不划算，见 §7.1）。
- Quicklisp 只读：依赖已在本地解包；`--no-userinit` + `EIKONAL_QUICKLISP_HOME`
  让 run.sh 可换 home，审计仍走 `.sbclrc`。

## 9. 不变量

- 不删审计、不放宽断言换速度；
- core 只用于 headless；SDL/CLIM 审计必须源加载；
- 失败重跑不能掩盖真实失败；
- `--full` 的审计覆盖不下降；
- 每次提速都要有 old/current 对照与可复现命令（warm / cold 分开写）。
