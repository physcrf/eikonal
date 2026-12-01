# IM2 · image 的可复现实验：checkpoint 配方与 disposable child

> 状态：**completed**（2026-12-01）。
> 来源：AS1 之后讨论「Lisp 对 AI 还没吃到的红利」——image 快照/回滚还没用起来。
> 结论：**不做活 GUI 的 save-and-die / in-image 回滚**；做“重启很便宜 + 重建很确定 +
> 实验可丢弃”三件事：checkpoint 配方、child 会话重放、image 代际记账。
> 任务窗口规则见 [../tasks/README.md](../tasks/README.md)；能力事实以 [../status.md](../status.md) 为准。
> **本窗口不新增日常门禁**；验证走 `make test` + 一个跨进程手动探针。
>
> 拥有文件（开工时）：本文、`code/gui/clim-esa/platform-self.lisp`、
> `code/gui/clim-esa/platform-write.lisp`、`code/gui/clim-esa/platform-command.lisp`、
> `code/gui/clim-esa/eval-child.lisp`、`code/gui/clim-esa/eval-socket.lisp`
> （child 请求/响应，只加字段）、`code/gui/clim-esa/platform-runtime.lisp`、
> `code/chat/harness/harness-tool-registration-*.lisp`、
> `code/chat/harness/harness-mode.lisp`、`dev/probes/check-image-repro.lisp`、
> `documentation/chat.md`、`documentation/status.md`、`AGENTS.md`、
> `documentation/tasks/README.md`。

## 0. 一句话

Lisp 的 image 红利不在“把活 image 存下来再恢复”，而在**源是真相、重启便宜、重建
可复现、危险实验可以扔进一个 child**。

## 1. 现状与缺口

### 1.1 已经有的

- `eval` 工具（`harness-tool-registration-inspect.lisp`）在 fresh child SBCL 里跑
  一个 form；`profile` 可选 `core` / `workspace`。
- `dev/make-core.lisp` 把 `eikonal.editor`（含 CLIM/chat 依赖、不含 frame/SDL/用户
  配置）dump 成 core，child 可以 `sbcl --core` 起步。
- `run.sh --core` / `EIKONAL_RUN=0`：core 是缓存，过期/损坏回退源码。
- `platform-self.lisp`：`*platform-image-generation*` 与
  `*platform-image-loads*`（最近十次 `:system`/`:file` 加载）；`lisp-generation` 工具
  把代数与加载历史交给 agent。
- `platform-write.lisp`：`lisp-load-system` / `lisp-load-file` 的写闸与文件级白名单。

### 1.2 缺口

- `*platform-image-loads*` 只留最近十条，重建配方会丢早期加载。
- 没有 `lisp-checkpoint`：agent 知道“脏了”，但不知道**怎么重建到当前这一代**。
- child 只加载 workspace，**没有本对话的定义**；agent 不能把“当前对话的 scratch
  定义 + 一个危险实验”放进 child。
- 没有把“主 image 坏了怎么办”的恢复流程写成工具/文档：现在靠人重启、再手动
  load；agent 无从下手。

## 2. 非目标

- **不**对活 GUI 做 `save-lisp-and-die`：dump 会结束进程，CLIM/SDL frame、窗口、
  后台线程都不能原样恢复。
- **不**做 in-image 回滚/类重定义回滚：attached image 没有硬回滚，结构/类重定义
  可能让 image 永久不可 reload（`eikonal.harness/docs/platform-introspection-plan.md`
  §1.8）。
- **不**用 `sb-posix:fork`：多线程 + CLIM/SDL 下不安全；`fork` 也在写闸黑名单里。
- **不**做远程/跨机共享 image。
- **不**把 child 当安全沙箱：它是**隔离崩溃/脏状态**，不是 OS 权限边界；路径围栏
  与审批仍在主 image。

## 3. 设计

### 3.1 checkpoint 配方

- 把 `*platform-image-loads*` 从“最近十条”扩成**有界完整历史**（例如 64 条），并
  在 `platform-image-generation` 里带 `:truncated`；超出时明确告诉 agent 配方不完整。
- 新工具 `lisp-checkpoint`（`runtime-read`）返回：

```
(:generation N
 :cold-p nil
 :truncated nil
 :loads ((:generation 1 :kind :system :name "eikonal.math")
         (:generation 2 :kind :file :name "/.../foo.lisp")
         ...)
 :recipe ((:kind :system :name "eikonal.math")
          (:kind :file :name "/.../foo.lisp")
          ...)
 :restart "EIKONAL_RUN=0 ./run.sh"   ; 人类提示，不是执行命令
)
```

- `:recipe` 是从 cold image 重建到第 N 代的**有序** load 列表；agent 重启后可以按
  它逐条调 `lisp-load-system` / `lisp-load-file`（同闸、同白名单），也可以交给人。
- 不保存“当时的返回值/求值结果”；源是真相，配方只保证**加载顺序**。
- `:truncated t` 时配方不可信，要显式说“从头重来或重启”。

### 3.2 child 会话重放

- 扩展 `:eval-child` 的参数（平台 op 与 `eval` 工具）：
  - `:replay-session`（bool，默认 nil）：为 true 时，child 先按 SP1 的 transcript
    重放成功条目（最近 N 条，默认 20），再求值目标 form；
  - `:replay-limit`（integer，默认 20）；
  - `:replay-stop-on-error`（默认 t）。
- child 侧流程：`load workspace`（现有）→ 逐条 replay（`*read-eval*` 关、过符号闸）
  → eval 目标 → 返回 `(:child-result ... :replay (:count N :failed ...))`。
- 只支持 `:workspace` profile（`core` 没有 eikonal.editor，重放 eikonal 定义会失败）；
  `:core` 与 `:replay-session` 同时给就拒绝。
- 超时：replay 预算按条数/秒数封顶；默认 `timeout` 仍由调用方给，超时杀 child。
- **不把 child 的 replay 结果带回主 image**：它只用于“这个实验在重放后的状态里是否
  成立”；要带回定义，走 `lisp-load-file`/`lisp-compile` 的显式路径。

### 3.3 主 image 的恢复流程

- `lisp-checkpoint` 的配方 + `lisp-generation` 的 `:cold-p` 是“要不要重启”的判据。
- 写进 `AGENTS.md`/`chat.md`：image 被改坏/类重定义后，**重启**（`./run.sh` 或
  `--core`），再用配方逐条 load；不要在坏 image 里继续。
- 不给“撤销上一代”的假承诺；要干净就重启。

### 3.4 工具面与动作空间

| 工具/参数 | 分区 | 作用 |
|---|---|---|
| `lisp-checkpoint` | `runtime-read` | 当前代数、完整加载历史、重建配方、是否截断 |
| `eval` 的 `:replay-session` | `runtime-dev`（`eval` 已在 dev） | child 先重放会话成功条目，再求值 |

- 计数：新增 `lisp-checkpoint` 一个只读工具，`runtime-read` 34 → **35**；
  `runtime-dev` 49 不变（`eval` 已在列表，只加参数）。
- `lisp-checkpoint` 只读，不需要写闸；`eval` 的 child 重放沿用 `eval` 的现有审批。

## 4. 工作包与顺序

| 包 | 内容 | 估算 |
|---|---|---|
| IM2.1 | loads 历史扩展 + `lisp-checkpoint` + 截断语义 | 0.5–1 天 |
| IM2.2 | child 请求/响应加 replay 字段；child 侧重放；错误/超时 | 1–1.5 天 |
| IM2.3 | `eval` 工具参数、动作空间 35/49、文档/AGENTS | 0.5 天 |
| IM2.4 | 跨进程探针：配方重建 + child 重放 + 坏实验隔离 | 0.5 天 |

顺序：SP1 先落地（replay 需要持久 transcript）；IM2.1 可与 SP1 并行（不同文件），
但开工仍按“一次一个窗口”的规则串行。

## 5. 出口判据

- `make test` 全绿（记录实际数字）；改 UI 跑 `make smoke` 5/5。
- 探针 `dev/probes/check-image-repro.lisp`（手动，起进程）覆盖：
  1. 在主 image 里 `lisp-load-system`/`lisp-load-file` 各一次，`lisp-checkpoint`
     给出有序配方；`lisp-generation` 的代数与配方条数一致；
  2. 新进程按配方逐条 load 后，`lisp-generation` 到同一代（允许名字/路径一致）；
  3. child `:replay-session t` 能拿到主对话里定义的一个函数并求值成功；
  4. `:core` + `:replay-session t` 被拒绝；
  5. 一个故意写坏类定义的 child 实验不影响主 image（主 image 仍能 eval）；
  6. loads 超限时 `:truncated t`，配方被标为不完整。
- 实机：在活窗口里加载一个文件，`lisp-checkpoint` 看配方，重启后按配方恢复；人能看到
  同一代数。
- 结果写进本文 §7：改了哪些文件、跑过哪些命令、数字、遗留。

## 6. 风险与开放问题

- **配方不是快照**：它只恢复“加载顺序”，不恢复动态状态（全局变量、随机种子、
  打开的缓冲区）。文档必须写清。
- **load 的副作用**：`lisp-load-system` 可能触发编译/注册；配方重放要当成写操作，
  走审批。
- **child 重放成本**：core 3.5s / 源码 7.5s 起步，再加 20 条重放；默认超时要覆盖，
  超时就杀，不承诺半成品可用。
- **core 与源码不一致**：`run.sh` 已有 mtime/预检回退；配方里的 core 路径也要检查
  代数，不要用过期 core。
- **类重定义**：即使 child 里也遵守“外部编译 → 只加载 defun 级改动”的既有结论；
  child 只是隔离，不是让坏定义变安全。
- **安全**：child 的路径围栏/审批仍在主 image；child 内部不新增沙箱承诺。

## 7. 结果

2026-12-01 完成。

**改了哪些文件**

- `code/gui/clim-esa/platform-self.lisp`：装载历史上限 64；`platform-image-generation`
  增 `:truncated`；新增 `platform-image-checkpoint`（代数、历史、冷启动重建配方、
  `:restart` 人类提示）。
- `code/gui/clim-esa/platform-write.lisp`：`platform-eval-child` 增
  `:replay-session` / `:replay-limit` / `:replay-stop-on-error` / `:session-id`；
  父进程取成功 transcript form、过符号闸；`:core` + replay 拒绝。
- `code/gui/clim-esa/eval.lisp`：`eval-result` 增 `replay` 槽；`eval-form` /
  `eval-string` 透传 replay 参数；`eval-result-plist` 带 `:replay`。
- `code/gui/clim-esa/eval-child.lisp`：请求/响应加 replay 字段；父进程预检 replay
  form；child 结果带回 `:replay`。
- `dev/eval-child.lisp`：child 侧先逐条重放（`*read-eval*` 关、包跟随上一条结果），
  失败默认不跑目标 form，响应带 `:replay`。
- `code/gui/clim-esa/platform-command.lisp`：`:lisp-checkpoint` 分派、
  `:eval-child` 透传 replay/session 参数。
- `code/chat/harness/*`：`lisp-checkpoint` 只读工具；`eval` 加 replay 参数；
  动作空间 `runtime-read` 36→37、`runtime-dev` 53→54。
- `dev/probes/check-image-repro.lisp`：主进程 + recipe 子进程的 15 项探针。
- 文档：本文、`documentation/chat.md`、`documentation/status.md`、`AGENTS.md`、
  `documentation/tasks/README.md`。

**跑过哪些命令 / 数字**

- `make test`：核心检查 380，失败 0；`@@@ 加载 + 运行 6065 ms`。
- `make smoke`：5/5。
- `sbcl --non-interactive --load dev/probes/check-image-repro.lisp`：15/15，
  `@@@ IMAGE-REPRO-OK`。
- `asdf:load-system "eikonal.chat.harness"`：编译通过（无新增 warning）。
- 动作空间实测：`editor-read 11 / editor-act 15 / runtime-read 37 / runtime-dev 54`。

**实现口径**

- 配方是**加载顺序**：`loads` 最新在前、上限 64，`:recipe` 反转为从冷到当前；
  不恢复全局变量、缓冲区、求值结果。`:truncated t` 表示早期装载已丢，配方不可信。
- 失败的装载也占一代（name 带「失败」），会留在历史与配方里；重放它仍会失败。
- child replay 只在 `:workspace`；`:core` + replay 在父进程直接报
  `REPLAY_NEEDS_WORKSPACE`。父进程和 child 都过符号闸；起始 package 用
  session 快照的 package，之后跟随每条的 `in-package`。
- replay 失败且 `:replay-stop-on-error t` 时目标 form 不执行，child 返回
  `REPLAY_FAILED` 但保留 `:replay` 摘要。
- 子进程定义/类只活在 child；探针验证 `im2-child-only` 没有进入主 image。

**遗留 / 边界**

- 配方不含「当时是否失败」的结构化标记；按 name 的「（失败）」判断不可靠。
- child replay 每条最多 90s 预算内的 20 条；没有按秒数单独限流。
- 不做活 GUI 的 save-and-die / in-image 回滚；坏 image 仍然只能重启。
- core 与源码不一致时仍走 `run.sh` 的 mtime/预检回退；探针强制
  `EIKONAL_CORE=0` 以固定源码路径。
