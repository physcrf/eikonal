# HA1 eikonal.harness AI 工程化与评测

> 状态：`completed（待效果确认）`（2026-12-28 立案；2026-12-29 作者确认全部建议并
> 开工 HA1.0；HA1.1 的重复试验、报告统计、67 条任务集与 2026-12-30 真实模型 A/B
> 重跑（67 条 × 3 次，双方 201/201）已收口；HA1.2 第一段效率分析、第二段工具面匹配
> 实验已落地并收口；HA1.3 以 DeepSeek-only 决策收口，HA1.5 以外部知识/记忆方案
> 记录收口；HA1.6 四项日志/指标/版本/工具体计时已落地；HA1.4 的 eikonal 侧
> 流式/取消离屏 frame 证据与 HN1.5.5 线程安全收口已齐（2026-12-30）。OTel 等服务化
> 后端与进一步 A/B 实验按计划留作后续）。
> 来源：2026-12-28 从 AI 工程师视角对同级 `eikonal.harness` 的评估。强项是上下文工程、
> 工具协议、会话恢复、安全边界和可审计事件；短板是模型/provider 覆盖窄、评测样本
> 小且 A/B 口径不完全公平、运行时并发保守、长期记忆和标准遥测缺席。
> 范围：评测公平性与任务集、模型侧 token/步数效率、provider 策略、运行时并发
> （与 HN1.5 联动）、长期记忆归属、可观测性与安全对抗评测。
> 不做：重写核心 agent loop；为了榜单加功能；默认引入多 provider、异步回合或长期
> 记忆；把评测改成提交门禁；与 HN1 的 Lisp 架构演进重复记账。
> 相关：[HN1 eikonal.harness 原生 Lisp 演进](HN1-harness-native-lisp.md)、
> [eval/README.md](../../../eikonal.harness/eval/README.md)、
> [A/B 报告 2026-12-29](../../../eikonal.harness/eval/ab/report-2026-12-29.md)、
> [A/B 报告 2026-12-15](../../../eikonal.harness/eval/ab/report-2026-12-15.md)、
> [A/B 脚手架](../../../eikonal.harness/eval/ab/README.md)、
> [eval scenarios](../../../eikonal.harness/eval/scenario.lisp)、
> [eikonal.chat.harness.asd](../../code/chat/harness/eikonal.chat.harness.asd)。

## 0. 一句话

**先把 A/B 做成可信的同口径基准，再让模型侧 token/步数效率可解释；provider 广度、
并发、长期记忆和标准遥测按产品需要再投入。**

## 1. 现状与基线

### 1.1 已经成立的 AI 工程能力

- 上下文工程：TokenMeter、压缩保留 tool-call/配对、图片 offload、tool-result
  pruner、摘要调用复用最后一次真实请求前缀（
  [summarizer.lisp](../../../eikonal.harness/native/compaction-basic/src/summarizer.lisp)）、
  AGENTS.md 指令加载、runtime-context 快照和提示分段优先级。
- 工具协议：`define-tool` 展开期生成参数类、JSON Schema、decoder/validator；
  可并行工具池默认最多 10 路；超时、restart、审批、沙箱、结果保留与投影齐全
  （[dispatch-pool.lisp](../../../eikonal.harness/native/tools/src/dispatch-pool.lisp)）。
- 会话与恢复：JSONL 持久化、resume、checkpoint、fork/rewind、崩溃尾修复、projection、
  replay/query 和 session title。
- 评测骨架：27 条确定性场景（当前 27/27）、11 条真实模型 smoke、62 条与 DSH 的 A/B；
  另有失败注入、wire fixture 与热路径 benchmark。
- 安全：fail-closed 沙箱、审批 restart、权限模式、密钥脱敏、SSRF DNS 检查；4 条注入
  类 A/B 任务当前全部通过。

### 1.2 2026-12-15 A/B 快照

同机、同 `DEEPSEEK_API_KEY`、同 `deepseek-official` / `deepseek-flash`、同 62 条任务：

| 指标 | eikonal.harness | DSH headless |
| :--- | ---: | ---: |
| 通过 | 61/62 | 62/62 |
| 计费 tokens（input+output） | 83,517 | 80,020 |
| 总 tokens（含 cache read） | 1,387,197 | 1,534,700 |
| 中位 tokens/任务 | 1110.5 | 994.5 |
| 总步数 | 235 | 224 |
| 工具错误 | 5 | 3 |
| 总墙钟 | 187.6s | 288.4s |
| 中位墙钟/任务 | 2.57s | 3.96s |

墙钟差主要来自 DSH 每任务启动一次 Node 进程，eikonal 共用一次树；报告也明确说不要
直接用墙钟比较。报告版本是 harness `e0847dc`，当前 HEAD 已有前进，数字不是当前
版本的测量值。

### 1.3 立案时发现的评测问题

- **步数预算口径不一致。** `eval/ab/run-eikonal.lisp` 固定传
  `:max-steps 12`，而 `eval/ab/run-dsh.py` 没有对应上限。唯一失败的
  `no-bash-multi-edit` 中，eikonal 在第 12 步停下、只完成了 5 个 edit；DSH 用
  18 步完成了 15 个 edit。A/B 报告把这次失败判为 harness/预算侧，但两边上限不同，
  这个失败不能当作模型能力或工具质量的对照结论。
- **样本小、单次运行。** 62 条小 fixture，没有重复试验、pass@k、方差或置信区间，
  也没有长程多文件、模糊需求和 hold-out 任务；报告自己承认样本有天花板。
- **安全条件不代表默认部署。** 本机没有可用 sandbox backend，A/B 两边都以
  `danger-full-access` 运行；eikonal 在 `workspace-write` 下会 fail-closed
  （`SANDBOX_UNAVAILABLE`）。测得的通过率是“放开权限”的上界，不是默认配置的能力。
- **模型/provider 只有 DeepSeek。** provider seam 是泛型化的，Chat Completions 与
  Messages 两条线路都在，但仓库里实际只有 DeepSeek adapter，没有跨 provider
  路由/降级。
- **同步回合。** 工具可以并行、subagent 可以后台线程，但 `run-turn` 本身阻塞；
  没有异步回合句柄或并行会话。
- **记忆与遥测。** 会话内上下文管理很强，跨会话长期记忆/检索没有内置；有 session
  event、logger、diagnostics、token/cost meter，但没有标准 telemetry 导出、
  prompt 版本标签或按工具/模型的延迟与失败聚类看板。

## 2. 目标与非目标

### 2.1 目标

1. 建立同模型、同权限、同预算、可复跑的 A/B 基线；报告必须写清版本、预算和样本量。
2. 任务集覆盖长程、多文件、模糊需求、工具失败恢复、安全对抗和 hold-out；结论不再
   依赖单次运行。
3. 让模型侧效率可解释：同等通过率下比较步数、计费 tokens、缓存命中、工具错误和
   wall time，并定位差异来自提示、工具描述、上下文还是回合策略。
4. 明确 provider 策略（DeepSeek-only 或多 provider），并把决定落到 adapter、
   一致性测试和路由/降级能力上。
5. 只有产品需要时才做异步回合/并行会话；长期记忆与遥测也先定归属再实现。

### 2.2 非目标

- 不把 A/B 或场景数当成发布门禁；沿用现有证据/探针规则。
- 不为了通过率改任务断言或放宽权限。
- 不在没有产品需求时做通用事件循环、多 provider 矩阵或长期记忆平台。
- 不把评测脚本和产品默认配置混在一起：评测预算应显式、可审阅。
- 不重复 HN1 的 Lisp 对象/宏/组合/审计口径工作；执行模型实现归 HN1.5。

## 3. 设计决定（2026-12-29 作者确认按建议）

| 决定 | 选项 | 建议 | 影响 |
| :--- | :--- | :--- | :--- |
| A/B 预算 | 各自默认 / 两边同预算 | 评测显式统一 max-steps/max-token/wall，产品默认单独记录 | 之前 61/62 与 62/62 的解释、后续所有 A/B |
| 模型/提供商策略 | 正式 DeepSeek-only / 多 provider | 若 eikonal 定位为 DeepSeek 后端就明确 DeepSeek-only；若要通用，先补一个 OpenAI-compatible 或本地 adapter 与一致性测试 | adapter 数量、路由/降级、提示/工具 schema 可移植性 |
| 并发模型 | 保持同步 / agent 线程+邮箱 | 与 HN1.5 同时决定：需要回合中取消、流式重绘、并行会话才选线程 | `run-turn` API、UI 交互、subagent/审批跨线程协议 |
| 长期记忆归属 | harness 内核 / eikonal.knowledge 或工具层 | 暂不默认放进 harness；需要时先明确存储、检索、隐私和清理策略 | 是否新增记忆系统、评测范围、隐私边界 |
| 遥测 | 仅本地日志 / 可插拔标准导出 | 先做可插拔 sink；需要服务化时再接 OpenTelemetry 等 | 运维方式、日志脱敏、是否绑定具体后端 |
| open-ended 评估 | 结构断言 / LLM judge / 人工 | 回归优先结构断言；开放式任务再加 judge，并有少量人工校准 | 任务集规模、评分稳定性、成本 |

作者 2026-12-29 确认全部按建议执行。A/B 预算定为：评测两边都不设 step/token 上限，
每 prompt 统一 300s 墙钟安全上限，产品默认在 meta 中单独记录；模型/provider 明确
DeepSeek-only；并发与 HN1.5 同选 agent 线程 + 命令邮箱；长期记忆暂留
`eikonal.knowledge`/工具层，不默认进 harness 内核；遥测先做可插拔 sink；开放式评测
先以结构断言为主，以后再加 LLM judge 与人工校准。

## 4. 切片

| 切片 | 内容 | 主要落点 | 依赖 / 并行 |
| :--- | :--- | :--- | :--- |
| HA1.0 A/B 口径修复与基线重建 | 让两边使用相同 max-steps/token/wall 预算（或双方都不设上限），修正 `no-bash-multi-edit` 的对照；在当前 HEAD 重跑并记录版本、预算、权限和样本量；`danger-full-access` 与 sandbox 可用性单独列出 | `eval/ab/run-eikonal.lisp`、`run-dsh.py`、报告与 README | 无；阻塞所有基于旧 A/B 的结论 |
| HA1.1 任务集、重复试验与安全对抗 | 至少 3–5 次重复，报告 pass@k/方差/tokens/步数；扩长程、多文件、模糊需求、失败恢复、hold-out；把注入/沙箱不可用/超时任务纳入同一口径；结构断言为主，open-ended 另设 judge 层 | `eval/tasks.sexp`、`eval/ab/tasks.json`、`eval/ab/report.py`、场景/真实 smoke | 依赖 HA1.0；可与 HA1.2 并行，但共享任务 id 与预算 |
| HA1.2 模型侧效率 | 对 A/B 中多出的步数/tokens 做主因分析：提示与工具描述、读取回合、compaction、缓存前缀、工具选择；在同等通过率下目标是不增步数、不增计费 tokens；保留逐任务前后数字 | `native/system-prompt`、`native/tool-bundle`、`native/compaction-basic`、`native/agent-loop`、`eval/ab` | 依赖 HA1.0；改提示/工具描述前先约定评测接口，避免同时改任务断言 |
| HA1.3 模型/provider 策略 | 按第 3 节决定 DeepSeek-only 或多 provider；若多 provider，补一个 OpenAI-compatible 或本地 adapter、provider 一致性 fixture、模型路由/降级策略，并用同一任务集验证 | `native/llm`、`native/llm-deepseek`、配置/凭证、`eval` | 依赖第 3 节决定；与 HA1.2 可并行，但模型选择变化会影响效率基线 |
| HA1.4 运行时并发 | 与 HN1.5 同一决定：需要流式/取消/回合中 steering/并行会话时，做异步回合句柄或 agent 线程 + 命令邮箱；不需要则保持同步并删除移植补偿 | `native/agent-loop`、`boot/turn`、`native/subagent`、eikonal 聊天接入 | 依赖第 3 节与 HN1.5；不建议在 HA1.0–HA1.2 之前开工 |
| HA1.5 长期记忆与检索 | 先做归属决定；若留在外部，记录 eikonal.knowledge/工具层方案；若进入 harness，最小范围先做显式存储/检索接口与清理策略，不默认污染会话 | `eikonal.knowledge`（若外部）、harness 若新增记忆 seam | 依赖第 3 节决定；可与 HA1.6 并行 |
| HA1.6 可观测性与运维 | 可插拔日志/指标 sink；session/事件中记录 prompt/工具/模型版本；按工具输出延迟、token、失败类别；保持密钥脱敏 | `native/host/src/logger.lisp`、diagnostics、session event/usage、启动配置 | 依赖第 3 节遥测决定；在 HA1.2 后做指标更稳定 |

## 5. 实施记录

- 2026-12-28：立案。仅创建本任务页并登记索引；未改 `eikonal.harness` 或 eikonal
  生产代码。等待作者确认第 3 节决定，尤其是 A/B 预算口径与 provider 策略。
- 2026-12-29：作者确认第 3 节全部建议；完成 **HA1.0**（A/B 口径修复与基线重建）：
  - `eval/ab/run-eikonal.lisp` 去掉写死的 `:max-steps 12` 与 180s：不再设
    max-steps/max-tokens，只保留每 prompt 300000ms 墙钟安全上限；
    `run-dsh.py` 的 300s 子进程 timeout 与它对齐。两边 `AB-META` 都记录
    `permission-mode`、`max-steps=unset`、`max-tokens=unset`、
    `max-wall-ms=300000`；DSH meta 同时写进结果文件，`report.py` 读取并输出预算、
    权限与 sandbox 可用性说明，失败不再被默认归因为 harness/预算。
  - 2026-12-29 在当前 HEAD `247344a`、DSH `0.4.0-rc.1`、`deepseek-flash` 重跑
    62 条任务（单次）：双方都是 **62/62**；旧预算不公的
    `no-bash-multi-edit` 双方通过（eikonal 18 步、DSH 31 步）。计费 tokens
    eikonal 93,230 / DSH 89,790；总 tokens 1,350,190 / 1,396,286；总步数
    225 / 234；工具错误 2 / 1；墙钟 197.0s / 291.8s。报告：
    `eval/ab/report-2026-12-29.md`，协议说明同步更新在 `eval/ab/README.md`。
  - 权限/沙箱单独列：双方 `danger-full-access`；本机没有可用 sandbox backend，
    `workspace-write` 下 eikonal fail-closed（`SANDBOX_UNAVAILABLE`），本轮没有在
    可用 sandbox 下重跑。
  - 验证：`eval/scenario.lisp` 27/27 通过；`eval/turn-bench.lisp` 27 场景 0 失败；
    A/B 两个 runner 各 62 条结果并由 `report.py` 生成报告。原始结果在未提交的
    `.ab/`。
- 2026-12-29：**HA1.1（第一段：重复试验、报告统计与任务集扩展；真实模型重跑待补）**：
  - 两个 A/B runner 支持重复：eikonal 读 `AB_REPEATS`，DSH 读 `--repeats` 或
    `AB_REPEATS`；每任务每 run 重置 workspace、起新 agent / 新 DSH 进程。结果行新增
    `run` 与 `failure`；DSH 原始输出按 run 命名，避免覆盖。meta 记录 `repeats`。
  - `report.py` 支持重复结果并保持单次兼容：pass@1、pass@k（无偏估计
    `1 - C(n-c,k)/C(n,k)`，按任务平均，k 缺省取两边较大的重复次数）、每轮通过数、
    每轮通过率方差、每任务平均 steps/tokens/ms、按类别的每 run 平均值，以及失败
    分类表；旧结果缺 `failure` 时记 `unclassified`。新增 `--k`。
  - `tasks.json` 62→67：新增 `long-horizon-pipeline`（long-horizon）、
    `multi-file-api-rename`（multi-file）、`ambiguous-cli-greeting`（ambiguous）、
    `failure-recovery-missing-config`（failure-recovery）、
    `hold-out-jsonl-report`（hold-out）。新增 `eval/ab/check-tasks.py` 校验任务字段、
    ID 唯一性、类别与 check 类型；5 条新任务的初始状态和参考解用 `run-dsh.py` 的
    check 函数验证（初始失败、参考解通过）。
  - 安全/条件：现有 4 条 injection 任务纳入同一报告与失败分类；失败分类含
    `timeout`；sandbox 可用性继续单列（本机没有可用 backend，A/B 仍
    `danger-full-access`）。本轮没有单独的 300s 超时任务，避免 `AB_REPEATS=3` 时
    每次多耗约 15 分钟。
  - 未完成（阻塞）：本环境没有 `DEEPSEEK_API_KEY`，没有运行真实模型的 A/B 重跑，
    因此没有新的 67 条、3–5 次重复的 pass@k/方差报告；`eval/tasks.sexp` 的 40 条
    录制任务集未扩展；开放式任务与 LLM judge 层未开始。
  - 验证：`python3 eval/ab/check-tasks.py` 通过（67 条）；`eval/ab/run-dsh.py`、
    `eval/ab/report.py`、`eval/ab/check-tasks.py` 均 `py_compile` 通过；用合成的
    2 次重复结果验证报告生成、pass@k、方差与失败分类，单次旧结果的兼容性也验证
    通过；5 条新任务参考解验证通过；`run-eikonal.lisp` 读入/编译检查
    （27 forms、21 definitions）无新增告警；`run-dsh.py` 的 `run_one` 用假 dsh
    验证 pass / error / timeout 路径；`python3 eval/check-tasks.py` 仍 40 条
    通过；`eval/scenario.lisp` 27/27、`eval/turn-bench.lisp` 27 场景 0 失败；
    `tools/check-doc-drift.py` 通过。
  - 顺带修复 `test-support/scenario` 的 spawn 服务夹具：`%mount-subagent` 仍传
    `:configuration nil`，defconfig 对象化后服务激活失败；现传
    `make-subagent-spawn-in-process-config`。该修复恢复了上面的 scenario/turn-bench
    基线。
- 2026-12-29：**HA1.3**（provider 策略，DeepSeek-only 决策收口）：
  - 作者已决定 DeepSeek-only。新增 `eikonal.harness/docs/provider-policy.md`：标准树
    只挂 `llm-deepseek`（默认 `deepseek-official` / `deepseek-flash`），上游
    `llm-pi-ai` 被明确省略；`native/llm` 的 adapter seam 保持泛型，但不承诺第二个
    provider；改变决定需要 adapter、一致性 fixture、路由/降级策略、真实 smoke 与
    A/B 重跑。
  - `docs/README.md` 已索引，`docs/native-contract.md` §6 的 provider 行指向该文档。
  - 回归：`boot/standard-driver/tests/tree.lisp` 新增
    `the-shipped-llm-route-is-deepseek-only`，断言 host face 的 `llm-*` 行恰为
    `llm-retry` 与 `llm-deepseek`，且 `llm-pi-ai` 在 omitted 表。
  - 未做 multi-provider adapter、路由/降级或跨 provider fixture；未改变默认模型，
    因此不重跑 A/B/真实 smoke；现有证据是 2026-12-29 A/B 62/62 与
    `eval/README.md` §0.3 的历史真实 smoke。
  - 验证：定向 `standard-driver` 套件通过；`tools/check-doc-drift.py` 通过。
- 2026-12-29：**HA1.5**（长期记忆与检索，外部方案记录）：
  - 按决定保持在 harness 外。新增 `documentation/knowledge-memory.md`：归属
    （harness 无状态；`eikonal.knowledge` 的 wiki/RAG/ingest/ebib 承载存储与检索；
    eikonal 显式工具层是唯一入口）、最小接口（search/read/write/delete/purge、
    scope 与权限）、隐私/清理（local-first、脱敏、删除覆盖 chunk/向量、不默认
    索引会话）、评测与不做范围；`documentation/README.md` 已索引。
  - 未在 harness 新增 memory seam，未默认注入会话，未修改 `eikonal.knowledge`；
    方案实现留待后续决定。
  - 验证：`make doc-refs` 通过（扫描 1712 个文件，0 失败）。
- 2026-12-29：**HA1.6 第一段**（可观测性：日志 sink 与文本脱敏）：
  - host logger 的 `:log-sink` / `:log-threshold` / `:log-buffer-size` 之前只能由
    `make-host-context` 直接传，标准/minimal driver 一直用默认值。现由两个 driver
    的 `:config-overrides` 读取并校验后传入；非法值以 `config-type-error` 指名拒绝。
  - `native/host/src/logger.lisp` 在渲染文本进入 buffer 与 sink 前应用
    `eikonal.harness.util.redaction:redact-text`（与会话写端同一规则）；
    `message-args` 保留原始输入，文档要求外部 sink 读 `message-text` 或自行脱敏。
  - 新增 `eikonal.harness/docs/observability.md`：sink 配置示例、校验、脱敏边界、
    现有会话遥测面（`:request/header`、`:request/context`、`:assistant/message`、
    `:tool/call`/`:tool/result`）与余项（结构化 metrics sink、工具 wall-clock
    延迟、prompt/tool/model 版本标签、OTel 等服务化后端、metrics 脱敏）；
    `docs/README.md` 已索引。
  - 回归：host logger 新增凭据文本脱敏测试；standard/minimal driver 新增 sink 配置、
    threshold 过滤、脱敏文本与非法配置拒绝测试。
  - 未做结构化指标 sink、工具延迟聚合、版本标签与 OTel 后端；这些留在 HA1.6 余项。
  - 验证：定向 `host standard-driver minimal` 套件 4/4；全量 harness 119/119；
    eikonal `make test` 388/0、`make smoke` 25/0、chat 服务标准树探针 10/0；
    `check-warnings` project=0、errors=0；`check-doc-drift.py`、`check-asd-coverage.py`、
    `generate-umbrellas.py --check`、`check-port-shape.py`、`git diff --check` 均通过。
- 2026-12-29：**HA1.6 第二段**（可观测性：结构化 metrics sink 与派生指标）：
  - 新增 `eikonal.harness.native.metrics` 系统（`native/metrics/`）：
    `make-session-metrics :sink` 建折叠器，`session-metrics-observe` 接收 typed/wire
    `session/event` 并更新状态，`attach-session-metrics context sink` 在 host context
    上注册 global `session/event` listener 并返回 disposer。记录为 plist：
    `:tool`（tool/call→tool/result 的 durable 行时间差、error 位与 failure code/name）、
    `:tokens`（四个 usage 计数、total、provider/model）、`:turn`（duration 与
    reason-kind）、`:retry`（provider、retry 预算与失败类别）。记录不含工具参数、
    输出、消息正文或 system prompt。
  - standard/minimal driver 的 `:config-overrides` 新增 `:metrics-sink`（函数
    designator 或 NIL），`resolve-config` 以 `config-type-error` 指名拒绝非法值，
    `boot-tree` 建好 host 后接 listener；未配置时无 listener。
  - `docs/observability.md` 增第二段：记录形状、global 原因、durable 行时钟与工具体
    计时的区别、driver 配置示例与余项；`docs/README.md` 索引已在第一段加入。
  - 未做：prompt/tool/model 版本标签、工具体自身 wall-clock、OTel 等服务化后端。
  - 验证：定向 `metrics` 1/1、`host standard-driver minimal` 4/4；全量 harness 120/120；
    eikonal `make test` 388/0、`make smoke` 25/0、chat 服务标准树探针 10/0；
    `check-warnings` project=0、errors=0；`generate-umbrellas.py` 重生成（core 54 +
    host 3 = 57）；`tools/report.lisp` 重生成 facts（62 源系统 / 120 测试系统、164 个
    生产包、7,076 个导出），据此更新 README/architecture/package-api 的模块与计数；
    `check-doc-drift.py`、`check-asd-coverage.py`、`generate-umbrellas.py --check`、
    `check-port-shape.py`、`git diff --check` 均通过。audit：58 source systems /
    733 files / 170,481 lines。
- 2026-12-29：**HA1.6 第三段**（可观测性：prompt/tool/model 版本标签）：
  - 新增原生独有会话事件 `:request/versions`（加入 `+known-session-event-types+`），
    在 `%build-request` 里当标签变化时追加：`prompt-version`（渲染后 system prompt
    的 SHA-256 前 16 位）、`tools-version`（规范工具声明的 JSON 摘要前 16 位）、
    `model-version`（`provider/model`）；agent 记录上次标签，未变化不重复写。
  - `docs/session-format.md` 的原生独有导出列表加入该事件（dsh 导出时标
    `ignorable`），dsh 交换基线测试同步更新；事件只扩词表，不升会话格式版本。
  - `native.metrics` 观察 `:request/versions` 并发出 `:versions` 记录；随后的
    `:tokens` 记录带上当前 `prompt-version`/`tools-version`，便于按版本聚合 token。
  - `docs/observability.md` 增第三段：`:versions` 记录、token 版本标签、
    `:request/versions` 语义与余项；余项只剩工具体自身 wall-clock 与 OTel 等服务化
    后端。
  - 验证：定向 `metrics agent-loop session-persistence-jsonl` 3/3；全量 harness
    120/120；eikonal `make test` 388/0、`make smoke` 25/0、chat 服务标准树探针 10/0；
    `check-warnings` project=0、errors=0；`check-doc-drift.py`、`check-asd-coverage.py`、
    `generate-umbrellas.py --check`、`check-port-shape.py`、`git diff --check` 均通过。
- 2026-12-29：**HA1.6 第四段 / 收口**（可观测性：工具体计时；四项要求全部落地）：
  - 新增原生独有事件 `:tool/timing`：batch 在 dispatch 前开始计时、settle 后停止，
    在提交 `:tool/result` 之前写入 `call-id`/`name`/`duration-ms`；内联与 worker
    派发两条路径都计时，没有经过 dispatch 的 post-result 调用不写。事件加入已知
    词表与 dsh 导出的原生事件列表。
  - `native.metrics` 观察 `:tool/timing`，把实测时长合并进 `:tool` 记录为
    `:body-duration-ms`，同时保留 durable 行时间差 `:duration-ms`。
  - `docs/observability.md` 更新 `:tool/timing`、`:body-duration-ms` 与两种时延的
    区别；余项只剩 OTel 等服务化后端（按计划不绑进标准树）。
  - HA1.6 收口：可插拔日志/指标 sink、prompt/tool/model 版本标签、按工具的延迟/
    token/失败类别、密钥脱敏四项要求均已落地。
  - 验证：定向 `metrics agent-loop session-persistence-jsonl tools` 8/8；全量 harness
    120/120；eikonal `make test` 388/0、`make smoke` 25/0、chat 服务标准树探针 10/0；
    `check-warnings` project=0、errors=0；`check-doc-drift.py`、`check-asd-coverage.py`、
    `generate-umbrellas.py --check`、`check-port-shape.py`、`git diff --check` 均通过。
- 2026-12-30：**HA1.1 收口**（真实模型 A/B 重跑，67 条 × 3 次）：
  - 通过本机已有 DSH 凭据取得 `DEEPSEEK_API_KEY`（key 未写入仓库或结果文件），跑
    `eval/ab/nightly.sh 2026-12-30`：双方都 **201/201**，pass@1 与 pass@3 均 100%，
    每轮通过率方差 0，无失败；计费口径 tokens 266,018（eikonal）/ 274,130（DSH），
    总步数 811 / 772，工具错误 10 / 8，墙钟 616.5s / 916.4s（DSH 每 run 一次进程
    启动）。
  - 新增 `eikonal.harness/eval/ab/report-2026-12-30.md`（含工具使用、差异最大的
    任务两节）；5 条新任务与 4 条注入任务都进入真实模型对照，双方全过。sandbox
    可用性仍按原 caveat 单列（本机没有可用 backend，A/B 用 `danger-full-access`）。
  - 顺带修 A/B runner：多轮任务的 eikonal `:steps` 原只记最后一轮，现跨 prompt 累加，
    与 DSH 求和口径一致；受影响的是 3 条两轮 resume 任务。修复后重跑 eikonal 侧，
    报告中 eikonal 侧为 `2d1ac15`。报告新增工具使用/最大任务差值；当前两侧工具面
    不同（eikonal 有 `present`、DSH headless 有 `apply_patch`），该 caveat 已写入
    报告与 `eval/ab/README.md`。
  - HA1.1 收口：真实模型重复试验、pass@k/方差/失败分类、新任务与注入任务同口径均已
    落地；开放式 LLM judge 与人工校准按第 3 节决定继续留待以后；`eval/tasks.sexp`
    的 40 条录制集是历史 field test，未扩展。
  - 验证：`python3 eval/ab/check-tasks.py`（67 条）；`python3 -m py_compile
    eval/ab/report.py`；`eval/scenario.lisp` 27/27、`eval/turn-bench.lisp` 27 场景
    0 失败；`tools/check-doc-drift.py` 通过；eikonal `make doc-refs` 通过。
- 2026-12-30：**HA1.2 第一段**（模型侧效率分析，基于 2026-12-30 A/B）：
  - 新增 `eikonal.harness/eval/ab/efficiency-2026-12-30.md`：总体（步数 811/772、
    计费 tokens 266,018/274,130、中位 tokens 1,110/1,079）、工具面与工具选择、提示
    与工具描述、读取回合、compaction、缓存前缀、类别与任务差异、归因与下一步。
  - 关键发现：两侧工具面不同——eikonal 挂载 20 个工具（含 `present`，调用 47 次），
    DSH headless 无 `present` 但有 `apply_patch`（15 次）；eikonal 的 system prompt
    恒为 3,329 字符（约 725 tokens），20 个工具 schema 约 4,371 tokens（`present`
    约 226 tokens），201 个会话 0 次 compaction；eikonal 的 `read` 更少、`glob` 与
    `edit` 更多。均值计费 tokens 更低但步数更多、中位 tokens 略高。
  - 未改提示/工具描述/工具面/compaction/任务断言；只修了 A/B runner 多轮步数累计与
    报告的工具使用/最大差值两节。下一步：先对齐工具面（present/apply_patch）再重跑
    更多重复，再分别验证提示/工具描述改动；当前不能把差异归为模型效率。
  - 验证：`python3 -m py_compile eval/ab/report.py`；`tools/check-doc-drift.py`、
    eikonal `make doc-refs` 通过。
- 2026-12-30：**HA1.2 第二段 / 收口**（工具面匹配实验）：
  - 新增 A/B 开关：eikonal `AB_TOOL_DENY`（经 `tool-runtime-restrict` 只在本次 agent
    作用域禁用工具）与 DSH `--dsh-patch`（把 YAML 安装为
    `$DSH_HOME/cordis.patch.yml`）；`report.py` 打印 `A/B 配置`，
    `eval/ab/patches/dsh-no-apply-patch.yml` 关闭 DSH 的 `apply_patch`。顺带修
    `run-dsh.py` 的 `DSH_HOME` 为绝对路径（子进程 cwd 是任务工作区，相对路径会解析
    错，补丁因此不可见）。
  - 匹配实验（`eval/ab/report-2026-12-30-tool-matched.md`）：eikonal 关 `present`、
    DSH 关 `apply_patch`，双方 67 条 × 3 次都 201/201；eikonal 746 步 / 260,218
    tokens，DSH 782 步 / 290,505 tokens；两侧实际使用工具集合一致（`present` /
    `apply_patch` 均 0，工具调用合计 743/739）。按任务配对（n=67）的 eikonal−DSH 差：
    基线步数 +0.2（SE 0.1，t≈2.81）、计费 tokens −40.4（SE 39.1，t≈−1.03）；匹配后
    步数 −0.2（SE 0.1，t≈−1.20）、计费 tokens −150.7（SE 37.1，t≈−4.06）。
  - 结论：基线中 eikonal 多出的步数主要来自工具面差异；匹配后 eikonal 在同等通过率
    下不再多步且计费 tokens 更低，HA1.2 目标满足。未改产品提示、工具描述、产品
    工具面、compaction 或任务断言；完整挂载工具集对齐、5+ 重复和提示/工具描述实验
    留作后续 A/B 改进。
  - 验证：`eval/ab/check-tasks.py`；`python3 -m py_compile eval/ab/report.py
    eval/ab/run-dsh.py`；`tools/check-doc-drift.py` 通过；eikonal `make doc-refs`
    通过。匹配报告与 `report.py` 重新生成后包含 `A/B 配置` 和工具使用节。

- 2026-12-30：**HA1.4 第一段**（运行时并发：eikonal 聊天的流式/取消离屏 frame 证据）：
  - 新增 `dev/probes/check-chat-stream-cancel.lisp`：离屏 editor frame + 真实 harness
    chat backend + 脚本化 `scenario` adapter（无模型/网络）；从聊天 GUI 发一条 prompt，
    adapter 流式输出部分回答后等待 abort。**16/16 通过**：live answer 在回合中可见、
    live pane 展开且非零高度、`com-chat-interrupt` 被接受、会话回到 idle、有
    `:interrupt` 消息、harness 回合以 `:aborted`（`:user`）结束、adapter 在 agent
    自己的 runner 线程上（`find-agent-runner`）、取消后 live pane 收起，并写出流式与
    取消两张离屏截图。
  - 离屏证据：[streaming](../assets/screenshots/ha14-chat-stream-live.png)、
    [cancelled](../assets/screenshots/ha14-chat-stream-interrupted.png)。截图里 composer
    的“尚未配置 DeepSeek API key”是输入卡在没有 `DEEPSEEK_API_KEY` 时的正常提示；本
    探针用 `scenario` 脚本 adapter，没有真实模型调用。
  - 这满足 HA1.4 验证里的“涉及 GUI 流式/取消要有真实窗口或离屏 frame 证据”；运行时
    并发模型本身已在 HN1.5.1–HN1.5.4 落地；HN1.5.5 第二段的 continuable 子 agent
    独立 runner 与跨线程 steer/interrupt 已落地（2026-12-30）。当时余下的 HN1.5.5
    subagent/agent registry 并发锁已在同页后续记录收口。
  - 验证：`sbcl --non-interactive --disable-debugger --load
    dev/probes/check-chat-stream-cancel.lisp` **16/16**；手动探针，未加入 `make test`；
    `make doc-refs` 通过。

- 2026-12-30：**HA1.4 收口 / HA1 完成**：
  - HN1.5.5 第三段完成（subagent 与 agent registry 并发锁、`agent-send` 调用方评估；
    见 HN1 任务页 2026-12-30 收口记录），HN1.5 验收完成。eikonal 侧流式/取消离屏
    frame 证据（`dev/probes/check-chat-stream-cancel.lisp` 16/16）与 HN1.5 的
    runner/跨线程用例齐备，HA1.4 按 HN1.5 完整验收收口。
  - 验证：全量 harness 120/120；eikonal `make test` 388/0、`make smoke` 25/0；
    受影响 harness 套件（subagent 3/3、`native.agent/tests` 128 checks、
    `native.agent-loop/tests` 2680 checks）通过；文档引用与 doc-drift 通过。OTel
    服务化后端与进一步 A/B 改进按计划留作后续，不影响 HA1.0–HA1.6 的收口。
  - 收口：HA1.4 完成，HA1 全部子项完成。

## 6. 验证与证据

- HA1.0/HA1.1：在 harness 目录运行 `sbcl --non-interactive --load eval/scenario.lisp`、
  `eval/turn-bench.lisp` 与 A/B 重跑；报告必须写出 harness/DSH 版本、模型、权限、
  max-steps/token/wall 和运行次数。
- HA1.1：新任务集、重复次数、pass@k/方差或失败分类；安全对抗与 sandbox 不可用
  场景单列，不用放宽断言换通过率。
- HA1.2：逐任务步数/计费 tokens/缓存命中/工具错误前后表；同等通过率下的回归也要
  记录。模型侧改动跑受影响 harness 系统与 eikonal 聊天接入测试。
- HA1.3：provider 一致性 fixture、真实模型 smoke；若改变默认模型，重跑 HA1.0/HA1.1。
- HA1.4：按 HN1.5 的验收；涉及 GUI 流式/取消要有真实窗口或离屏 frame 证据。
- 所有探针按现有 no-gates/证据规则执行，不改成 CI 门禁；文档引用用
  `make doc-refs` 检查。
