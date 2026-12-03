# 再奠基路线：语义主干与 harness 的 Lisp 化

> 归档（2026-11-12）：原文写于 2026-11-05–08，已收口；只读。当前状态见
> [../status.md](../status.md)，工作台阶段见 [2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz)。

> 状态：archived（2026-11-12）；2026-11-05 建立，2026-11-07 收口（Cut 0–4、
> 3b/3c、P0/P1/P2）。发布不属于路线图待办。
> 本文只写**目标、切断、判据与顺序**，不复制能力表。
> 能力事实仍归 [status.md](../status.md)，工作台阶段仍归 [2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz)（已降级），
> 编辑面骨架仍归 [2026-11-roadmap.md](2026-11-archive-batch5.tar.gz)。本文是跨仓（`eikonal` + `eikonal.harness`）
> 的再奠基线：不改 P0–P4，不替代 UD1，也不新增任务文件。
> 
> 数字是 2026-11-05 对当前 checkout 的静态统计，只用于说明量级；权威值以脚本输出为准。
> **2026-11-06 更新**：UD1 Stage 0–5 已收口，内容/位置两条主干与 Cut 1 的 1a/1b/1c
> 已完成；§1 的盘点保留建立时的形状，Cut 表按 2026-11-06 标注完成度。
> **2026-11-06 补**：Part B 的四份执行文档已落到 `eikonal.harness/docs/`——四桶清单与基线
> [`lisp-ification-inventory.md`](../../../eikonal.harness/docs/lisp-ification-inventory.md)、
> plist 边界 [`plist-boundary.md`](../../../eikonal.harness/docs/plist-boundary.md)、
> condition/outcome [`condition-outcome.md`](../../../eikonal.harness/docs/condition-outcome.md)、
> 插件与并发 [`plugin-lifecycle-concurrency.md`](../../../eikonal.harness/docs/plugin-lifecycle-concurrency.md)。
> 本文仍是设计与顺序的唯一真源，它们只补「怎么判定」。
> **2026-11-07 补**：六片收口后的评估与剩余顺序见 §4.6——P0 是读者安全 / 警告门禁 /
> 死代码 / 聚合测试，P1 才是「Lisp 化」剩余的三块（事件数据对象化、生产 restart、
> 语义化边界度量）。

## 0. 一句话

**eikonal 把内容、控制、验证三条语义主干收到各一套；harness 在同一条时间轴上从
“移植 dsh 的插件”转向“用 Lisp 写插件”。两者共享 capability / outcome 词汇，不共享
实现。**

## 1. 为什么现在做

> 下表是 2026-11-05 建立时的盘点；内容/位置两行已由 UD1 收口（2026-11-05），
> 保留来说明再奠基的动机。

现在的形状不是“某个模块写得不好”，而是四套表示、四条入口、两套验证同时在跑：

| 层 | 现状 | 后果 |
| :--- | :--- | :--- |
| 内容 | buffer + blocks + tree + 聊天摊平 | 每加一个消费方就多一套表示；UD1 只能先统一顶层 |
| 位置 | line/column、index/offset、message index、path | 转换函数散在 adapter/布局/聊天里，bug 落在“差一个偏移” |
| 命令 | CLIM command、`platform-call-command`、`editor-edit`、直接函数 | undo 组、审批、agent 可见性各走各的 |
| 状态 | 约 374 个 `defvar/defparameter`、259 个特殊变量名 | 测试只能靠子进程隔离；多会话/并行困难 |
| 验证 | 一百多个审计各自起进程，15–25 分钟 | 失败靠 `@@@` 文本解析，agent 拿不到结构 |
| 恢复 | `handler-case` 131 处、`restart-case` 0 处（`code/`） | 失败只能重试或重启 image |

harness 是另一条线：已有约 327k 行 Lisp（生产约 182k），但架构仍是 Cordis /
Schemastery 的 TypeScript 形状——约 814 个 condition、644 处生产 `handler-case`、
2 处 `restart-case`，插件定义仍以 plist 为中心。它现在能跑，是因为移植得忠实；下一步
要让它“更 Lisp”，靠的不是再加宏，而是换内部数据模型和插件界面。

Q1 已经把“验证”补了一半；本文接的是剩下的一半：**内容、控制、恢复**，以及 harness
的插件 SDK。

## 2. 七条宪法

1. **一棵树**：document 是唯一内容模型；buffer/Cluffer 不是第二套语义。
2. **一个位置代数**：`path + offset`；line/column 只出现在文本存储与 UI 边界。
3. **一条写路径**：所有编辑进事务，没有旁路。
4. **一条命令路径**：键盘、脚本、agent 都走 `execute-command`；CLIM 只是 UI adapter。
5. **一个结果协议**：成功给值，失败给 `condition + restarts`，不抛字符串。
6. **一个 API 清单**：`eikonal.api` 从 manifest 生成，不手维护。
7. **一套验证模型**：contract → audit → mutation seed；门禁输出是数据。

工程宪法：**每次切断必须删掉旧路径**，不允许“新旧并存、以后再删”。

## 3. Part A：eikonal 的语义主干

### 3.1 要删的东西

| 删除对象 | 现状 | 替换 |
| :--- | :--- | :--- |
| `document-adapter.lisp` 的投影层 | 约 575 行；255 处 Cluffer 引用 / 34 个文件 | 树直接拥有 text-run；Cluffer 整体删除（DS1 P4，2026-11-10） |
| `markdown-document` 的 `blocks` + `source` | `eikonal.markdown/markdown-nodes.lisp`，两份真相 | 节点树 + raw span codec |
| 聊天摊平 + painter 反推块 | `message-node-session.lisp` + `chat-presentation.lisp` | block 节点直接投影 |
| 可编辑 line view 回退 | `C-x C-v` / `Esc` / `C-c C-r` 的旧路径 | 只读源码视图；编辑只走 tree surface |
| `platform-call-command` 的 frame 伪造 | 4 处入口 | 一个 `execute-command` |
| 手写 `eikonal.api` 导出表 | 已生成（2026-11-07，当时 495 个；C1b 后 332）：`code/api/api-manifest.sexp` → `packages.lisp` 的 `:export` | 从 `api-manifest.sexp` 生成 |
| 每个审计一个进程 | 一百多个进程，15–25 分钟 | 分组 runner / fork 实验 + 结构化报告 |

不是“这些代码不好”，而是它们各自代表一套旧语义。留着它们，新语义永远只能算“另一种选择”。

### 3.2 Cut 0–5

| Cut | 目标 | 关键动作 | 出口判据 | 删除预算 | 窗口 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **0** | 测绘与冻结 | 写路径、位置转换、命令入口、注册表、API 清单各一张表；每个核心文件归属到 cut | 每张表有数字和 owner；删除清单确定 | 0 | 1–2 |
| **1** | 一棵树 | 1a path position ✅；1b tree-only Markdown + raw span ✅；1c 聊天 block ✅；1d line view 只读 ✅（2026-11-06 W2） | UD1 G1 往返逐字节、G2 无双真相 ✅；路径属性测试 ✅；聊天不再反推块 ✅ | ≥ 2000 行（1a–1c 已交付） | 12–18 |
| **2** | 一条命令路径（已收口，W3） | `command-outcome` + `execute-command` 包住现有命令；5 条 restart；CLIM adapter 接同一执行器 | 键盘/agent/脚本同一条路径；5 条失败可恢复；`check-restarts` | 删 frame 伪造与重复包装 | 8–12 |
| **3** | 一套验证/API | 3a ✅（2026-11-06）；3b ✅ / 3c ✅（2026-11-07） | scoped gate < 5 分钟；核心不变量 100% 有审计；API 0 手维护 | 删手写 export/文本解析 | 6–10 |
| **4** | 会话模型（✅ 2026-11-07） | 聊天 = 追加事件日志 + document 投影；流式追加、周期提交 | replay/undo/search/export 同一模型；延迟不回退 | 删摊平与反推 | 8–12 |
| **5** | 收尾（指标全绿 2026-11-07） | 删死代码、性能预算、文档 | 指标全绿 | 继续删 | 3–5 |

总计约 38–59 个窗口。最小集是 **Cut 0 + 1a/1b + Cut 2 的 outcome 部分 + Cut 3a**，约 20–25 个窗口。

### 3.3 Cut 1 的顺序

1. **1a 位置协议**：`document-position` 从 `(index . offset)` 变成 `(path . offset)`；先合成块测试，不碰 Markdown。属性测试：插入/删除/undo 后位置映射的五条不变量。
2. **1b Markdown 树**：parser 为每个 block 产出 `source-span` + `raw`；未编辑节点直接输出 raw；删除 `markdown-document` 的 `blocks` + `source`。判据是 parse→serialize 逐字节相同，编辑一个单元格只改该单元格字节。
3. **1c 聊天 block**：message-node 直接产 block，painter 不再按 `:table-row` / `:code-block` 反推；折叠/选择/光标仍用路径。
4. **1d line view 只读**：tree surface 覆盖 IME、分窗、搜索、kill ring 后，把 line view 降级为只读诊断；编辑只留一条路径。

**不要在同一窗口同时动 position、Markdown parser 和 layout**。1a 和 1b 分开，1b 和 1c 可以并行（文件所有权不同）。

### 3.4 Cut 2 只做“结果协议”，不做命令对象重写

354 条命令全部对象化是浪费。保留 CLIM 的 `define-command`，在它外面加一层：

```lisp
(execute-command command args) → command-outcome
command-outcome = (:ok value) | (:cancelled) | (:failed condition restarts)
```

- 现有命令体不变，返回值包成 outcome；
- 失败时 `handler-bind` 收集 `restart-case` 的恢复项，映射成迷你缓冲选项和 agent 的 `:recoveries`；
- 只对 5 条路径加 restart：保存冲突、只读、坏页面、包加载失败、autosave 恢复；
- CLIM 命令循环、`platform-call-command`、测试入口都改调 `execute-command`，删掉 frame 伪造。

这一步拿到 80% 的“Lisp 条件系统”收益，不用重写 354 条命令。

### 3.5 Cut 3 把门禁变成数据

Cut 3 分三小步：**3a 门禁数据**（contract map / `--changed` / `gate-report.sexp`）、
**3b 审计 runner**（`defaudit` / 分组或 fork）、**3c API 生成**（`api-manifest.sexp`）。

- `dev/audits/manifest.sexp`：先只映射 10 条承重不变量，不追求上百个审计全覆盖；
- `--changed`：`git diff` → 系统 → 审计；映射不确定就回落到 `--full`；
- `gate-report.sexp`：每个审计的 `:name/:exit/:duration/:checks/:failures`；
- `defaudit`：新审计用宏写，旧审计保留 shell 入口，逐步迁移；
- **fork 实验**：加载一次，`sb-posix:fork` 每个审计一个子进程，拿 copy-on-write 隔离。如果 CLIM/线程 fork 不安全，就退回“按子系统分组，一组一个进程”。
  2026-11-10 先试了更保守的「预加载 core + `--core` 启动」：收益只有 \~8s/全量，
  且 SDL2 的 C 侧状态不能跨 `save-lisp-and-die` 复用（开窗口的审计 memory fault），
  已回退；fork 仍未验证。

**3a 第一片已落地（2026-11-06）**：`dev/audits/manifest.sexp` 映射 10 条承重审计
（其余自动算未映射），`dev/check-all.sh --changed` 按 `git diff` 选审计、
未映射回落 `--full`，每次门禁写 `dev/gate-report.sexp`（\`name/exit/duration/checks/
failures`）；`check-audit-contract\` 保证 README / groups / manifest 与门禁注册表一致。实测：只改文档
10s / 0 审计，`code/document/` 4 条 26s，回落全量 124 个 9m38s（2026-11-06，热缓存）。
3c（生成 API）已落地（2026-11-07）：`code/api/api-manifest.sexp` 成为导出面的唯一手写来源，
`tools/api-manifest.py --write` 重写 `packages.lisp` 的 `:export`，结构门禁跑 `--check`，
`check-api-surface` 在加载镜像里再对一次 manifest ↔ 导出 ↔ 分层表（30 项）。
3b（分组 runner）同一天落地：`dev/grouped-audits.lisp` 在一个镜像里顺序执行组成员
（`sb-ext:exit` / `uiop:quit` 换成组内 throw），成员表 `dev/audits/groups.sexp` 人工策展，
`--full` 默认打开（`--no-grouped` 关）；组的每项结果照样进 `dev/gate-report.sexp`。
实测 16 个 document 审计 33s（单跑 60–70s），门禁 22 个选中审计 1m32s 全绿。

### 3.6 Cut 4 会话

> **第一片（2026-11-07）**：`code/chat/event-log.lisp` 把消息搬进追加日志
> （`CHAT-APPEND` → `:message` 事件，序号连续）；消息链成为 `CHAT-LOG-PROJECT`
> 的结果，整链替换（落盘恢复、探针清空）时从新链重建，不是第二份真相。
> **第二片（同日）**：流式分片也进日志——`:reasoning-delta` / `:answer-delta` /
> `:reasoning-end` / `:answer-end`，实时正文改为日志的投影缓存，两个 `%LIVE-*`
> 槽与两把锁删掉；审计 `check-chat-log` 24 项（含 8 线程 × 50 条并发压测）。
> 工具调用 / 审批 / document-edit 仍走原路径，是后续切片。
> 
> **收口判断（2026-11-07）**：聊天层里工具结果、审批卡片本来就以 `:message` 事件
> 进入会话（`chat-message` 的 `:kind` 区分），所以日志已经覆盖它们；`document-edit`
> 不是聊天事件，归 document 事务层。消息链、实时正文、落盘恢复都从同一条日志投影，
> replay/search/export 读的是同一份投影 —— 本 Cut 的「同一模型」判据成立。

聊天是 AI-first 编辑器的主动面，现在却有自己的 message/turn/store/stream 模型。目标是：

```text
事件日志（user/assistant-delta/tool-call/approval/document-edit）
        ↓ 投影
conversation document（message/block 节点）
        ↓
chat pane（只读/可编辑 view）
```

流式追加写事件，按 50–60ms 合并成 document 事务；撤销、搜索、导出、回放都走同一套。

## 4. Part B：harness 的 Lisp 化

### 4.1 四个“从 plist 到对象”的切换

**工具**：`define-tool` 从函数变宏，生成 `tool` / `args` 类、`execute-tool` 方法、从 slot
生成的 JSON Schema 投影。

```lisp
(define-tool web-fetch
  (:plugin web :safety :read :approval :never)
  ((url string :required t)
   (max-bytes (integer 1 10000000) :default 1000000))
  (let ((body (http-get url :max-bytes max-bytes)))
    (make-instance 'fetch-value :url url :body body)))
```

**事件**：`define-event` 生成事件类、`encode-event` / `decode-event`、`handle-event` 泛型。
session log 内部是对象，回放按类分派；未知事件仍可落 raw plist 做前向兼容。

**消息**：`user-message` / `assistant-message` / `tool-result-message` 做成类，
`encode-message` / `decode-message` 是泛型；provider 只负责自己的 JSON。

**配置**：`defconfig` 生成配置类、默认值、`validate-config`；内部读 Lisp 形式，JSON 只在
host/UI 边界做 codec。**2026-11-07 已部分落地**：`settings` 的 `defconfig` 从槽表生成
类 / 谓词 / 构造器（`:key`、`:default`），`bash-local-config`、`selection-config`、
`agent-loop-settings`、`subagent-config`、`terminal-bash-config` 五个跨模块视图，以及 settings 内部的
`settings-hooks`、`provider-config` 已迁移；`bash-local`、`agent-loop`、`agent-default-model`、`terminal-bash`、settings
内部的 `provider-config` 与 `subagent-config` 已从同一槽表生成 `+config-schema+`
（`:type` / `:schema-default` / `:min` / `:max` / `:step` / `:required`，
`:schema` 表达式处理 array-of-object，`:schema :none` 排除视图专用槽），
`validate-config` 仍在 schemastery 的文档/校验边界执行。

### 4.2 插件生命周期：Cordis → ASDF + scope

保留 `context` / `service` 这两个概念——它们本来就是 CLOS 对象。删掉的是 **fiber /
epoch / proxy / 事件循环模拟**。删掉之后的替代（线程归属、scope 的 disposer 逆序、协作式
取消）见 harness 仓
[`plugin-lifecycle-concurrency.md`](../../../eikonal.harness/docs/plugin-lifecycle-concurrency.md)：

- `plugin` 类 + `activate` / `deactivate` 泛型；
- `with-plugin-scope` 收集 disposer，逆序跑；
- `:requires` 拓扑排序，缺依赖在 activate 前报错；
- `defplugin` / `defservice` 语法不变，展开目标换成 `plugin` 类 + scope；
- 热重载只对叶子插件；核心插件仍然“改完重启”。

ASDF 是天然的插件加载器：插件就是一个 system，`asdf:load-system` + `activate`；
卸载不靠 ASDF，靠 scope 的 disposer + `remove-method`。

### 4.3 已移植代码的四桶

> 已落地：168 个系统分成 KEEP 65 / WRAP 103 / RETIRE 0（2026-11-07 删除上游已移除的
> `web-search-exa` / `web-search-perplexity`、3 个未接线系统、插件市场 7 系统、
> 外部客户端 6 系统、`skill-badge` / `llm-deepseek-account`、experimental 整组
> 17 系统，以及最后的 `lsp/*` 与 `subagent-acp/codex`）；30 个待核已复核清零
> （2026-11-06，0 个装挂），RETIRE 冻结预算与依赖检查已进脚本，删除记录见
> [`retire-candidates.md`](../../../eikonal.harness/docs/retire-candidates.md)。真源是
> `eikonal.harness/tools/lisp-ification-buckets.sexp`，由
> [`lisp-ification-inventory.md`](../../../eikonal.harness/docs/lisp-ification-inventory.md) 解释；
> 六片与删除批次完成后的指标与剩余热点见
> [`lispification-status.md`](../../../eikonal.harness/docs/lispification-status.md)。

| 类别 | 典型模块 | 处理 |
| :--- | :--- | :--- |
| **Keep** | `llm/*`、`fs/*`、`sandbox/*`、`mcp/*`、`ptc-runtime/*`、`sdk/*` 的 wire 层 | 能力实现，保留；只在边界加 codec |
| **Wrap** | `cordis`、`core/tools`、`core/session`、`core/agent-loop`、`boot` | 保留公共 API，内部逐步换 Lisp 协议 |
| **Rewrite** | `define-tool`、`define-plugin`、`define-event`、`defconfig`、condition/restart | 插件 SDK，必须 Lisp 原生 |
| **Retire** | 未使用的 `experimental/*`、`host/apps/acp` 桩、Cordis fiber/epoch/proxy、Schemastery 内部 schema 对象、手写 condition 样板（RETIRE 已于 2026-11-07 清零，见 §4.3） | 先冻结，替代品通过测试后删 |

分类标准：**eikonal 的聊天主链路是否依赖它**、**它是不是叶子能力**、**它是不是 TS 形状的基础设施**。

### 4.4 迁移切片

> 每个切片的数值出口（`getf` / plist 字面量的棘轮）见
> [`plist-boundary.md`](../../../eikonal.harness/docs/plist-boundary.md)；切片 1 的协议、文件所有权与
> 迁移顺序见 [`tools-slice-plan.md`](../../../eikonal.harness/docs/tools-slice-plan.md)。
> 六片均已收口（2026-11-07）；下表保留为切片定义，收尾评估与剩余顺序见 §4.6。

| 切片 | 内容 | 出口 |
| :--- | :--- | :--- |
| 1. tools | `define-tool` 宏 + `tool`/`args` 类 + `execute-tool` + schema 投影；先迁 `bash` / `read_file` / `web_fetch` | 工具套件仍绿；工具体不再读 plist |
| 2. events | 5 个核心事件类 + `handle-event` + JSON codec；迁 agent loop 的 listener | 会话回放逐字节一致 |
| 3. messages | 消息类 + provider 编解码；先迁 DeepSeek | 流式事件类型化 |
| 4. agent-loop | turn/step/tool-call 类 + 泛型；事件 waterfall 降为薄适配层 | 回合状态可 `describe` |
| 5. plugins | `defplugin`/`defservice` 展开到新 scope；Cordis 降为兼容层 | 新插件 30–50 行 |
| 6. config/errors | `defconfig`；`define-harness-error` + 5 条 restart | 内部无 schema 对象；restart 条目 ≥ 5（按 clause 计） |

每个切片保留 **wire 兼容层**：`tool-runtime-execute` 仍返回 plist，session 仍写 JSONL。
805 个测试文件因此可以继续跑，内部逐步换对象。

### 4.5 测试三层

- **wire 测试**：断言 JSON/plist 字节，必须 100% 保留；这是上游兼容的 oracle。
- **behavior 测试**：断言内部行为，跟着新协议重写；保留断言意图，不保留 plist 形状。
- **legacy 测试**：跑旧 API 经过兼容层；最后一个消费者迁走就删。
- 再加一个 **protocol conformance** suite，给插件作者用。

### 4.6 收尾评估：移植完成，Lisp 化还差三块（2026-11-07）

> 六片与删除批次收口后的评估。结论：**作为移植是 A-，作为 Lisp 代码是 B**。
> 完成的是「TS 语义的 CL 实现」，不是「用 Lisp 重新设计 harness」。P0 是下一次
> 上游升级前必须付的账；P1 才是「Lisp 化」剩余的三块。证据与指标仍以
> [`lispification-status.md`](../../../eikonal.harness/docs/lispification-status.md) 为准。
> **2026-11-08 收口**：事件数据对象化、生产 restart、语义边界三块已落地，
> object-first 读者也已默认返回对象；剩下的选择（值类型、schemastery 重写、
> 另两个大文件）明确不做，见该文 §9 与
> `archive/2026-11-LP1-deep-lispification.md`（在 [2026-11-archive-batch2.tar.gz](2026-11-archive-batch2.tar.gz) 内）。

**已经可以结账的**（不再列为工作项）：

- 168 个生产系统 / 16.6 万行；主伞可加载；eikonal `check-chat-harness` 65/65
  （含标准树、委派、workflow、打断、实时流）。
- tools / messages / config 的对象化、错误 code、48 个 lifecycle 类、8 个守卫、
  711 个测试文件 / 约 1.78 万 check 都是真的；`settings` 265/265。
- 每个文件头的 “Differences from the original” 是这套代码最有价值的资产，
  继续保留。

**P0：读者安全与门禁（1–2 天，先做）**

| # | 问题 | 证据 | 出口 |
| :--- | :--- | :--- | :--- |
| P0-1 | docstring 被未转义的 `"` 截断，后半段变成代码 | `core/agent/src/dispatch.lisp:141` 的 `assemble-context-for` 在 `("first turn",` 处闭合，`(documentation …)` 只剩 359 字符；`experimental/auto-review/src/classification.lisp:67` 同型。SBCL 把死代码删了才没炸 | docstring 禁止裸 `"`（用 `\"` 或 `~s`）；加 lint；5 处修好（实际扫描） |
| P0-2 | 编译警告不是门禁 | 全伞加载 12 个 WARNING（含第三方库）；项目代码至少 3 处：`%optional-service` 未定义（`experimental/tool-terminal/src/tools.lisp:397`）、`+empty-object+` 未绑定（`experimental/auto-review/src/assembly.lisp:29`）、`+default-max-instruction-bytes+` 先用后定义（`mcp/mcp-client/src/config.lisp:67`） | CI 里项目代码 `warning` → `error`；第三方警告按包白名单；或 warning 数量棘轮只降不升 |
| P0-3 | 死文件与重复定义 | `experimental/auto-review/src/review.lisp`、`schedule/tool-schedule/src/validate.lisp` 不在任何 `.asd`；前者复制了 7 个与 `classification` / `decision` 同名的函数 | 删除；`tools/` 加一条「`src/*.lisp` 必须被某个 `.asd` 引用」的检查 |
| P0-4 | 没有全量测试入口 | 334 个 `test-op`、1.78 万 check，但主伞刻意不含测试，仓库无脚本/CI 跑全量；「完成」只由 8 个静态守卫 + quickload 证明 | `run-tests.sh` 遍历所有 `/tests` system；非零退出即红 |

**P0 落地（2026-11-07）**

四项都已做成可复跑的脚本，不再靠一次性检查：

- **P0-1**：实际是 **5 处**，不是 3 处。除 `dispatch.lisp` 与
  `classification.lisp` 外，`schedule/schedule/src/cron.lisp` 的
  `parse-cron-expression`、`experimental/tool-session-query/src/input.lisp` 的
  `parse-iso-timestamp`、`jobs/jobs-local/src/index.lisp` 的 `next-job-id` 也在
  docstring 里写了裸 `"`（形态相同：`"…"`、`("-", "")`）。`review.lisp` 里那份
  复制品随死文件一起删除。新增 `tools/check-docstrings.py`（静态门禁已删，见 [lispification-status.md §11](../../../eikonal.harness/docs/lispification-status.md#L11)）：
  不按正则数引号，而是找「函数体最后一个 form 之前出现字符串字面量或裸符号」——
  截断后漏进代码的正是这些；已接入阶段守卫。
- **P0-2**：修掉 `%optional-service`（tool-terminal 补本地定义并显式依赖
  `cordis`）、`+empty-object+`（auto-review 从 `util.json` 导入）、
  `+default-max-instruction-bytes+`（移到先加载的 `config.lisp`）。新增
  [`tools/check-warnings.lisp`](../../../eikonal.harness/tools/check-warnings.lisp)
  - `check-warnings.sh`：从空缓存构建两把伞，按 `*compile-file-truename*`
  归因；项目 `WARNING` 为 0 才通过，第三方按目录白名单忽略。项目
  `style-warning` 不单独判死，而是由
  `tools/warning-budget.sexp`（静态门禁已删）
  做只降不升的棘轮（本次清缓存基线 27）。清缓存实测：project=0、third-party=20。
- **P0-3**：`check-asd-coverage.py` 发现的不止两个：除 `review.lisp`、
  `tool-schedule/src/validate.lisp` 外，同目录的 `schema.lisp`、`tools.lisp`
  也早已被 `wire`/`runtime`/`host-tools` 取代、不再是任何 `.asd` 的 component。
  四个文件共 716 行删除；新检查要求每个 `src/*.lisp` 都是某个 `.asd` 的
  `(:file ...)`，已接入阶段守卫。
- **P0-4**：新增 [`run-tests.sh`](../../../eikonal.harness/run-tests.sh) +
  [`tools/run-tests.lisp`](../../../eikonal.harness/tools/run-tests.lisp)。枚举本
  checkout 下全部 167 个 `/tests` system，逐个 `asdf:test-system`；一个失败
  不阻塞其余，最后打印 `TESTS-SUMMARY` 并以非零退出。支持按名字过滤与
  `--list`。实测 **167/167**；`fs-sandbox` 需要可写 `HOME`，本沙箱用
  `HOME=$PWD/.scratch-home` 跑（脚本头部有说明）。`tools/bootstrap.lisp` 把
  编译产物收进 checkout，CI 不再写 `~/.cache/common-lisp`。

复跑顺序：`python3 tools/check-lispification-stage.py`（10 个静态守卫）→
`./check-warnings.sh`（空缓存全伞构建）→ `./run-tests.sh`（全量套件）。

**P1：三块真正的 Lisp 化（下一段的主工作）**

1. **typed event data**。信封已 typed，`(getf (event-data event) …)` 仍有
   213 处（2026-11-07 实测：生产 50 处、含测试 211 处；
   [`lispification-status.md`](../../../eikonal.harness/docs/lispification-status.md) §4.2）。
   按事件类型生成类 + `encode-event` / `decode-event` 表，未知类型保留 raw plist
   做前向兼容。这是剩余工作里性价比最高的一块。
2. **让 restart 有生产用户**。全仓 5 条 restart（`core/tools/src/recovery.lisp`），
   生产代码 `handler-bind` 为 0，只有测试安装 handler。至少让 `web_fetch` 的
   `:retryable` 与 eikonal 的审批重问走 `handler-bind` + `invoke-restart`；
   否则这套接缝永远不会被验证。
3. **把 plist 棘轮换成语义边界**。`check-plist-boundary.py` 数的是正则 `\(getf `，
   注释也算；`%defconfig-option` 的注释自己承认是为了躲开计数，约 500 处
   `json-object-field` 是同一查找换名。改成「导出的函数签名不得出现裸 plist
   （`*-from-wire` / `*-to-wire` 除外）」，或至少排除注释并计入边界访问器。

**P1 进展（2026-11-07）**

- **typed event data**：5 个核心事件（`turn/start`、`turn/end`、`step/start`、
  `step/end`、`session/end-seed`）的生产 `(getf (event-data …))` 已归零；
  `user/message`、`system/assistant/tool-result` 与 `tool/call` 也迁到
  `user-message-event-message` / `message-event-*` / `tool-call-event-*`。
  所有 typed accessor 都带 `cons` 回退：未 decode 的 wire plist 仍能读，
  调用点因此可以逐个迁移。生产计数 50 → **4**，剩下 4 处全是 snapshot /
  image-offload 边界。另给 10 个次级事件类型立了类与 accessor
  （`session/title`、`working-directory/change`、`sandbox/mode`、`todo/write`、
  `request/header`、`approval/policy`、`agent/inbox/spliced`、
  `agent-preset/selected`、`delivery-accepted`、`subagent/model-selection-policy`）。
  回放逐字节一致仍由 `core/session` 的 decode→encode 测试钉住（套件 1365 checks）。
  `tools/check-event-data.py` 把「生产不得新增 `(getf (event-data …))`」做成守卫，
  只允许三个边界文件共 4 处，已接入阶段守卫。
- **生产 restart**：registry 的 recovery policy 现在是真正的 `handler-bind`
  挂在 `tool-call-failed` 上（`core/tools/src/index.lisp`），`web_fetch` 的
  `:retryable` 经它走 `retry-tool-call`。`check-restarts.py` 新增一条：至少
  一个生产 `handler-bind` 挂 `tool-call-failed` / `tool-approval-refused`；
  当前 harness 1 处。eikonal 侧也接了：`harness-interaction.lisp` 的
  `call-with-approval-retry` 在 `tool-approval-refused` 为 `:unavailable` 时调用
  `retry-approval`（`:rejected`/`:cancelled` 不重问）；`check-restarts.py` 同时
  检查 harness 与 eikonal 两仓的生产 handler。
- **语义边界**：`check-plist-boundary.py` 现在先剥注释/字符串再计数，并把
  `json-object-field` 作为第三条棘轮计入预算；`plist-boundary.budget` 已按新
  口径重设。**导出签名检查已落地（2026-11-07）**：
  `tools/check-exported-signatures.py`（静态门禁已删）
  自带小型读取器，按 `in-package` 跟踪包，扫 **2742 个导出 defun/defmacro**；
  裸 `plist` 参数只允许出现在具名 wire 编解码器里，其余进
  `exported-signatures.allow`（当前 3 条，只降不升，stale 也红），已并入阶段守卫。
  P1 三项至此全部收口。

**P2：战略性，等 P1 之后**

- **上游策略**：**冻结逐行移植，按 eikonal 模型重写更新（2026-11-08 修订）**——
  Lisp 树是唯一真源，`dsh-0.2.2-alpha.2-351` 是最后一个被逐行移植的版本；上游
  更新只提取语义、按本仓模型重写，wire 兼容仍由测试钉住。
  决策、保留项与「该不该跟」的判据见 harness
  [`docs/upstream-strategy.md`](../../../eikonal.harness/docs/upstream-strategy.md)；
  drift checklist 标记为冻结历史。
- **包 API 收口**：**已测量并定规则（2026-11-07）**——168 包 6,025 个导出里，
  生产跨包内部引用只有 **1 处**（有意的属性键）；测试 126 处走棘轮（只降不升）。
  据此不做 `-internal` 包拆分。规则与数字见 harness
  [`docs/package-api.md`](../../../eikonal.harness/docs/package-api.md)；守卫
  `tools/check-package-internals.py` 已进阶段守卫，`cordis` 的
  `events-dispatch` 顺势导出（9 个调用点改单冒号）。
- **并发契约**：**已写（2026-11-07）**——harness
  [`docs/concurrency-contract.md`](../../../eikonal.harness/docs/concurrency-contract.md)
  定「单写者 / 唯一同步表 / 叶子锁 / 快照读」与不支持项；eikonal 的
  `check-chat-log` 有 8 线程 × 50 条并发压测（消息不丢、日志序号连续），
  落盘脏标记也补了锁。harness 侧注册表压力测试与「持锁不回调」的静态检查列为后续。

**顺序与判据**

| 阶段 | 内容 | 出口 |
| :--- | :--- | :--- |
| P0（1–2 天） | 上述 4 项 | 项目代码 0 warning；`run-tests.sh` 全绿；死文件清零 |
| P1 | 事件数据对象化 | 5 个核心事件的 `(getf (event-data …))` 为 0；回放逐字节一致 |
| P1 | 生产 restart | 至少 1 条 restart 有生产 handler，且 eikonal 审计覆盖 |
| P1 | 语义边界 | 新检查只降不升；`json-object-field` 计入 |
| P2 | 上游 / 包 / 并发 | 各自单独立项，不阻塞 P0 / P1 |

## 5. Part C：跨仓边界

### 5.1 capability manifest

运行时契约已经写好，但它仍是“文档 + 两处实现”。做一份 `capabilities.sexp`：

```lisp
(:capability :editor-edit
 :kind :tool
 :safety :write
 :approval :never
 :undo-group t
 :agent-callable :yes
 :result (:status (:ok :failed :cancelled) :code :message :recoveries))
```

eikonal 的 `check-command-contract` 和 harness 的工具注册都对着它断言；加一个跨仓审计
`check-capability-parity`，同一个能力在两边名字、参数、safety、approval 必须一致。
错误码也进同一份 manifest。

### 5.2 outcome / recovery

harness 的 tool result 与 eikonal 的 command outcome 用同一个形状（condition → code、
> restart → recovery 的投影表见 harness 仓
> [`condition-outcome.md`](../../../eikonal.harness/docs/condition-outcome.md)）：

```text
(:status :ok | :failed | :cancelled
 :value ...
 :code "…"
 :message "…"
 :recoveries ((:name :retry :label "…") …)
 :undo-group t/nil)
```

判断标准：**需要跨 turn 存活的用 policy（`llm-retry`），需要人/agent 当场选的用 restart。**
不要把 durable retry 改成 restart。

### 5.3 代码边界

- 两个仓库不合并：harness 是 MIT，eikonal 主体 BSD、还收了 LGPL 的 text-editing/print-items；运行时假设也不同。
- 建一个很小的 `eikonal.agent-protocol` 系统，只放 capability / outcome / error-code 的 schema 与 codec。
- eikonal 继续用自己的 document/command 模型，harness 继续用自己的 session/tool 模型；**共享词汇，不共享实现。**

## 6. 顺序与依赖

| 阶段 | eikonal | harness | 出口 |
| :--- | :--- | :--- | :--- |
| 0 | Cut 0 测绘 + Cut 3a 门禁 | baseline + inventory + 四桶 | 两张表；`--changed` 可用 |
| 1 | Cut 1a/1b | tools slice | 路径位置 + 工具类型化 |
| 2 | Cut 1c/1d + Cut 2 | events/messages slice | 无双真相 + outcome/restart |
| 3 | Cut 3b/3c ✅ | plugins slice ✅ | scoped gate + 插件 SDK |
| 4 | Cut 4 ✅ / Cut 5 指标 ✅ | config/errors ✅ + 测试迁移 ✅ | 会话模型 + 删除 TS 壳 |

规则：

- 最多两个窗口并行，文件所有权必须写进各自的任务/窗口说明；
- `document-position` 同一时间只能有一个窗口改；
- 每个 Cut/切片一个 tag；期间冻结新功能，只做迁移和删除；
- eikonal 的 chat 审计在每次 harness 切片后必须全绿。

## 7. 判据

**eikonal**：1 个内容真相、1 个位置代数、1 条写路径、1 个命令执行器、1 个 outcome
协议、1 个 API 来源、1 套验证模型；scoped gate < 5 分钟，full < 15 分钟；变异 ≥ 90%。

**harness**：wire 测试 100%；内部跨模块 plist → 0；新插件 30–50 行；删除的 TS 形状代码
≥ 新增协议代码；生产 restart 条目 ≥ 5（按 clause 计：5 条分布在 2 个
`restart-case` 里，由 `check-restarts.py` 对照 `condition-outcome.md` §5 锁定），
且至少一条被生产 `handler-bind` 使用（2026-11-07 评估：当前为 0，见 §4.6）。

**跨仓**：`check-capability-parity` 全绿；同一个能力在 eikonal 与 harness 的
name/args/safety/approval 一致；错误码同源。

## 8. 不做什么

- 不重写 CLIM / SDL2 / typeset；它们是资产。
- 不做全量 context 化：先拿 registry reset + thread-local transaction 的 80% 收益。
- 不做 354 条命令的对象化重写：先加 outcome 协议。
- 不做 lisp-mode / REPL / LSP：人不写代码，这些不是根基。
- 不做 MOP 全面改造；`define-tool` / `define-event` 生成类时按需用一点。
- 不做 image dump。
- 不合并 eikonal 与 harness 仓库。
- harness 不重写全部 979 个文件；不自建通用 DI；不丢 LLM 边界的 JSON Schema；
  不用 plist 做内部模型；不假装核心插件可热卸载。
- 不做无人值守改核心、自改门禁。

## 9. 与现有文档的关系

- **工作台阶段**：[2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz) 的 P0–P4 保留作个人排序；P3 对外目标已取消，本文是横切再奠基线。
- **编辑面**：[2026-11-roadmap.md](2026-11-archive-batch5.tar.gz) 的不变量不变；Cut 1 的 1a/1b/1c 已由
  [UD1](2026-11-UD1-unified-document.md) 完成（2026-11-05），1d（line view 只读）已完成（2026-11-06 W2）；Cut 5 的指标已全绿（2026-11-07：`--full` 127/127、harness 167/167），发布另定。
- **任务**：[UD1](2026-11-UD1-unified-document.md)、[WB1](2026-11-archive-batch5.tar.gz) 均已
  收口；本文不替代它们，只定顺序与判据。
- **状态**：[status.md](../status.md) 仍是唯一事实源；本文不复制能力表。
- **验证基线**：[Q1](2026-11-archive-batch3.tar.gz) 已完成；Cut 3 是它的下一增量。
- **harness 边界**：[platform-contract.md](../../../eikonal.harness/docs/platform-contract.md) 是词汇表；
  [RESTARTS-AND-TYPED-BOUNDARIES.md](../../../eikonal.harness/RESTARTS-AND-TYPED-BOUNDARIES.md) 是条件/类型化的先例；
  [upstream-drift-checklist.md](../../../eikonal.harness/docs/upstream-drift-checklist.md) 冻结为历史。

## 10. 第一两周

1. eikonal Cut 0 + Cut 3a（`--changed` + `gate-report.sexp`）。
2. harness baseline + inventory + 四桶分类。**已完成（2026-11-06）**：
   `lisp-ification-inventory.md` + `tools/lisp-ification-buckets.sexp` + 检查脚本；
   30 个 PENDING 已复核清零，RETIRE 冻结预算与 `:depends-on` 检查已生效。
3. 写目标协议（position / outcome / capability）作为短文档 + 三个会红的测试。
   短文档已落：[`plist-boundary.md`](../../../eikonal.harness/docs/plist-boundary.md)、
   [`condition-outcome.md`](../../../eikonal.harness/docs/condition-outcome.md)、
   [`plugin-lifecycle-concurrency.md`](../../../eikonal.harness/docs/plugin-lifecycle-concurrency.md)；
   会红的测试只落了 harness 侧的一部分，仍是未收口的第 3 项。
4. harness 选一个工具（`web_fetch`）做 tools slice（协议与顺序见
   [`tools-slice-plan.md`](../../../eikonal.harness/docs/tools-slice-plan.md)）；eikonal 开 Cut 1a 的
   feature flag。**进展（2026-11-07）**：
   - 切片 1 tools：M0 宏 + M1 `web_fetch` + M2 `read` + M3 `bash`；
     Stage B1 内部对象化（view / scheduler / fused signal / cancellation）、
     B2 result 管线入口对象化、B3 execution 读取路径对象化；
     `core/tools` 258 → 171 getf（预算 171/134）；B2 的入口/出口段已收口，
     B4 审计结论是入口/决策/插件 waterfall 均属允许边界，不再换 struct
     （见 `registry-objectification-plan.md` §4.2）
   - 切片 2 events：E0–E3 信封层收口（5 类 + codec + append/decode + agent 入口）
   - 切片 3 messages：**完成**——M0 协议、M1 DeepSeek 入口、M2a accessor、
     M2b 五个 `create-*` 构造器对象化、M2c stream chunk；`(getf message …)`
     在 llm/agent-loop/agent 生产代码为 0
   - 切片 4 agent-loop：P0 phase、P1 turn/step、P2 tool-call、P3 message/tool payload
   - 切片 5：**V0 清单完成**——V0 时点 212 个主 system 分为 53 plugin / 57 service /
     100 library / 2 umbrella（此后 RETIRE 清零，当前 168 个生产系统）；产物 `eikonal.harness/docs/plugins-inventory.md` +
     `tools/plugins-inventory.sexp`，计划见
     [`plugins-slice-plan.md`](../../../eikonal.harness/docs/plugins-slice-plan.md)；
     V1 协议试点完成（`plugin` 基类 + `activate`/`deactivate`；logger-console、
     skill-badge、command-feedback 三个插件已迁移）；V3 基础（scope 逆序/异常释放）
     已完成；V2 的 `:config`/`:provide`、命名检查与 `activate-plugin-class`
     ASDF 入口已落；V4 完成：**48 个 lifecycle plugin 类 / 47 个 plugin system**（V0 清单从 53 个 system 修正而来；`tool-subagent-control` 的 control 与 list-agents 两个类同属一个 system；2026-11-07 删除 exa/perplexity 后由 54/53 减为 52/51，删除 skill-badge 后减为 51/50，删除 experimental 整组后减为 50/49，删除最后 5 个 RETIRE 后减为 48/47）；
     V3 基础 scope 保持，完整 context-effect 替代按计划关闭（非必需）；
     阶段守卫 `check-lispification-stage.py`（0 函数式 defplugin + 48 类 +
     消息树无 getf message + 两个棘轮 + 错误 code / restart / config 边界审计）已可重跑
   - 切片 6 已收口（2026-11-07，计划见
     [`config-errors-slice-plan.md`](../../../eikonal.harness/docs/config-errors-slice-plan.md)）：
     C0 错误审计（`check-error-codes.py`，缺 code 0、裸字符串 2 处刻意例外）、
     C1 读取侧（settings 43 → 1 getf）与构造侧（`provider-config` /
     `settings-options` / `settings-hooks` / `resolved-config` 对象）、
     C2 十一个真实消费者（bash-local、agent-default-model、permission-presets、
     subagent、agent-loop、llm-deepseek、web-search-deepseek、standard-driver、
     minimal、minimal-driver（后删除）、turn）、
     C3 `tool-outcome` 投影并接到 `tools/outcome` 派发；棘轮已按实际值收紧；
     C1.5 `define-harness-error` 宏与注册表已落，goal（9 类）/ tool-jobs（1 类）
     试点迁移，goal 套件加一条遍历子类的运行时断言；
     切片 3 余账：goal 的 projection/fold 改走 `message-source` accessor
     （typed message 落地后原 `getf` 会炸），goal 233 checks 0/0；
     restart 口径定为按 clause 计（5 条 / 2 个 `restart-case`），
     `check-restarts.py` 已进阶段守卫；C1.6 `defconfig` 已落地并迁移 6 个配置视图
     （bash-local / selection / agent-loop / subagent + settings-hooks /
     provider-config），4 套件 100 / 12 / 2451 / 1087 checks 全绿；
     跨仓输入侧：`docs/capabilities.sexp`（21 个工具，含
     safety `:read/:write/:execute/:network` 与 approval `:deployment`）+
     导出/校验脚本已落，`check-capability-manifest.py` 接入阶段守卫；
     eikonal 侧导出 14 条 agent-callable 命令，`check-capability-parity.py`
     比较同名能力的 safety/approval（当前 overlap 0，显式报告）。
     **出口**：`check-error-codes` / `check-restarts` / `check-plist-boundary` /
     `check-config-boundary` 四个守卫全绿；settings 247、schemastery 209、
     core.tools 2183 checks 0 失败。不在本片内：由配置类反向生成 schemastery
     schema（`defconfig` 目前只生成视图/构造器），`driver-config` /
     `minimal-config` 仍是 defstruct。收口后继续：`fs/tool-fs-search` 的两个
     裸 `error` 族迁到 `define-harness-error`（`INVALID_ARGS`、
     `TOOL_FS_SEARCH_CONFIG_ERROR`），宏补 `:dynamic-code`（构造期给 code），
     `search-error` / `rg-not-found-error` 与 core/tools 的三个预置 typed
     failure 进入注册表；typed-message 守卫扩到 `boot/turn` 与
     `guard/repeat-tool-reminder` 两棵树。
