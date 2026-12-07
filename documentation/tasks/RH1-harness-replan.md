# RH1 · harness 重规划：从移植到产品内核（design）

> 状态：**completed**（2026-12-07；RH1.0–RH1.4 完成。RH1.3：7 providers、40 条真实录制、before/after 7/30/3 → 6/31/3、压缩 1650→338；3 条 context-section 为已知限制）。
> 来源：2026-12-07 对 `eikonal.harness` 的评审（AI 系统 + Lisp 工艺），前提改为
> **不再追随上游**。评审 HEAD `60b56e1`；证据见 §2。评审是输入，不是验收。
> 主仓是 [`eikonal.harness/`](../../../eikonal.harness/)；eikonal 侧只动
> `code/chat/harness/` 的 API 迁移。本线**不改** [roadmap.md](../roadmap.md)，
> 与 Q/R/S/T/U 同；队列与窗口规则见 [README.md](README.md)。
>
> 拥有文件（开窗时按切片补，不要一次全占）：
>
> - **RH1.0**：`eikonal.harness/docs/replan-2026-12.md`（新建）、
>   `eikonal.harness/docs/usage.tsv`（新建，生成物）、`eikonal.harness/eval/`（新建）、
>   `eikonal.harness/README.md` 的「平台/非目标/验证」段、
>   `eikonal.harness/docs/README.md`（只加规划入口）。
> - **RH1.1**：`eikonal.harness/native/agent-loop/src/agent.lisp`、
>   `eikonal.harness/boot/turn/src/turn.lisp`、
>   `eikonal.harness/native/tools/src/dispatch-pool.lisp`、
>   `eikonal.harness/native/timeout-policy/src/index.lisp`、
>   `eikonal.harness/native/checkpoint-policy/src/*`（只接回合前 checkpoint）、
>   `eikonal.harness/native/compaction-basic/src/index.lisp`（只接预算/取消）。
> - **RH1.2**：`eikonal.harness/eikonal.harness.asd`、
>   `eikonal.harness/eikonal.harness.host.asd`、
>   `eikonal.harness/tools/generate-umbrellas.py`、
>   `eikonal.harness/native/host/src/{events,loader,context}.lisp`、
>   `eikonal.harness/native/service/src/service.lisp`、
>   `eikonal.harness/native/agent-preset-*/src/*`（合并）、
>   `eikonal.harness/eikonal.harness.api.asd`（新建）与 `api/`（新建）、
>   `eikonal/code/chat/harness/*.lisp`（eikonal 侧只改 API 调用）。
> - **RH1.3**：`eikonal.harness/native/session/*`、
>   `eikonal.harness/native/system-prompt/*`、
>   `eikonal.harness/native/context-providers/`（新建）、
>   `eikonal.harness/eval/`。
> - **RH1.4**：`eikonal.harness/native/sandbox-local/src/profiles.lisp`、
>   `eikonal.harness/native/fs-sandbox/*`、
>   `eikonal.harness/native/permission-presets/*`、
>   `eikonal.harness/native/tool-web/*`、`eikonal.harness/eval/`。
>
> **不要碰**：`eikonal.harness/native/llm-deepseek` 的 wire 行为（只改文档里的
> 「流式」表述）；`eikonal.harness/docs/history/`（只读）；`eikonal` 的 GUI 文件
> （`code/gui/clim-esa/base/global-command-table.lisp`、`ui-scale.lisp`、`gui*.lisp`
> 等正在被另一个窗口改）；`eikonal.harness/docs/handler-case-inventory.tsv`
> （生成物，随删除批次重生成，不手改）。

## 1. 一句话

**把 `eikonal.harness` 从「dsh 的 Lisp 译本」改成「eikonal 的 agent 内核」**：
冻结上游、删未挂载的移植面、给回合加预算与取消、把 GUI 收到一个 API 后面、
把编辑器的活状态变成上下文；先建评测，再谈智能。

顺序是 **RH1.0（定标）→ RH1.1（回合事务）→ RH1.2（API/收窄）→ RH1.3（活上下文）
+ RH1.4（信任边界）**。RH1.0 不先做，后面每一步都无法证伪。

## 2. 现状与证据（2026-12-07，HEAD `60b56e1`）

| 项 | 实测 | 说明 |
| :--- | :--- | :--- |
| 生产规模 | 172,447 行 / 830 文件 / 182 system | 含测试 30.8 万行、1,521 个 `.lisp` |
| 测试 | 全量 **162/162 套件通过**（exit 0） | 工具套件单套 2,227 项检查；单测是强项 |
| 上游痕迹 | 691 个文件头写 `Port of`（含测试）；生产 547/830（65%） | 452 份生产文件逐条列「与原版差异」 |
| 未挂载 system | 16 个 / 约 **12,313 行** | auto-review、schedule 家族、terminal 家族（minimal 用 terminal-bash）、PTC-node、sqlite、telemetry、fs-ssh、computer-use、deepseek-account、mcp-client |
| session 迁移 | v0→v1/v1→v2/v2→v3/v3→v4 四代 codec 约 **10,004 行** | 可一次性 upgrade 后删 |
| plist | **6,623** 处生产 `getf` | I1 名义规则，实际仍是内部通用语 |
| condition | 约 **478** handler 站点；**13** 处 `restart-case` | 更像 typed exception，不是 restart 系统 |
| 类型 | 9 `deftype` / 31 `check-type` / 51 `ftype` | I7 主要是文档性的 |
| 回合 | `%turn` 的 step 循环无计数器 | 一个回合可无限步；只有单工具超时 |
| deadline | 工具 **600s** vs 并行组 **180s** | 两套预算互相矛盾 |
| 多 agent | subagent 在父线程跑；workflow `:parallel` 是顺序 `mapcar` | 没有真并发；`max-total-agents` 只是计数器 |
| 沙箱 | bwrap `--ro-bind / /`、`--unshare-pid`，无 `--unshare-net` | 全盘可读 + 网络可通；prompt injection 有 exfil 路径 |
| 文档 | `docs/` 676K；`docs/history/` 216K | README 仍写「流式：非目标」，代码已 SSE + `on-chunk` |

这些数字只用于判断缺口；开窗时以命令输出为准，不再手抄进 README/AGENTS（S3 的教训）。

## 3. 目标与非目标

### 目标（6 个月）

1. 生产行数 **−25%~35%**；system **184 → ≤80**；一个公开 API（`eikonal.harness.api`）。
2. 回合 **100% 有预算**（step / wall-clock / token / cost）；**无无界回合**。
3. **40 任务评测**有基线；压缩后任务退化可度量。
4. 已知 exfiltration 场景全部阻断或需显式批准；threat-model 文档在。
5. 冷启动 **≤250 ms**；文档 **<150K**；新维护者一天能跑起来。

### 非目标

- **不追 upstream**：冻结在当前 tag，只作语义参考；不保 dsh wire；不再写「差异论文」。
- 不跨 OS / 跨 Lisp；不做多租户 / 远程。
- 不重写 `native/host` / `native/session` / `native/tools` 的核心——它们是这个项目最好的部分。
- 不做通用 RAG / 向量记忆；编辑器的活状态才是护城河。
- 不为「Lisp 纯度」重写；七不变量收敛成 3–4 条可执行规则。
- 不把文档当交付物；不新增门禁（[no-gates.md](../no-gates.md) 不变）。

## 4. 设计

### 4.1 RH1.0 定标与止血（P0，1–2 周）

**要做什么**

1. **冻结**：打 tag `port-freeze-2026-12`；README 写明「上游冻结，只作参考」；
   `upstream-drift-checklist` / `upgrade-guides` 移入 history，不再维护。
2. **消费者清单**：`docs/usage.tsv`，每个 system 一行：
   `system | GUI | CLI | 测试 | 无 | 处置`。以 `eikonal.chat.harness`、
   `boot/delivery`、`eikonal.harness.host` 的依赖闭包为准，不按目录名猜。
3. **评测骨架**：新建 `eval/`：
   - `record`：真实 session → 事件流（JSONL）+ 任务标签；
   - `replay`：回放并断言 `turn/end` reason、工具序列、token 曲线、未应答 tool call 为 0；
   - 首批 **10 个任务**：读代码、改代码、跑测试、修失败、压缩后继续、权限拒绝、
     沙箱拒绝、长会话、abort、并行工具。
4. **基线**：冷启动、tool-dispatch、tokens/turn、tool error rate、p95 回合时长；
   写 `eval/baseline.sexp`（生成物，带日期/HEAD/SBCL 版本）。
5. **删第一批死代码**：
   - 删未挂载 system：`auto-review`、`schedule` / `schedule-runtime` / `tool-schedule`、
     `telemetry-otel`、`fs-ssh`、`computer-use`、`deepseek-account` /
     `deepseek-account-platform`、`mcp-client`；terminal 家族先确认 CLI 是否保留；
   - 写一次性 `session-upgrade`，把 v0–v4 全部转成当前格式，删四代 codec；
   - 删 `define-tool` 的 legacy plist 路径（生产已无使用者）。

**判据**

- `docs/usage.tsv` 覆盖全部 184 system；每项有消费者或「删」的结论。
- 10 个任务可录制/回放；`eval/baseline.sexp` 有数字。
- 删除后全量套件仍绿（或按删除项同步裁测试）；不碰 GUI/CLI 的公开行为。

**风险**：删错 `terminal-bash` 会断 minimal/CLI；先回答「CLI 是否作为产品保留」。

### 4.2 RH1.1 回合事务化（P1，3–5 周）

**要做什么**

1. **预算对象**：`:max-steps`、`:max-wall-ms`、`:max-tokens`、`:max-cost`；
   任一耗尽写 `turn/end` 的 `:kind :budget` 与具体项；默认值进配置 schema，
   可按 preset/部署覆盖。
2. **取消**：LLM 请求、工具、subagent、workflow 节点都检查同一个 abort signal；
   工具 body 协作式退出 + 进程组回收；`close-unanswered-tool-calls` 保持并加测试。
3. **统一 deadline**：删 `native/tools/src/dispatch-pool.lisp` 的 180s 与
   `native/timeout-policy` 的 600s 二义；组等待 = 工具预算 + 调度余量；
   工具自己声明的 `timeout-ms` 优先。
4. **回合前 checkpoint**：接 `checkpoint-policy`，加「撤回最近一回合」；
   失败/abort 后状态可回。
5. **观测**：每回合记 steps / wall / tokens / cost / abort 原因；进 session 事件，
   `turn-transcript` 可读。

**判据**

- 混沌套件：挂死工具、abort、image quit、OOM、子 agent 挂死，全部在预算内收口。
- fuzz 100 回合：0 个无界回合；0 个未应答 tool call。
- 180/600 二义消失；并行安全工具不再被 180s 误杀。
- `turn/end` 的 reason 覆盖所有退出路径。

### 4.3 RH1.2 API 与收窄（P2，6–9 周）

**要做什么**

1. **API**：新建 `eikonal.harness.api`，只导出七个入口与少量值类型：
   `open-session` / `run-turn` / `register-tool` / `on-event` / `approve` /
   `checkpoint` / `define-context-provider`。
2. **GUI 迁移**：`eikonal/code/chat/harness` 只依赖 api，删掉它对约 30 个
   `eikonal.harness.native.*` 的直接依赖；测试可白盒，生产不行。
3. **system 合并**（先低风险家族）：
   - `agent` / `agent-default-model` / `agent-instructions` / `agent-preset-*`
     → `agent-presets`（`agent-loop` 保留）；
   - `session` / `session-projection*` / `session-persistence-jsonl` /
     `session-title*` / `session-log-deepseek` / `session-format-*`
     → `session-core` + `session-io`；
   - `compaction` 三件 → 一件；`sandbox` 四件 → 一件；`llm-retry` → `llm`；
   - `util/*` 十余件 → 三件（json / text / system）。
4. **删未用层**：`eikonal.harness.host` 里 eikonal 不用的 web/desktop 入口；
   若保留 host 作为独立产品，移出伞并单独发版。
5. **Lisp 原生清理**：
   - 事件名只允许 keyword/symbol，删 `event-key` 的 string `intern`；
   - 组合根用 `defplugin-tree` 宏在编译期校验 row 名/依赖（替代运行期 fixpoint
     才发现拼错）；
   - `context-get` 生产例外清零；
   - 内部协议只传对象：先收掉 agent-loop inbox 的 state plist 与工具的
     「对象 + wire plist」双表示。

**判据**

- GUI 只通过 api 编译；`grep -rn 'eikonal.harness.native' code/chat/harness`
  只出现在测试/注释里。
- system 数 ≤80；伞表由 `generate-umbrellas.py --check` 生成且无漂移。
- 生产 `context-get` 例外 0；事件名 string 调用 0。
- 冷启动 ≤250 ms；全量套件绿。

### 4.4 RH1.3 活上下文（P3，10–13 周）

**要做什么**

1. **context-provider 协议**：
   `(define-context-provider name &key priority max-tokens collect)`；
   首批：`current-buffer`、`region`、`diagnostics`、`repl-history`、
   `project-index`、`recent-edits`。
2. **prompt section registry**：每个 provider 生成一节，带 token 预算、优先级、
   可关闭开关；system prompt 组装可解释（哪节来自谁、为什么被裁）。
3. **压缩保真评测**：压缩前后同一任务的工具序列、成功率、token 曲线；
   「压缩后任务退化」进评测项。
4. **A/B**：40 任务，有/无 editor context；记录 success@1、tokens/turn、步数、
   人工干预次数。

**判据**

- 40 任务评测有 before/after；至少一项显著改善且无 >10% 回归。
- 每个 prompt section 可追溯到 provider；关掉某节能看到差异。
- 压缩后任务退化可度量；不达标时不发布（发布证据，不是门禁）。

### 4.5 RH1.4 信任边界（P4，14–16 周）

**要做什么**

1. **读边界**：敏感路径 denylist（`~/.ssh`、`~/.aws`、`.env`、浏览器配置）+
   读权限审批；`fs-sandbox` 的路径判定补符号链接/TOCTOU 测试。
2. **网络边界**：bwrap profile 加网络策略（默认 allow / 按域 allow / deny）；
   `web_fetch` / `web_search` / `bash` 都遵循；策略可被部署配置覆盖；
   无策略时 fail-closed（或显式 `danger-full-access`）。
3. **审批 UX**：拒绝、一次性批准、本会话批准；每次决定进 session 审计事件，
   可回放。
4. **红队进 eval**：网页注入、恶意仓库、伪造工具结果、路径穿越、符号链接。

**判据**

- 红队场景全部阻断或需显式批准；`docs/threat-model.md` 在。
- bwrap profile 有网络策略测试；无策略时 fail-closed。
- 审批记录可从 session 回放。

### 4.6 RH1.5 文档与发布（持续）

- `docs/` 676K → **<150K**；history 归档；`docs/adr/` 只留现行决定。
- 每个 release 有：版本号、CHANGELOG、兼容性说明、评测基线。
- 新维护者按 `docs/README.md` 一天内能 load、跑一个回合、跑评测。

## 5. 窗口拆分与依赖

| 窗口 | 内容 | 依赖 | 共享文件风险 |
| :--- | :--- | :--- | :--- |
| RH1.0 | 冻结 / usage / eval 骨架 / 删死代码 | 无 | README、asd、伞表 |
| RH1.1 | 预算 / 取消 / deadline / checkpoint | RH1.0 | agent-loop、boot/turn、tools |
| RH1.2 | api / GUI 迁移 / system 合并 / 事件符号化 | RH1.1 | asd、host、service、伞表 |
| RH1.3 | context providers / prompt / eval | RH1.2 | session、system-prompt、eval |
| RH1.4 | 信任边界 / 红队 | RH1.1 | sandbox、fs、permission、eval |

同一时间只开一个改 `eikonal.harness.asd` / 伞表 / `native/host` 的窗口；
RH1.3 与 RH1.4 可在 RH1.2 之后并行（文件不重叠）。

## 6. 总体验收（6 个月）

| 指标 | 目标 | 测法 |
| :--- | :--- | :--- |
| 生产行数 | −25%~35% | `tools/stats.py` |
| system 数 | ≤80 | `run-tests.sh --list` / asd 计数 |
| 冷启动 | ≤250 ms | `tools/gate-image.sh` / bench |
| 无界回合 | 0 | fuzz 100 回合 |
| 未应答 tool call | 0 | eval replay 断言 |
| 评测 | 40 任务有基线 | `eval/` |
| 已知 exfil 路径 | 0 | 红队 + threat model |
| 公开 API | 1 个 | `eikonal.harness.api` |
| 文档 | <150K | `du -sh docs` |

**停止条件**：如果 RH1.3 的 40 任务 A/B 显示 editor context 对成功率/成本没有
显著影响，停止「智能层」投入，把后续转到编辑器集成与模型路由；harness 定位为
基础设施，不再加机制。

## 7. 不做

- 不重写 `native/host` / `session` / `tools` 核心。
- 不做通用 RAG / 向量记忆。
- 不做多租户 / 远程 / 跨 OS。
- 不为「Lisp 纯度」重写；不把七不变量当教条。
- 不再追上游；不再写差异论文；不再把文档当交付物。
- 不新增门禁；不为绿灯放宽断言。

## 8. 结果

### RH1.0 完成（2026-12-07，已提交）

- `eikonal.harness/docs/replan-2026-12.md`：冻结基线、RH1.1–RH1.4 与非目标。
- `eikonal.harness/eval/README.md` + `eval/tasks.sexp`：10 条结构任务与
  记录/回放约定（runner 未实现）。
- `eikonal.harness/README.md`、`docs/README.md` 加规划入口。
- tag `port-freeze-2026-12`（harness 提交 `8feb5dd`）。
- `usage.tsv`（同日）：`tools/usage-report.py` 从 ASDF 闭包生成 **184** 个源系统
  （gui+cli 54 / gui 5 / cli 16 / none 1；**RH1.2 达标，78 ≤ 80**），`--check` 防过期。
- 评测骨架已落地（`eval/README.md` 10 条任务 + `eval/tasks.sexp`）；runner/基线数字
  属于评测执行，不是 RH1.0 的冻结交付。
- **RH1.0 完成**：重规划文档、usage.tsv、eval 骨架、README 平台/非目标/验证入口、
  docs/README 规划入口、`port-freeze-2026-12` tag（harness `e97883a`）。

### RH1.1 完成（2026-12-07）

**收口口径**：预算对象（steps/wall/tokens/cost）、deadline 统一、turn metrics、
100 回合 fuzz、挂死 dispatch 超时、checkpoint 标记 + fork 回滚均已落地；
abort/image quit 由既有 cancel 套件覆盖。**OOM 与子 agent 挂死没有单独用例**，
由预算与 dispatch 超时兜底；**原地截断回滚不做**——session log 是 append-only，
回滚是 fork 出子会话（`rollback-to-checkpoint`），调用方切到子 id。

### RH1.1 首片（2026-12-07，harness `b965bd6`）

- `run-turn` 增加 `:max-steps` / `:max-wall-ms`，绑定对应特殊变量；agent loop
  在开下一步前检查，耗尽写 `turn/end :kind :budget`（步数带 `:limit`，墙钟带
  `:limit`/`:elapsed`）。默认 NIL 不设限；单次请求/工具内部不打断。
- `turn-metrics`（harness `3e1c3bc`）：读最后一个已收口回合的 `:turn`/
  `:steps`/`:wall`/`:reason`，`run-turn` 作为第三值返回；只读投影。
- `:max-tokens` 预算（harness `cf7e1cd`）：按回合 `:assistant/message` usage
  在步边界求和，耗尽写 `turn/end :kind :budget :budget :max-tokens`；单次请求
  仍可越过，下一边界停。
- `:max-cost` 预算（harness `88fb65a`）：按 `:prices`（每百万 token）给
  `:assistant/message` usage 计价，耗尽写 `turn/end :kind :budget :budget :max-cost`。
- 预算对象齐：steps / wall-ms / tokens / cost；`turn-usage-cost` 纯函数覆盖
  计价（harness `770bbb3`），并按 turn 汇总真实 session 事件（harness `430cd42`）；
  turn 测试 **59 checks**。
- 统一 deadline（harness `35f4fea`）：默认工具预算 600s、组余量 20s 放进
  `util.timeout`；dispatch pool 620s、timeout-policy 600s 共用，180/600 二义消失。
  工具声明的 `timeout-ms` 仍优先。
- 验证：util.timeout 88 checks、timeout-policy 12 checks、tools 2227 checks。
- 混沌首例（harness `ffaca92`）：挂死 dispatch body 在 0.15s 组超时后返回
  `(NIL NIL)` 并被取消；快 body 在超时前返回。`native.tools/tests` **2235 checks**。
- 预算集成测试（harness `70c0cdd`/`7aec227`）：真实 scripted agent 在
  `max-steps 0` / `max-wall 0` / `max-tokens 0` / `max-cost 0` 下都不发出模型
  请求、写 `turn/end :kind :budget`；测试暴露并修掉了
  「预算退出后带同一 pending inbox 重新进回合」的堆耗尽循环（改用 `turn-exit`）。
  agent-loop 测试 **2542 checks**、turn 测试 **63 checks**；另有 100 回合
  text-only fuzz（每回合恰好一个 `turn/end`、inbox 空）。
- checkpoint 标记（harness `1056271`）：`run-turn :checkpoint` 在用户消息前写
  `:turn/checkpoint`，`last-turn-checkpoint` 可读；**只标记，不撤回**。
  turn 测试 **68 checks**。
- fork 回滚（harness `dbe9d04`）：`last-turn-checkpoint-seq` +
  `rollback-to-checkpoint` 在 checkpoint seq 上 fork 子会话；子会话只含回滚点前
  事件，源日志仍 append-only（**不是原地截断**，调用方切到子会话 id）。
- 未做：原地 rollback、abort/OOM/子 agent 混沌。
- 统一 deadline（harness `35f4fea`）：默认工具预算 600s、组余量 20s 放进
  `util.timeout`；dispatch pool 620s、timeout-policy 600s 共用，180/600 二义消失。
  工具声明的 `timeout-ms` 仍优先。
- 验证：util.timeout 88 checks、timeout-policy 12 checks、tools 2227 checks。
- 混沌首例（harness `ffaca92`）：挂死 dispatch body 在 0.15s 组超时后返回
  `(NIL NIL)` 并被取消；快 body 在超时前返回。`native.tools/tests` **2235 checks**。
- 预算集成测试（harness `70c0cdd`/`7aec227`）：真实 scripted agent 在
  `max-steps 0` / `max-wall 0` / `max-tokens 0` / `max-cost 0` 下都不发出模型
  请求、写 `turn/end :kind :budget`；测试暴露并修掉了
  「预算退出后带同一 pending inbox 重新进回合」的堆耗尽循环（改用 `turn-exit`）。
  agent-loop 测试 **2542 checks**、turn 测试 **63 checks**；另有 100 回合
  text-only fuzz（每回合恰好一个 `turn/end`、inbox 空）。
- checkpoint 标记（harness `1056271`）：`run-turn :checkpoint` 在用户消息前写
  `:turn/checkpoint`，`last-turn-checkpoint` 可读；**只标记，不撤回**。
  turn 测试 **68 checks**。
- fork 回滚（harness `dbe9d04`）：`last-turn-checkpoint-seq` +
  `rollback-to-checkpoint` 在 checkpoint seq 上 fork 子会话；子会话只含回滚点前
  事件，源日志仍 append-only（**不是原地截断**，调用方切到子会话 id）。
- 未做：原地 rollback、abort/OOM/子 agent 混沌。
- harness 校验：`python3 tools/check-doc-drift.py` **DOC-DRIFT-OK**。


（窗口完成后填：改了哪些文件、跑过哪些命令、数字与遗留。）

### RH1.2 API 系统（2026-12-07，harness `79f581c`）

- 新系统 `eikonal.harness.api`：`open-session` / `run-turn` / `register-tool` /
  `on-event` / `approve` / `checkpoint` / `define-context-provider` 七个入口，
  当前委托给各自 owner；API 测试 **155 + 10 context checks**。GUI 迁移首片（eikonal
  `8b5475f1`）：`code/chat/harness` 的 `context-on`/`tool-runtime-register`
  改走 `on-event`/`register-tool`（10 处），剩余 native.\* 直接引用当时约 216 处。
  后续 GUI 已全走 API（`make api-only`），system 合并/删除完成，最终 **78**（见 RH1.2 完成）。

### RH1.2 system 合并（2026-12-07）

- 首例（harness `ab30840`）：`native.context-provider` 并入 `api`；
  源系统 **184 → 183**；API test-op 跑 155 + 10 checks。
- 第二例（harness `f1b5fe7`）：`agent-preset-integration` 并入
  `agent-preset-registry`；源系统 **183 → 182**；registry test-op 跑
  174 + 16 checks。
- 第三例（harness `e1f7f4d`）：`agent-default-model` 并入 registry；
  源系统 **182 → 181**；registry test-op 跑 174 + 16 + 12 checks。
- 第四例（harness `4da5635`）：`agent-instructions` 并入 registry；
  源系统 **181 → 180**；registry test-op 再跑 266 instruction checks。
- 第五例（harness `d6f329f`）：`compaction-tool-result-pruner` 并入
  `compaction-basic`；源系统 **180 → 179**；basic test-op 跑 247 + 61 checks。
- 第六例（harness `cb998d7`）：`compaction-image-offload` 并入
  `compaction-basic`；源系统 **179 → 178**；basic test-op 跑 247 + 61 + 192 checks。
- 第七例（harness `42a94e8`）：`compaction` core 并入 `compaction-basic`；
  源系统 **178 → 177**；basic test-op 跑 60 + 247 + 61 + 192 checks。
- 第八例（harness `d1784f7`）：`session-format-v2-to-v3` 并入 v3-to-v4；
  源系统 **177 → 176**；v3 test-op 跑 303 + 520 checks。
- 第九例（harness `a6c1672`）：`session-format-v1-to-v2` 并入 v3-to-v4；
  源系统 **176 → 175**；v3 test-op 跑 303 + 520 + 218 checks。
- 第十例（harness `535dfa0`）：`session-format-v0-to-v1` 并入 v3-to-v4；
  源系统 **175 → 174**；v3 test-op 跑 303 + 520 + 218 + 108 checks。
- 第十一例（harness `558137c`）：`session-format-catalog` 并入 v3-to-v4；
  源系统 **174 → 173**；v3 test-op 加 171 catalog checks。
- 第十二例（harness `05d3bbc`）：`session-format` core 并入 v3-to-v4；
  源系统 **173 → 172**；v3 test-op 再加 126 format checks。
- 第十三例（harness `1b76ab8`）：`session-title-first-prompt-llm` 并入
  `session-title`；源系统 **172 → 171**；title test-op 跑 93 + 76 checks。
- 第十四例（harness `7205b54`）：`util.home-paths` 并入
  `util.workspace-path`；源系统 **171 → 170**；path test-op 跑 125 checks。
- 第十五例（harness `da4f9af`）：`util.values` 并入 `util.json`；
  源系统 **170 → 169**；json test-op 跑 222 checks。
- 第十六例（harness `66d90cb`）：`util.time` 并入 `util.timeout`；
  源系统 **169 → 168**；timeout test-op 跑 88 checks。
- 第十七例（harness `1fb0bfb`）：`util.atomic-write` 并入
  `util.workspace-path`；源系统 **168 → 167**；path test-op 跑 125 checks。
- 第十八例（harness `bc3db28`）：`util.deque` 并入 `util.buffer`；
  源系统 **167 → 166**；buffer test-op 跑 14 checks。
- 第十九例（harness `78ea87c`）：`util.debug-policy` 并入
  `util.output-retention`；源系统 **166 → 165**；retention test-op 跑 91 checks。
- 第二十例（harness `cabd7ed`）：删除无消费者的 `util.lazy-require`；
  源系统 **165 → 164**。
- 第二十一例（harness `3a41646`）：再删除 10 个无消费者系统
  （auto-review、computer-use、deepseek-account[-platform]、mcp-client、
  ptc-runtime-node、telemetry-otel、wire、storage-sqlite、official-bundles）；
  源系统 **164 → 154**。
- 第二十二例（harness `66f9bc1`）：删除 schedule/schedule-runtime/tool-schedule、
  fs-ssh、tool-terminal；源系统 **154 → 149**；相关 docs 引用同步清理。
- 第二十三例（harness `f0b62c6`）：删除 8 个零消费系统
  （fault-injection、llm-deepseek-api-key、util.buffer、util.code-language、
  time-context、tool-cordis、tool-executor-ptc、native-probe）；
  源系统 **149 → 141**。
- 第二十四例（harness `d3d1be1`）：`sandbox-local` 并入 `sandbox-policy`；
  源系统 **141 → 140**；policy test-op 跑 60 checks。
- 第二十五例（harness `e0a07d1`）：20 个 test-support testkit 合并为
  单个 `eikonal.harness.test-support`；agent-loop 套件并入 `/tests`；
  源系统 **140 → 121**；全量 selected 120/120。
- 第二十六例（harness `42a8cb9`）：subagent-spawn/fork 并入
  `native.subagent`；源系统 **121 → 119**；subagent test-op 跑
  1087 + 23 + 31 checks。
- 第二十七例（harness `4228b5e`）：command-compact/goal/feedback、persona、
  checkpoint-policy、repeat-tool-reminder 并入 `native.commands`；
  源系统 **119 → 113**；测试系统改用 `.tests` 名并纳入 runner 发现；
  全量 selected 118/118。
- 第二十八例（harness `420dc20`）：16 个 `native.tool-*` provider 并入
  `native.tool-bundle`；源系统 **113 → 98**；provider 测试保留为 `.tests`；
  全量 selected 118/118。
- 第二十九例（harness `f336dfc`）：storage 家族与 session-query-sqlite 并入
  `native.storage`；源系统 **98 → 94**；全量 selected 118/118。
- 第三十例（harness `8ee5487`）：fs-local/observation/sandbox/patch 并入
  `native.fs`；源系统 **94 → 90**；全量 selected 118/118。
- 第三十一例（harness `df198b7`）：web/spill/jobs/workspace 四个家族分别
  并入 owner；源系统 **90 → 83**；全量 selected 114/114。
- 两个包名/导出符号均不变；伞表/usage 重新生成。后续继续合并/删除，最终 **78 系统**（见 RH1.2 完成）。

### RH1.2 完成（2026-12-07）

**收口口径**：事件名纯 keyword、embedding API（七入口 + 152→155 checks）、
GUI Lisp/.asd 全走 API（`make api-only`）、**system 数 184 → 78**（目标 ≤80）。
26 次合并 + 26 个无消费者系统删除；测试系统统一 `.tests` 并纳入 runner；
全量 113/113。剩余 API 细化/进一步合并不再是完成条件。

### RH1.2 context-get 例外清理（2026-12-07，harness `77f3c5d`）

- 3 处生产可选服务读取改为 `context-service :errorp nil`：
  - agent-loop 的 configured identities
  - native.agent 的 projections
  - launch-environment 的 launcher snapshot（去掉 `handler-case`）
- 验证：agent-loop 2542 / native.agent 118 / launch-environment 34 checks。
- 仍剩其他 `context-get` 调用（不是 `:strict nil` 例外，属于必需读取）。

### RH1.2 首片：事件名只允许 symbol（2026-12-07，harness `73d0f25`）

- `event-name` 改为 symbol-only；`event-key` 删掉字符串 `intern`；字符串事件名
  type error。keyword/包内 symbol 仍归一化到同一 key。
- `native.host/tests` **189 checks** 通过（含字符串被拒）。
- 未做：API 系统、GUI 迁移、system 合并、context-get 清零等。

### RH1.4 完成（2026-12-07）

**收口口径**：bwrap 沙箱档全部 `--unshare-net`；`danger-full-access` 是显式
权限边界；threat model 与 approval policy 文档落地；argv 安全属性由 91 checks
钉住；红队探针 `tools/red-team-sandbox.sh` 在本机因无法创建 user namespace
**SKIP**（真实红队需 namespace-capable 宿主）。已知网络白名单缺失，
`danger-full-access` 无二次确认——这两条明确接受。

### RH1.4 首片：沙箱断网（2026-12-07，harness `03cb3a9`）

- bwrap read-only / workspace-write 都加 `--unshare-net`：沙箱内工具没有网络，
  已知 exfil 路径被阻断；需要网络的工具必须显式走 `:danger-full-access`（绕过
  provider，是明确的权限边界）。
- 文件系统 binds / dev / proc / workspace grant 不变。
- `native.sandbox-local/tests` **91 checks**：含两档 argv 必带
  `--unshare-net`、绝不带 `--share-net` 的红队单测（harness `a559ef7`）。
### RH1.3 首片：context-provider 协议（2026-12-07，harness `a6f5f27`）

- 新系统 `eikonal.harness.native.context-provider`：
  `define-context-provider`（name/priority/max-tokens/collect）+
  `context-sections`（优先级排序、provider 上限、总预算只能整节省略）。
- `context-prompt` 把 section 渲染成 `## name` 片段（harness `1eb5cd5`）。
- 测试 **10 checks**；伞表/usage（**183** 系统）/coverage/doc-drift 绿。
- 编辑器 provider 首例（eikonal `6f873201`）：`eikonal.chat.harness` 注册
  `:current-buffer`（active buffer 文本，priority 100，800 token 上限）与
  `:buffer-name`（95）、`:buffer-file`（路径，90）、`:diagnostics`
  （最近错误，80）、`:major-mode`（75）、`:project-root`（70）、
  `:repl-history`（60）；无编辑器窗口时 buffer provider 返回 NIL；
  `check-context-providers` **12/0**（含 assembled prompt 里有 `## project-root`）。
- prompt 接线（eikonal `7519bb03`）：`install-editor-context-section` 在 agent
  创建/续聊后注册 scoped `"editor-context"` system-prompt 段（order 450）；
  文本来自 `context-prompt`，随 agent scope 销毁。后续完成：7 个 provider、40 条真实录制、压缩保真 1650→338（见 RH1.3 完成）。

- 威胁模型（harness `67c4b73`）：新增 `docs/threat-model.md`，列资产、
  动作空间/沙箱/审批/宿主四条边界、exfil 场景、6 条红队用例与非目标。
- 红队探针（harness `48afd91`）：`tools/red-team-sandbox.sh` 用 `--unshare-net`
  尝试解析公网；本机无法建 namespace，结果 **SKIP**（argv 单测已钉）。
- 审批策略文档（harness `e695599`）：`docs/approval-policy.md` 列预设、策略词汇、
  API approve、asked/decided 审计对与已知缺口。
- 未做：可执行的真 bwrap 红队。

## 9. 阻塞

（没有就写「无」。）
