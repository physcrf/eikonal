# RP1 — agent 的 eval/test 闭环与 image（人的 REPL 是第二客户端）

> 状态：**completed**；2026-11-13 收口：A0–A5 落地（child eval/test/audit、image/core、inspect/backtrace/restart、_Lisp_/_Debugger_/_Inspector_、socket/日志/cancel/token/live 提升）；`check-debugger` 20、`check-inspector` 21、`check-eval-socket` 21、`check-eval-log` 9、`check-eval-protocol` 31；门禁 140/140。
> **排序按 AI 收益**：先把 agent 的 `edit → compile → test → inspect → 再改` 闭环做通，
> 人的 REPL / debugger / inspector UI 放 A4。
> 上位：[EP1](2026-11-EP1-eval-protocol.md)（协议）、[architecture.md](../architecture.md) §1.0、
> [2026-11-platform-roadmap.md](2026-11-platform-roadmap.md)（agent 自省，历史参考）。
> Lisp 模式在 [LM1](2026-11-LM1-lisp-mode.md)：核心自带的 `eikonal.lisp-mode`，不新开仓库；
> 本任务改 eikonal core 与 agent 工具层，不碰 document/事务写路径。
> 相关：[api-stability.md](../api-stability.md)、[command-layer.md](../command-layer.md)、
> [status.md](../status.md)。

## 0. 一句话

先让 agent 拿到**结构化、隔离、可复现**的 eval/test/inspect 工具，再谈人用的
REPL/debugger/inspector；image 的三种时间尺度（core / generation / child）都是为这条
闭环服务的。

## 0.1 为什么是这个顺序

现在主要是 agent 写代码。它每天在做的事是：

```text
读文件 → editor-edit / 写文件 → 编译 → 跑测试/审计 → 看失败 → 再改
```

这条链上最贵的不是「打字」，是**反馈**：

- 工具返回散文，模型要再解析；
- 测试只能 shell + `@@@`，失败名和 checks 数不结构化；
- eval 只能进 live image，风险高、审批多，失败还可能把编辑器弄坏；
- 不知道 live image 是不是盘上那一版，测试结果可能对不上源码；
- 失败只有字符串，没有 condition/restart/backtrace，agent 只能猜。

所以 A0–A2 全部围绕 agent 的反馈质量；A4 的人侧 UI 是同一协议上的第二个客户端，
可以用同样的 `eval-form`，但不阻塞 AI 闭环。

## 1. 现状（2026-11-12 核对）

| 事实 | 依据 |
| :--- | :--- |
| 启动是 `sbcl --non-interactive`，没有 listener | [run.sh](../../run.sh#L51) |
| agent 有 `lisp-eval` / `lisp-compile` / `lisp-load-*`，但结果拼成文本 | [harness-tool-registration.lisp](../../code/chat/harness/harness-tool-registration.lisp#L457-L520) |
| `lisp-eval` 只接受一个 form 字符串，没有 package/timeout/output/restarts | 同上 |
| 没有结构化测试工具；测试走 shell + `@@@` | `dev/audits/audit-support.lisp`、`dev/check-all.sh` |
| `lisp-describe` 只到符号级，没有对象 path inspect | [platform-runtime.lisp](../../code/gui/clim-esa/platform-runtime.lisp) |
| 没有 `*debugger-hook*` / backtrace 面 | `grep debugger-hook` = 0；`trivial-backtrace` 只在 chat watchdog |
| 没有 `save-lisp-and-die` / core | `grep save-lisp-and-die` = 0 |
| image 代际计数已有，但没有 source hash / stale | [platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp#L12-L30) |
| frame 线程交接已有，但只有一个 pending 槽 | [editor-tools.lisp](../../code/gui/clim-esa/editor-tools.lisp#L308) |
| 命令结果已有 `:recoveries` | [command-outcome.lisp](../../code/gui/clim-esa/command-outcome.lisp#L95-L115) |
| agent 动作空间已有 `editor-read` / `editor-act` / `runtime-read` / `runtime-dev` | [check-agent-eval.lisp](../../dev/audits/check-agent-eval.lisp#L28-L50) |

结论：**agent 有半个 REPL，但没有闭环；人侧是零。** RP1 先补 agent 那一半，
再用人侧 UI 复用同一协议。

## 2. 目标与非目标

**目标：**

- agent 能在一个隔离 image 里 eval、编译、跑测试/审计，拿到结构化结果；
- 失败时拿到 condition / restarts / backtrace，能选 restart 或重试；
- 每个结果带 image 身份（generation / core / source hash / stale），不测错版本；
- live image 的写仍然需要显式 `:live` + 审批；
- 人的 REPL / debugger / inspector 在 A4 作为第二客户端接上。

**非目标：**

- 不做 Swank/SLIME 兼容（A5 只做本地 socket）；
- 不做「dump 活窗口」；
- 不做多用户/远程；
- 不改 document 写路径、事务、layout；
- 不要求 agent 用 REPL buffer（它用工具，不用 UI）。

## 3. 组件

```text
code/gui/clim-esa/eval.lisp          eval-form / eval-string / eval-batch / 结果 plist
code/gui/clim-esa/image.lisp         core metadata / generation / source hash / image-status
code/gui/clim-esa/inspector.lisp     inspect-object：path -> slots/elements
code/gui/clim-esa/debugger.lisp      condition/restarts/backtrace 的结构化捕获
code/gui/clim-esa/repl.lisp          *Lisp* buffer（A4，人侧）
code/gui/clim-esa/eval-socket.lisp   本地 socket（A5）
code/chat/harness/harness-tool-registration.lisp
                                     eval / run-test / run-audit / inspect / image-status 工具
dev/eval-child.lisp                  child image 求值/测试入口
dev/make-core.lisp                   core 构建
```

## 4. 阶段

### A0 — 结构化 eval 工具（3–5 天）

**目标：先让 agent 拿到数据，不再解析散文。**

- `eval.lisp`：`eval-form` / `eval-string`、`:worker` / `:frame` / `:child` 分派骨架、
  timeout、取消句柄、`*frame-thread*` 断言。
- `platform-query` 新增 `:eval`，返回 EP1 的 `eval-result-plist`；
  `lisp-eval` 工具改成消费 plist，不再 `(format nil "~a~%→ ~a" ...)`。
- 结果里带 `:condition` / `:restarts` / `:output` / `:generation`；失败用 `:is-error`。
- 最小 `M-:`（dogfood，人也能验证协议）；完整 REPL 留 A4。
- `check-eval-protocol`（静态白名单 + 线程断言 + 结果形状）；
  `check-agent-eval` 加一个 `runtime-dev` 的 eval 任务。

> A0 阶段 child 入口还没接：agent 的 `eval` 暂时 `:live` + 审批，先把结构化结果做出来；
> A1 再翻成 child 默认。不要为了让 A0 好写就把 live 默认开放给 agent。

**出口：** agent 的 `lisp-eval` 返回稳定 plist；`(error "x")` 带 condition/restarts；
`(+ 1 2)` 的 `:printed` 是 `"3"`；`check-agent-eval` 新任务过。

### A1 — child image + 测试工具（5–7 天）

**目标：agent 的默认实验在一次性 image 里跑，失败不碰编辑器。**

- `dev/eval-child.lisp`：`--core` 子进程、stdin form、stdout `eval-result-plist`、
  timeout/kill；没有 core 时回源加载（慢，但可用）。
- `eval-in-child`：agent `eval` 默认 `:child`；`:live` 显式才进 live。child 不受
  `EIKONAL_AGENT_RUNTIME_WRITE` 限制（不碰 live image），但仍跑
  `platform-write-check-form` 的符号闸；它不是 OS 沙箱，文件/网络/子进程与 shell 工具
  同一套信任模型。
- child profile：`:core`（默认，最小）/ `:workspace`（core + 同级 `eikonal.*` 包）/
  `:user`（再加 config，显式才用）。包开发用 `:workspace`，不要用 live image 代替测试。
- child 从**盘上**读文件：来源 buffer 有未保存修改时，`run-test` / `run-audit` 默认拒绝
  并提示；`eval` 可以把 buffer 文本传进 child（`:buffer`），或显式 `:save-first t`。
  不要让 agent 测「盘上旧代码」还以为是刚改的版本。
- `run-test` / `run-audit`：在 child image 里跑一个测试/审计，返回
  `(:checks N :failures M :failed-names (...) :duration-ms ... :log-path "...")`；
  不再让 agent 用 shell 解析 `@@@`。`run-audit` 支持 `:changed t` / `:paths`，
  复用 `dev/audits/manifest.sexp` 的映射，只跑受影响的审计。
- 编译诊断：`lisp-compile` / `lisp-load-file` 返回 `:warnings`
  `(:file :line :message :severity)`，不是一坨 stdout；优先 `handler-bind` 收
  `compiler-note` / `compiler-warning`，拿不到 source 的给原文，不假装有行号。
- `eval-batch`：一组 form 在同一个 child image 里跑，减少往返。
- `image-status` / `source-hash` 的最小版本：source 侧用 `git HEAD` + dirty 标记；
  每个结果带 `:image (:source-hash ... :stale ...)`。A3 再补 core id / built-at /
  loaded systems。
- core 命令：`eval-defun` / `eval-region` / `compile-defun` / `load-file`；边界与包由
  mode 的 `mode-defun-bounds` / `buffer-package` 给，agent 可调用时显式
  `:agent-callable :yes`。包不重复注册同名命令。
- `check-agent-eval` 加 child/test/batch 任务；工具表里 `runtime-dev` 加
  `eval` / `run-test` / `run-audit`。
- 工具改名：`lisp-eval` → `eval`（child 默认）/ `eval-live`（live 审批）；
  `lisp-eval` 留一个版本的别名，`check-agent-eval` 的工具表同步。
- `check-agent-loop`：脚本化（无模型）跑 `edit → child eval → run-test → 修 → 再测试`，
  断言每一步的结构化结果与最终绿；这是 AI-first 的端到端见证。

**出口：** agent 用「child eval → run-test → 拿失败名」跑完一个红/绿循环；
child 崩溃不影响编辑器；source hash 不符时结果 `:stale t`；`check-agent-eval` 新任务过。

### A2 — inspect / backtrace / restarts（5 天）

**目标：失败不是字符串，是可操作的对象。**

- `inspect-object`：按 path 看对象/槽/数组/缓冲区/装饰；结果
  `(:type :slots :elements :doc :path)`；`inspect` 工具进 `runtime-read`。
- `backtrace`：结构化帧（`:index :function :source :line`）；child 里由子进程
  `prin1` 输出，不靠解析 stderr。
- `restarts`：条件还活着时捕获 `(:name :label :description)`；agent 带 `:restart :retry`
  重试；live debugger 的阻塞选择留 A4。
- `check-eval-protocol` 覆盖 condition/restart/backtrace；`check-inspector`。

**出口：** agent 能 inspect 一个 buffer/decoration/chat message；失败结果带
backtrace + restarts；`:restart :retry` 能重跑。

### A3 — base core + 快速 child（5 天）

**目标：让整条闭环快，而且知道测的是哪一版。**

- `dev/make-core.lisp`：load 系统（无 frame、无 SDL、无 config）→
  `save-lisp-and-die` → `_eikonal-fasl/eikonal.core`。
- `run.sh --core` / `EIKONAL_CORE=1`：core 存在且不 stale 就用；否则回源并打印原因。
- `image.lisp`：core metadata（`git HEAD` / dirty / `dev/versions.sexp` / built-at /
  source hash / loaded systems）、`image-status`；A1 的 `:stale` 判定接上 core id。
- 每个 eval 结果带完整 `:image`；source hash 与 core 不符时 `:stale t`。
- child 是独立进程：多个 subagent 可以各跑一个 child，不抢 live image 的全局锁；
  这是 AI 并行实验的便宜实现。
- `check-image` 覆盖 metadata/stale；child 默认用 core，warm eval 目标 < 1s。

**出口：** `--core` 冷启动比源加载快一个数量级（目标 < 0.5s，实测为准）；
agent 在 stale image 上测试时会被明确告知；child eval 明显变快。

### A4 — 人的第二客户端（5–7 天）

**目标：同一协议上的人侧 UI，不另造一套 eval。**

- `*Lisp*` 结果 buffer / REPL：prompt + 可编辑输入 + 只读输出；`C-j` / `C-RET` 提交；
  history、TAB 补全、多行 incomplete。
- `*Debugger*`：condition/restarts/backtrace；数字选 restart；`q` abort；`R` retry。
- `M-x inspect`：presentation 对象 → slots/entries；`TAB` 展开、`C-c C-s` set-slot。
- REPL 的 headless 覆盖在 `check-lisp-mode`；`check-debugger` / `check-inspector` 各有独立审计。

**出口：** 人能 `M-:`、开 REPL、选 restart、inspect；这些全部走 A0 的 `eval-form`，
没有第二条求值路径。

### A5 — socket / 共享日志 / 提升（5 天）

**目标：让外部客户端、人的操作和 agent 的实验汇到同一条可回放的日志。**

- `eval-socket.lisp`：Unix domain socket（`EIKONAL_STATE_DIR` 下，0600），
  `:eval` / `:inspect` / `:image-status` / `:cancel`；默认关，`EIKONAL_REPL_SOCKET=1` 开。
- eval log：每次 agent/human eval / compile / load / test 记一条
  `(:caller :form :package :image :result :approval :time)`；agent 能引用，人能查。
- 提升工作流：child 里验证通过的改动 → `lisp-load-file` / `lisp-load-system` 进 live
  （`approval :ask`）→ generation +1；失败可回退到冷启动。
- `check-eval-protocol` 的「一条路径」断言绿；socket 客户端 smoke test。

**出口：** 外部客户端能 eval/inspect；agent 能引用 eval log；child → live 的提升有
一条明确、可审批的路径。

## 5. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `code/gui/clim-esa/eval.lisp` | 新增（A0） |
| `code/gui/clim-esa/image.lisp` | 新增（A3） |
| `code/gui/clim-esa/inspector.lisp` | 新增（A2/A4） |
| `code/gui/clim-esa/debugger.lisp` | 新增（A2/A4） |
| `code/gui/clim-esa/repl.lisp` | 新增（A4） |
| `code/gui/clim-esa/eval-socket.lisp` | 新增（A5） |
| `code/chat/harness/harness-tool-registration.lisp` | 新工具/结构化结果（A0–A3） |
| `code/gui/clim-esa/platform-runtime.lisp` / `platform-write.lisp` / `platform-self.lisp` | 新增 query op（A0–A3） |
| `code/gui/clim-esa/editor-tools.lisp` | 单槽 → 队列、线程断言（只改这一处共享文件） |
| `code/gui/clim-esa/eikonal.editor.asd` | 加组件（顺序见下） |
| `code/api/api-manifest.sexp`、`code/api/packages.lisp`、`code/api/surface.lisp` | EP1 共管，v14→v15 |
| `code/package/manifest.lisp` | `+runtime-api-version+` 15 |
| `run.sh` | `--core` / 回退 |
| `dev/bootstrap.lisp` | core 恢复后的源码注册 |
| `dev/make-core.lisp`、`dev/eval-child.lisp` | 新增（A3/A1） |
| `dev/audits/check-agent-eval.lisp` | 新任务、工具表/指纹（A0–A5） |
| `dev/audits/check-eval-protocol.lisp`、`check-image.lisp`、`check-debugger.lisp`、`check-inspector.lisp` | 新增（REPL 覆盖在 `check-lisp-mode`） |
| `dev/audits/manifest.sexp`、`dev/audits/groups.sexp` | 登记审计 |
| `documentation/*.md` | 按阶段更新 |

**不碰**：`code/document/`、`code/base/` 的写路径、`code/gui/clim-esa/base/` 的
document surface（除导出）；这些是别的窗口的地盘。

组件顺序（`eikonal.editor.asd`）：

- `eval` 放在 `editor-tools` 之后（用 `editor-call-on-frame`）；
- `inspector` / `debugger` 放在 `help` 之后；
- `image` 放在 `gui` 之后；
- `repl` 放在 `document-editor` 之后（A4）；
- `eval-socket` 放最后（A5）。

具体行由窗口按 asd 现状插，注释写清「为什么排在这里」。

## 6. 验收（AI-first）

**预期收益（数字以实测为准，不写死）：**

| 指标 | 现状 | 目标 |
| :--- | :--- | :--- |
| agent 的 edit→test 反馈 | shell + 冷启动，分钟级 | child + core，秒级 |
| 失败信息 | 一行文本 | condition / restarts / backtrace |
| 测试结果 | `@@@` 文本 | `:checks/:failures/:failed-names` |
| 风险实验 | live + 审批 | child，无审批 |
| 版本判断 | generation | source hash + stale + core id |
| 人机协作 | 人看 diff | child 验证 → live 提升，一次审批 |

- `EIKONAL_RUN=0 ./run.sh` 构建；`check-agent-eval` 的 Tier A 新任务全过。
- **闭环**：agent 用一个工具序列完成「改文件 → child 编译/加载 → 跑测试 → 拿失败名
  - condition/backtrace → 选 restart/重试 → 通过」，全程无人工。
- **结构化**：`eval` / `run-test` / `run-audit` / `inspect` / `image-status` 返回稳定
  plist；工具 handler 里没有 `"→"` 之类的 prose 解析。
- **隔离**：agent 默认 `:child`；live 需要 `:live` + 审批；child 崩了不影响编辑器。
- **stale**：source hash 与 image 不符时 `:stale t`；agent 不会把旧代结果当已验证。
- **测试**：`run-test` 返回 `:checks/:failures/:failed-names/:duration-ms/:log-path`；
  `@@@` 不再由 agent 解析。
- **性能**：warm core 的 child eval < 1s；`--core` 冷启动 < 0.5s（实测为准）。
- **人侧**（A4，不阻塞 A0–A3）：`M-:`、`*Lisp*`、`*Debugger*`、`M-x inspect` 可用。
- **审计**：`check-eval-protocol`、`check-image`、`check-lisp-mode`（REPL）、`check-debugger`、
  `check-inspector` 全绿；`manifest.sexp` 登记。

## 7. 风险与回退

- **child 与审计的冷启动假设**：有些审计假设冷启动/独占；`run-audit` 先在 child 里跑，
  不可重入的标 `:cold-only`，不在 live/child 里跑。回退：agent 仍可用 shell 跑
  `dev/check-all.sh`。
- **core 与 SDL/CLIM**：只能在开 frame 前 dump；restore 后 SDL 初始化失败就回退源加载，
  core 标 `:unsupported`。回退：删 core 不影响源加载。
- **live image 损坏**：人 REPL 可以 `defclass`/`load-system`；agent 的 live 写仍要审批。
  回退：冷启动。
- **线程**：`editor-call-on-frame` 目前只允许一个 pending；先改队列，再加 REPL。
  回退：REPL 的 `:frame` 形式暂时拒绝并提示。
- **工具表/指纹**：新增工具会改变 `check-agent-eval` 的 fingerprint；每次加工具都要
  同步 `*eval-mode-tools*` 与基线，不能只改工具不改审计。
- **审批疲劳**：如果 child 也要审批，AI 的收益就没了；child 默认 `:none`，
  只有 live 提升才 `:ask`。这是本任务最重要的策略选择。

## 8. 结果

### 2026-11-12 — A1 child eval 第一片（已落地）

- `eval-in-child` / `dev/eval-child.lisp` / `dev/child-bootstrap.lisp`：`:core` 裸 CL、
  `:workspace` 加载 editor；request/response plist、超时杀进程、父进程结构化结果。
- `run-audit`：child 跑 `check-<name>.lisp`，返回结构化 checks/failures/failed-names/
  duration/log；agent 工具进 `runtime-dev`，动作空间 28。
- `run-test`：child 里跑 FiveAM suite，返回 tests/failures/failed-names；agent 工具进
  `runtime-dev`，动作空间 29。
- `eval` agent 工具默认 child（`core`/`workspace`），不审批；`lisp-eval` 仍是
  live + 审批。动作空间 30。
- A3 core 第一片：`dev/make-core.lisp` + `run.sh --core`；core 启动 2.5s（无包），
  `:workspace` child 1.6s；`run-test` 1.1s、`run-audit` 5.1s；stale core 由
  `image-status` 的 source hash 拒绝。
- `image-status`：core metadata + current source hash + stale；agent 工具进
  `runtime-read`，动作空间 31。
- `check-eval-protocol` 21/21；`check-action-space` 222/222；`check-agent-eval` 20/20。
- 未做：`run-test` / `run-audit`、agent 默认 child、core。

### 2026-11-13 — A2 第一片：结构化 backtrace 与 inspect

- **backtrace 不再是字符串**：新增 `code/gui/clim-esa/eval-backtrace.lisp`。
  `%eval-backtrace-frames` 用 `sb-di` 在 handler 里（条件还活着时）抓
  `(:index :function :source :line :form)`；SBCL 的 debug info 只到源文件 + 顶层
  form 号，`:line` 明确为 NIL，`:form` 是有用的替代。live 与 `:workspace` child 走
  同一条 `eval-form`；`:core` 裸 child 在 `dev/eval-child.lisp` 里有自己的
  `child-backtrace`/`child-restarts`。`*Lisp*` 展示用 `eval-backtrace-text`，
  仍接受旧 child 的字符串结果。
- **inspect**：新增 `code/gui/clim-esa/inspector.lisp`。`inspect-object` 统一返回
  `(:type :path :doc :slots :elements)`：buffer（名字/文件/改没改/只读/模式/point/
  行数/package + decorations）、decoration（区间/attributes）、chat-message
  （role/kind/text/timestamp），其余对象回落到类名 + 文档 + 已绑定槽 + 序列元素；
  所有可选读取都经 `%inspect-probe`，读不到只是 NIL，不让 inspector 失败。
- **agent 面**：平台查询 `:inspect`（frame 局部；`target` = buffer / decoration /
  message，`buffer` 名字可选、`index` 默认 0）；工具 `inspect` 进 `runtime-read`。
  当时的动作空间 **32**（四档 11/15/20/32；现 33，四档 11/15/21/33），`inspect` 只读、无审批。
- **审计**：新增 `check-inspector`（11 项，含离屏 frame 的 `:inspect` 分派与
  「没有聊天会话」错误）；`check-eval-protocol` 扩到 25 项（结构化帧 + `:core` child
  的帧/restarts）；`check-action-space` / `check-agent-eval` 的工具表同步到 32。
- **restart**：`eval-string` / `eval-form` 接受 `:restart`，按名字（大小写不敏感、
  忽略包）找活动 restart 并调用；resume 后正常返回算 `:ok`，ABORT 类仍按非局部退出。
  `:workspace` / `:core` child 同样支持；agent 工具 `eval` / `lisp-eval` 加可选
  `restart` 参数。`check-eval-protocol` 加 5 项（worker 无/有 restart、名字不存在、
  workspace child、core child），共 30 项。
- **未做**：A4 的 `*Debugger*` / `M-x inspect` UI（A2 的 agent 面已齐）。

### 2026-11-13 — A4 第一片：_Debugger_ 事后视图

- 新增 `code/gui/clim-esa/debugger.lisp`：`debugger-text` 把失败结果按
  condition（code/message/class）、form、restarts（编号/名字/描述）、结构化
  backtrace 分节展开；明确标注「栈已展开，这些 restart 不能再调用」。
  `show-debugger` 把它放进只读 `*Debugger*` text buffer 的 split pane。
- 命令：`M-x lisp-debugger`（显示上次失败）、`M-x lisp-debugger-retry`
  （`debugger-retry-result` 重跑同一个 form，成功/仍失败都刷新）、
  `M-x lisp-debugger-quit`（收起 pane）。
- `check-debugger`：10 项（文本分节、retry 第二次成功并真的执行两次、
  成功结果不冒充错误、无 form 时 NIL、三个命令注册）。
- **阻塞式 restart 选择**：`*eval-debugger-p*` + `*eval-debugger-choice-function*`
  在条件还活着时提示（`q` abort / `R` retry / 数字选 restart）；retry 重跑整个
  form，最多 `*eval-debugger-retry-limit*`（3）次。默认**关**，\`M-x
  lisp-debugger-toggle\` 开；真实 chooser 是 minibuffer 读一行，headless 或取消失败
  都按 :abort 处理，不替代原错误。`caller :agent` 的求值强制不弹（agent 的失败
  必须立刻返回）。chooser 可注入，`check-debugger` 用它测 restart/abort/retry
  与「agent 不弹」四条路径（17 项）。
- **人的 _Inspector_ pane**：新增 `code/gui/clim-esa/inspector-ui.lisp`。复用
  `inspect-object`，把 type/path/doc/slots/elements 渲染成只读 `*Inspector*`
  split pane；`M-x lisp-inspect`（光标下的 decoration，否则当前 buffer）、
  `lisp-inspect-buffer`、`lisp-inspect-quit`。`decoration-covering-p` 按半开区间
  判定；没有 frame 时 `show-inspector` 只返回 NIL。`check-inspector` 加 7 项
  （渲染、目标回落、区间边界、命令注册），共 18 项。
- **`*Debugger*` 局部键表**：`debugger-mode` + `debugger-table`（继承
  `text-editing-table`），`R`/`r` 直接 retry、`q` 收起；阻塞提示本身仍走
  minibuffer（`q`/`R`/数字）。`check-debugger` 加 3 项（mode 注册、R/q 绑定），
  共 20 项。
- **`*Lisp REPL*` 输入模式**：新增 `lisp-repl-mode`（父 `lisp-mode`，保留
  IN-PACKAGE/font-lock）与 `lisp-repl-table`；`*Lisp REPL*` buffer 用它打开，
  `C-j` / `C-RET` 直接提交输入尾巴（不再只靠 `C-c C-j`）。`check-lisp-mode`
  50 项。
- **Lisp 符号补全**：新增 `code/lisp-mode/completion.lisp`，把光标前的 token
  扩成所有包的 external symbol 候选；挂进 `lisp-mode` 的
  `completion-functions`，`C-M-i`（以及 `*Lisp REPL*` 里的 `TAB`）都能用。
  `check-lisp-mode` 53 项。
- **只读输出**：`*Lisp*` 结果 buffer 设成 read-only（结果是输出，可复制/可
  kill；可编辑输入在 `*Lisp REPL*`）；`check-eval-protocol` 加一条断言。
- **inspect 目标**：`M-x lisp-inspect` 现在按 decoration → 光标下的 document
  node → buffer 解析；node 用 `platform-current-state` 的 caret 取，
  没有 frame 时明确 NIL。`check-inspector` 19 项。
- **REPL prompt**：`*Lisp REPL*` 现在以 `;; CL-USER> ` 这样的提示结尾，每次
  提交把 `;; => 结果` 与下一个 prompt 一起追加（`repl-prompt-string` /
  `lisp-repl-result-text`）；输入尾巴仍从最新 prompt 之后算。
  `check-lisp-mode` 55 项。
- **presentation 对象**：`presentation-object-of-node` 把 `message-node` 还原成
  那条 `chat-message`（其余节点原样），`M-x lisp-inspect` 因此在聊天 panel 上
  直接检查消息；链接这类由包注册的 inline object 作为节点被通用 inspect 覆盖。
  `check-inspector` 21 项。
- **A4 收口**：_Lisp_（只读输出）+ _Lisp REPL_（prompt、C-j/C-RET、TAB 补全、
  C-c C-g）、_Debugger_（事后视图 + R/q + 阻塞 restart 选择）、_Inspector_
  （buffer/decoration/node/chat message）都已落地。人的 `*Debugger*` 仍走
  minibuffer 提示而不是面板内按键选择——这是刻意的简化。
- **agent 引用 eval log**：平台 `:eval-log` + 只读工具 `eval-log`（`runtime-read`，
  可带 `limit`），agent 能直接读最近条目；四档变为 **11/15/21/33**。
  `check-eval-log` 9 项、`check-action-space` / `check-agent-eval` 同步。
- **A5 出口对照**：外部客户端能 eval/inspect/cancel/image-status；agent 能引用
  eval log；child→live 的**可审批**路径是既有的 `lisp-load-file` /
  `lisp-load-system`（部署闸 + 工具审批），`:eval-live` 是额外的 opt-in 快路。

### 2026-11-13 — A5 第一片：本地 eval socket

- 新增 `code/gui/clim-esa/eval-socket.lisp`：Unix domain socket，默认关，
  `EIKONAL_REPL_SOCKET=1`（非空且不是 `"0"`）时随 `(eikonal)` 启动，退出时关掉。
  路径在 `EIKONAL_STATE_DIR`（默认 `~/.eikonal.d/`）的 `repl.sock`，bind 后
  `chmod 0600`。
- 协议：一条请求 sexp、一条响应 sexp；op 有 `:ping`、`:image-status`、`:eval`
  （child，走 `platform-eval-child`，支持 profile/package/timeout/restart）、
  `:inspect`（frame 局部；无 frame 时明确失败）。请求只在校读时绑到 KEYWORD，
  求值不受影响。
- `:cancel`：socket 每个连接一个线程；请求带 `:id` 时，child 进程登记进
  `*eval-child-inflight*`，另一条连接可以 `(:op :cancel :id "...")` 杀掉它，
  正在等待的 eval 以 `:failed` 返回。未登记的 id 明确失败。
- 顺手修掉一个真 bug：`sb-ext:process-kill` 收的是**信号编号**而不是 `:sigkill`；
  原先超时/取消的 kill 被 `with-optional-value` 吞掉，child 其实从没被杀过。
  现在超时与取消都真的会杀进程。
- 审计 `check-eval-socket`：13 项（文件存在 / 0600、ping、image-status、core
  child eval、未知 op、无 frame inspect、cancel 命中、被取消的 eval 失败、
  未知 id、开关默认与 =1、stop 后删文件）。
- **共享 eval log**：新增 `code/gui/clim-esa/eval-log.lisp`。`eval-string` /
  `eval-batch` 结果经 `*eval-log-hook*` 追加到 `<state-dir>/eval-log.sexp`
  （一行一个 plist：time/source/status/form/printed/output/condition/duration）；
  默认关，`EIKONAL_EVAL_LOG=1` 开；写失败不打断求值；字符串里的换行压成空格
  以保证一行一条。socket 加 `(:op :eval-log :limit N)` 读回最近 N 条。
  `check-eval-log` 6 项（ok/失败/batch/关闭不写/socket eval/socket 读回）。
- **轮转**：默认超过 1 MiB 时把 `eval-log.sexp` 改成 `.1` 备份再重开
  （`EIKONAL_EVAL_LOG_MAX_BYTES` 可调）；追加与轮转用一把锁串行，读回时
  `.1` + 当前文件合起来取最近 N 条。`check-eval-log` 加到 8 项。
- **协议版本**：socket 的每条响应带 `:version 1`；`check-eval-socket` 的 ping
  断言它。
- **可选 token**：`EIKONAL_REPL_TOKEN=1` 时 socket 启动生成 `<state-dir>/repl.token`
  （0600），请求必须带匹配的 `:token`，否则 `:failed "unauthorized"`；stop 时删掉。
  默认关（socket 文件本身 0600）。`check-eval-socket` 加到 18 项。
- **child→live 提升**：socket 加 `:eval-live`——把 child 里验证过的 form 在本
  live image 的 worker 线程重跑，并把 `eval-result` 原样返回；默认关，
  `EIKONAL_REPL_LIVE=1` 开。纯表达式安全；要改缓冲区仍应走编辑器的命令/桥
  （这条限制是刻意的，不在 socket 线程里碰 frame 状态）。`check-eval-socket`
  加到 21 项（默认关、成功、失败带 condition）。
- **未做 / 后续**：live 提升的逐次审批与 frame 局部版本；A5 的推送式日志
  （现在客户端主动拉 `:eval-log`）。

## 附录 A：人侧键位（A4）

| 键 | 命令 | 阶段 |
| :--- | :--- | :--- |
| `M-:` | eval-expression | A0（最小）/ A4 |
| `C-x C-e` | eval-last-sexp | A4 |
| `C-M-x` | eval-defun | A4 |
| `C-c C-r` | eval-region | A4 |
| `C-c C-c` | compile-defun | A4 |
| `C-c C-k` | load-file | A4 |
| `C-j` / `C-RET` | repl-submit | A4 |
| `C-c C-z` | switch-to-repl | A4 |
| `C-g` | eval-cancel | A4 |
| `M-x inspect` | inspect | A4 |

> `C-c C-c` / `C-c C-k` 在 A4 先绑 core 命令；LM1 的 `lisp-mode` 装上后由
> `mode-defun-bounds` / `mode-evaluate` 提供语义，不另写同名命令。

## 附录 B：审计草案

- `check-eval-protocol`：静态扫 `code/` 里的裸 `eval`，白名单只许减；运行时跑
  `eval-form` 的四种 source、线程断言、`incomplete-form`、`(error "x")` 的
  condition/restarts/backtrace。
- `check-agent-eval`：给 `runtime-dev` 加 child eval / run-test / run-audit 任务，
  给 `runtime-read` 加 inspect / image-status；工具表与 fingerprint 同步。
- `check-agent-loop`：无模型、脚本化的 `edit → child eval → run-test → 修 → 再测试`；
  断言结构化结果、`:stale`、`:failed-names` 与最终绿。
- `check-image`：core metadata 的 sexp 形状、stale 判定、`image-status` 输出。
- REPL 的 headless 覆盖在 `check-lisp-mode`；`check-debugger` / `check-inspector`：A4 的 headless 部分。
