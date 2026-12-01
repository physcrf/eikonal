# AE1 · agent 工具面与任务级评测

> 状态：**completed**（2026-12-01；tool-level suite 落地，model-level 未跑）。
> 来源：AS1 之后讨论「Lisp 对 AI 还没吃到的红利」——没有度量，任何“红利”都只是
> 叙事。`status.md` 的“会话”行仍写“评测（未排期）”。
> 结论：分两层——**无模型的 tool-level suite** 先落地（可回归），**真模型任务集**
> 后做（要凭据/预算）。不把任何一层放进 `make test`。
> 任务窗口规则见 [../tasks/README.md](../tasks/README.md)；能力事实以 [../status.md](../status.md) 为准。
>
> 拥有文件（开工时）：本文、`dev/agent-eval/`（新建：`run.lisp`、`suite.lisp`、
> `tasks/`、`README.md`）、`Makefile`（只加 `agent-eval` 目标，单独提交）、
> `documentation/chat.md`、`documentation/status.md`、`documentation/tasks/README.md`。

## 0. 一句话

先回答“工具面本身对不对”（无模型、可重复），再回答“模型用这些工具能不能把任务做完”
（有模型、要重复与显著性）；没有第一层，第二层的失败无法归因。

## 1. 现状与缺口

### 1.1 已经有的

- `make test`：数据完整性/契约（380 条核心 + 28/197 纯层），不碰窗口。
- `make smoke`：离屏开/编辑/撤销/存盘 5/5。
- `dev/probes/`：手动探针，包含 AS1 的 `check-agent-session.lisp`（16 项）、
  RD1 刷新/场景/公式等。
- `run-audit` / `run-test`：在 child 里跑既有 audit/test 脚本，把 `@@@` 转成结构化
  结果；`dev/repro/` 是文档场景 DSL。
- `make metrics` / `profile` / `cover`：性能与覆盖率，不是任务成功率。

### 1.2 缺口

- 没有**任务级** suite：现在只有“点状探针”，没有“给 agent 一个任务、断言它做成了”。
- 没有基线：无法比较“有 source index / session 持久化 / child 重放”前后的成功率、
  tool calls、tokens。
- 没有 model-level runner：现有 `run-audit` 跑的是 Lisp 脚本，不是模型回合。
- 探针需要人记得跑；没有统一的 `agent-eval` 入口（但也不该进 `make test`）。

## 2. 非目标

- **不**把评测做成门禁：不放进 `make test`，不阻断日常提交；只在显式
  `agent-eval` 目标 / 手动跑。
- **不**在没有凭据时假装有 model-level 结果；没有 API 就只跑 tool-level。
- **不**测“模型智力”或通用 benchmark；只测**这个工作台的 agent 面**。
- **不**覆盖 UI 像素/性能（那是 `make smoke` / `make metrics`）。
- **不**用一次运行下结论；model-level 至少 N 次重复并给区间/中位数。

## 3. 设计

### 3.1 tool-level suite（第一层，先做）

- 位置：`dev/agent-eval/`，与 `dev/probes/` 分开——probes 是点状诊断，suite 是
  任务级断言。
- runner：`sbcl --non-interactive --load dev/agent-eval/run.lisp`；需要 frame 的任务
  用 offscreen frame（照 `dev/smoke.lisp`），不需要 frame 的纯 eval/session 任务
  直接跑。
- 任务 DSL（plist，不引入新依赖）：

```
(:name "source-replace-defun"
 :needs :editor
 :setup ((:open "fixture.lisp") (:goto 120))
 :call (:platform :lisp-source-replace-form
        '(:path "fixture.lisp" :name "FOO" :new-text "(defun foo () 42)" :dry-run t))
 :expect (:status :ok :contains "defun foo"))
```

- 断言类型：状态、字段、文件字节（编辑任务）、编译警告数、undo 后文本、transcript
  条数、权限位。失败打印 `@@@ 失败 <task> <detail>`，退出码非零。
- 先覆盖 12–20 条，按能力分组：
  - 查询：`lisp-describe`/`arglist`/`class`/`lisp-state` 在 agent 路径下非 NIL；
  - 编辑：`editor-edit` revision CAS、`lisp-source-replace-form`（SF1 落地后）；
  - 失败/恢复：`eval-result` 的 condition/restarts、`:restart`；
  - 会话：AS1 的 package/隔离/transcript（把现有 probe 任务化）；
  - image：`lisp-checkpoint` 配方、child `:replay-session`（IM2 落地后）。
- 入口：`agent-eval` 目标（落地时在 Makefile 单独提交；不改 `make test`）。

### 3.2 model-level suite（第二层，后做）

- runner 复用 `eikonal.chat.harness` 的真后端：一次任务 = 一条 chat 会话 + 一个
  目标（prompt + 允许的动作空间 + 期望的最终状态）；N 次重复。
- 指标：
  - **success@1**（最终状态满足断言）；
  - **tool calls / tokens / wall time**（从 harness 事件取）；
  - **恢复率**（遇到 condition 后能用 restart/重试完成）；
  - **会话连续性**（重启/新会话后任务是否仍可完成）。
- 对比：同一批任务在“功能开/关”两组跑（例如无 source index vs 有）；至少给
  success 差值与 tokens 差值的描述统计，不承诺显著性检验（样本小）。
- 凭据：`DEEPSEEK_API_KEY`（见 `chat.md` §凭据）；没有就跳过并明确标记
  `MODEL-EVAL-SKIPPED`，不产出假数字。
- 结果落 `dev/agent-eval/results/YYYY-MM-DD-*.sexp`（本地、0600），不强制入库；
  报告写进本文 §7 或单独 `documentation/agent-eval.md`（开窗时决定）。

### 3.3 与现有门禁的关系

- `make test` / `make smoke` 不变；`agent-eval` 是手动/按需。
- 任务只断言“工具面行为”，不锁死实现细节（例如不比对完整 plist，只比对关键字段）。
- 任何为了变绿而放宽断言，按 AGENTS 的规则拒绝。

## 4. 工作包与顺序

| 包 | 内容 | 估算 |
|---|---|---|
| AE1.1 | runner + DSL + 5 条纯 eval/session 任务（无 frame） | 1 天 |
| AE1.2 | offscreen frame 任务 7–10 条（查询/编辑/恢复） | 1–1.5 天 |
| AE1.3 | `agent-eval` 目标 + `dev/agent-eval/README.md` + 文档 | 0.5 天 |
| AE1.4 | model-level runner + 指标 + 一组对比 | 1–2 天（另需预算） |

顺序：AE1.1 可与 SF1 并行（不改同一文件）；AE1.2 在 SF1.2 之后加 source 任务；
AE1.4 等 SP1/IM2 稳定后再做，避免测一个还在变的接口。

## 5. 出口判据

- `agent-eval` 目标在当前树全绿（记录任务数/失败 0）；失败时退出码非 0。
- 至少 12 条任务覆盖查询/编辑/恢复/会话四组；其中编辑任务断言“目标区间外字节不变”。
- 一条**功能对比**有数字：例如 SF1 前后同一个“替换 defun”任务的 tool calls/成功；
  没有 model 预算就只做 tool-level 的调用次数/耗时对比，并写明没有 model 数据。
- `make test` / `make smoke` 不受影响。
- 结果写进本文 §7：任务清单、跑过的命令、数字、遗留。

## 6. 风险与开放问题

- **frame 启动抖动**：offscreen frame 起不来会让整组红；runner 要有超时与重试上限，
  失败要能区分“环境没起来”和“任务失败”。
- **任务过拟合**：任务只测已知路径；新增能力要补任务，不能只补实现。
- **model 不确定性/成本**：N 次重复、预算上限、可中断；结果只作趋势，不作门禁。
- **凭据与隐私**：prompt/结果可能含路径/代码；只落本地、0600。
- **评测与产品目标**：`status.md` 的“评测（未排期）”是产品排序，不是“不需要”；
  开窗后先在 `tasks/README.md` 登记，不改现有优先级。

## 7. 结果

2026-12-01 完成 tool-level 层（AE1.1–AE1.3）；model-level（AE1.4）没有凭据/预算，
明确跳过，不产出假数字。

**改了哪些文件**

- `dev/agent-eval/run.lisp`：离屏 frame、状态目录、环境变量、加载 suite。
- `dev/agent-eval/suite.lisp`：任务 DSL（`make-task`）、工具调用计数、断言、
  offscreen frame、对比输出。
- `dev/agent-eval/tasks/query.lisp`：`lisp-state` / `lisp-describe` /
  `source-outline`。
- `dev/agent-eval/tasks/edit.lisp`：`source-form`、dry-run、整块替换、过期
  revision、undo、替换后编译 0 warning、`editor-edit` 基线。
- `dev/agent-eval/tasks/recovery.lisp`：`:restart` 恢复、失败结果的
  condition/restarts 形状。
- `dev/agent-eval/tasks/session.lisp`：package 保留、会话隔离、reset 标记、
  快照写入。
- `dev/agent-eval/tasks/image.lisp`：checkpoint、child eval、child
  `:replay-session`、core+replay 拒绝、child 类隔离。
- `dev/agent-eval/README.md`；`Makefile` 只加 `agent-eval` 目标（单独提交）。
- 文档：本文、`documentation/chat.md`、`documentation/status.md`、
  `documentation/tasks/README.md`。

**跑过哪些命令 / 数字**

- `make agent-eval`：任务 21，失败 0，工具调用 35，墙钟约 10.3s，
  `@@@ AGENT-EVAL-OK`。
- 分组：query 3、edit 7、recovery 2、session 4、image 5。
- 对比（tool-level，没有 model 数据）：同一处 defun 替换，
  `lisp-source-replace-form` success=T calls=2 230ms；
  `editor-edit` `replace_text` success=T calls=2 229ms。
- `make test`：380/0；`make smoke` 5/5；`agent-eval` 不进 `make test`。

**任务口径**

- 任务调的是 agent 工具真正走的 `PLATFORM-QUERY` op；frame-local op 经
  `EDITOR-CALL-ON-FRAME` 进 frame 线程。
- 编辑任务各自准备独立 fixture，断言缓冲区文本、磁盘未写、revision/undo、
  替换区间外字节不变、替换结果编译 0 warning。
- 失败区分「环境没起来」（`:needs :editor` 且 frame NIL → ENVIRONMENT）与任务
  失败；runner 有 20s 单次 frame 交接上限。
- 没有模型数据时打印 `MODEL-EVAL-SKIPPED`；不把 tool-level 成功率当 model-level
  结论。

**遗留 / 边界**

- AE1.4 model-level runner（success@1 / tool calls / tokens / 恢复率）未做；
  需要 `DEEPSEEK_API_KEY` 与重复预算。
- 任务只覆盖已知路径，新增能力要补任务；`agent-eval` 不是门禁。
- tool-level 的 21 项是回归基线，不是模型能力证明。
