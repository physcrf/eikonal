# LM1：地基最后一公里

> 状态：design；2026-11-03。范围：命令契约、自省同源、document 写路径边界、
> `eikonal.api` 稳定/实验分层。**不碰应用层功能**（GIF/WebP、剪贴板贴图、LSP、
> 包 HTTP 归档等）。
>
> 这份任务书默认给**一个窗口**执行；四块可以拆给不同窗口，依赖关系见 §3。
> 完成后在文末 §7 填结果；归档规则见 [README.md](README.md)。

## 0. 目标

0.3.0 之后，eikonal 的编辑器内核（document/typeset/mode/command/session/package）
已经可用来写应用，但“平台地基”还差四根桩：

1. **命令元数据只有一张 14 条的白名单**，不在命令定义上；加一条可调用命令要改
   `platform.lisp`，`describe`/帮助/agent 三边靠这张表对齐。
2. **自省同源只钉了 10 条命令**；`platform-*` 与 `help-*` 的字段一致性没有覆盖
   模式、缓冲区、选区、节点与全部用户命令。
3. **document 写路径还有豁免**：`standard-buffer` 引导填充 1 处、聊天转录重建 4 处；
   软换行仍是 Cluffer 行粒度；直接编辑/跨缓冲区编辑仍可能绕开 document 事务；
   公式 K1d / K1c-2b 第 2 步未收口。
4. **`eikonal.api` 没有稳定/实验分层**：439 个导出里约 155 个本地无外部引用，
   第三方包无法判断哪些可以依赖。

### 0.1 完成定义（DoD）

四块都满足才算“地基打完”：

- [ ] 每条用户命令的 `:safety` / `:approval` / `:undo-group` / `:agent-callable`
      来自**一个**可注册的来源；`platform-commands`、`C-h` 帮助、agent 工具读到同一份
      数据；未登记默认 fail-closed。
- [ ] `platform-*` 与 `help-*` 的同源断言覆盖**全部**用户命令 + 模式/缓冲区/选区/
      节点；agent 工具渲染只消费字段，不重新解析 help 文本。
- [ ] 所有**用户正文**写操作都在 document 事务里；保留的 raw 写只有白名单里的
      “引导填充/派生转录重建”，且每处有审计和理由；软换行与公式边界有明确裁决
      （实现或写成永久边界）。
- [ ] `eikonal.api` 明确分 `:stable` / `:experimental`，稳定面在文档里冻结；
      九个包只依赖稳定面（或有显式 experimental 标记）。
- [ ] `./dev/check-all.sh --full`、`./dev/check-package-repos.sh` 全绿；新增审计
      进 `check-all.sh`。

## 1. 现状（先看，别重做）

已经有的、这次直接复用：

| 已有 | 位置 | 说明 |
| --- | --- | --- |
| `platform-call-command` | `code/gui/clim-esa/platform-command.lisp` | 已有 agent 调用入口，走 `editor-call-command-in-frame`；白名单/条件/参数转换都在 |
| `platform-commands` / `platform-command` / `platform-where-is` | `code/gui/clim-esa/platform.lisp` | 已返回命令名/显示名/按键/来源/文档/可见性 + 策略字段 |
| `help-data` 数据层 | `code/gui/clim-esa/help-data.lisp` | `C-h` 的纯数据源；`xref-data.lisp` 已拆出 |
| 同源审计 | `dev/audits/check-platform-query.lisp` | 目前 10 条命令的显示名/按键/来源等于 help-data 直接结果 |
| 命令调用审计 | `dev/audits/check-platform-command.lisp` | 真实 frame 上的白名单/拒绝/撤销组 |
| 写路径审计 | `dev/audits/check-document-write-paths.lisp` | raw 写白名单：`standard-buffer` 1 处、`chat-commands` 4 处；adapter 三写方法 + 命令事务边界 |
| document 事务审计 | `check-annotation-authority` / `check-layout-authority` / `check-undo` | annotation/布局/undo 的权威面 |
| 包 API 边界 | `check-package-api-boundary` | 92 项；九个包 `::` 已归零 |
| 平台工具面 | `code/chat/harness/harness-platform-query.lisp`、`harness-tool-registration.lisp` | `editor-commands`/`editor-command`/`editor-where-is`/`editor-modes`/`editor-mode`/`editor-selection`/`editor-node-at-point`/`editor-document` 等 |

当前明确不做、不要顺手扩进来的：autoload 生成、包索引增量、HTTP 归档/签名、
strict out-of-order undo、LSP、完整 Info、CI。它们不是“地基”的承重墙，见 §6。

## 2. 工作包

### LM1-A 命令契约唯一源（P0，先做）

**问题**：`*platform-command-policy*` 是 `platform.lisp` 里的一张 14 条表；命令定义
本身不知道自己的安全级/审批/撤销组。结果是：

- 新命令要改核心 `platform.lisp` 才能被 agent 调用；
- `platform-command-plist` 对未登记命令统一给 `:no/:write/:ask`，看起来有字段，
  实际没有“命令作者声明”；
- 帮助、平台查询、agent 工具三边靠约定对齐，没有强制来源。

**做法**：

1. 在命令定义/注册层加元数据。优先不破坏现有 `define-user-command` 形状：
   - 给 `define-user-command` / `define-internal-command` 增加可选的
     `:safety` / `:approval` / `:undo-group` / `:agent-callable` / `:condition`；
   - 或单独提供 `register-command-metadata`，但**必须有编译期/加载期校验**；
   - 元数据按命令 symbol 存在一个可查询的表里，`platform-command-policy` 改成
     “读元数据 + 兼容旧白名单”的适配层。
2. 把现有 14 条白名单迁到命令定义（或至少迁到一个独立 registry 文件），
   `platform.lisp` 不再手写策略。
3. 未声明命令保持 fail-closed：`:agent-callable :no`、`:approval :ask`、
   `:safety :write`；`platform-commands` 仍返回它们，但明确标 `:declared nil`。
4. 包作者入口：`eikonal.api` 暴露注册函数（如果走 command macro 就不用新导出），
   并在 `extending.md` 写一条“如何让你的命令可被 agent 调用”。

**文件 ownership**：

- `code/gui/clim-esa/base/command-source.lisp`
- `code/gui/clim-esa/platform.lisp`
- `code/gui/clim-esa/platform-command.lisp`
- `code/gui/clim-esa/help-data.lisp`（只读元数据）
- `dev/audits/check-platform-command.lisp`、`check-platform-query.lisp`
- `documentation/command-layer.md`、`extending.md`

**验收**：

- [ ] `platform-command-policy` 不再包含硬编码的 14 条业务表（最多保留兼容别名）。
- [ ] 新增一个测试命令，声明 `:agent-callable :yes` 后无需改 `platform.lisp` 即可被
      `platform-call-command` 调用；未声明命令仍被拒绝。
- [ ] `M-x` 与 `platform-call-command` 进入同一个 `execute-frame-command` 路径
      （审计用 `trace`/`flet` 计数，不靠“行为相似”）。
- [ ] 撤销组：可调用命令的 `:undo-group` 与命令实际产生的 undo 记录一致。
- [ ] `check-platform-command`、`check-command-layer`、`check-platform-query` 全绿。

**风险**：`define-user-command` 是宏，改参数表会波及所有调用点。做法是先加可选参数、
默认值保持现状，再逐个迁移；迁移期允许旧 policy 表作为 fallback，但要在同一提交里
把“新声明优先、旧表只读”写进审计。

---

### LM1-B 自省同源与 schema（P1，A 之后）

**问题**：`check-platform-query` 只对 10 条命令钉了同源；模式/缓冲区/选区/节点
的字段是约定，不是契约；agent 工具渲染层可能自己拼字符串。

**做法**：

1. 把同源断言从“10 条命令”扩到：
   - 全部用户命令（显示名、按键、来源、文档、可见性）；
   - 全部注册模式（名字/类/命令表）；
   - 当前缓冲区（名字/路径/修改位/模式）；
   - selection（point/selection/mark，document position 对）；
   - node-at-point（index/offset/kind/object-kind/text 摘要）。
2. 给 `platform-*` 的 plist 定 `:schema-version`（整数，随字段增删升）；
   `harness-platform-query` 的渲染只消费字段，并在字段缺失时明确报错，不猜。
3. 把 `editor-document` 的默认摘要限制写进契约：默认只给 count/revision/modified/
   format；整棵树必须显式 `:full t`，且审计断言默认不会返回全树。
4. 去重：`help-render` 与 `platform-command-plist` 对“显示名/按键/来源”只走
   `help-data` 的函数，不各自解析命令表。

**文件 ownership**：

- `code/gui/clim-esa/help-data.lisp`、`platform.lisp`
- `code/chat/harness/harness-platform-query.lisp`、`harness-tool-registration.lisp`
- `dev/audits/check-platform-query.lisp`、`check-help.lisp`
- `documentation/help-system.md`、`documentation/command-layer.md`

**验收**：

- [ ] 新增 `check-platform-same-source`（或扩展 `check-platform-query`），对固定
      ≥ 30 个命令 + 全部模式 + 3 种缓冲区/selection/node 做逐字段相等断言。
- [ ] `:schema-version` 在 `platform-commands`/`platform-command`/`platform-selection`/
      `platform-node-at-point`/`platform-document-summary` 里都有。
- [ ] agent 工具输出字段与 help 字段同源；删除任何“从渲染文本反解析”的路径。

**风险**：字段增删会碰 agent 工具渲染和帮助审计；先加字段、后删旧字段，schema
版本单独升。

---

### LM1-C document 写路径边界收口（P2，可与 A/B 并行）

**问题**：`check-document-write-paths` 已经只允许两处 raw 写，但“非 raw 的旁路”仍
存在；软换行是 Cluffer 行粒度；公式 K1d/K1c-2b 还没收口。

**做法**：

1. **旁路盘点**：用 `rg`/审计扫所有 `document-insert`、`document-delete`、
   `document-replace`、`session-edit` 之外的写入口（包括直接改 Cluffer item 的
   命令级路径），列成表：
   - 用户正文写 → 必须进 document 事务；
   - 派生视图重建（聊天转录）→ 保留 raw + `RAW-WRITE` 注释 + undo suppressed；
   - 引导填充（standard-buffer）→ 永久例外，保留。
2. **软换行裁决**：二选一，不要悬着：
   - 实现 document position 级软换行（大工程，另立任务）；
   - 或把“软换行仍按 Cluffer 行”写成 `document-contract.md` §6 的**永久边界**，
     并加审计：依赖行粒度的命令（C-a/C-e/↑/↓/isearch）不许把它当 document 不变量。
   本任务默认选后者；只有在实现成本 ≤ 2 天且审计可覆盖时才选前者。
3. **公式边界**：
   - K1d：把 `document-object-edit` 收成“只服务缺包对象/预览/测试”，普通缓冲区里
     的公式结构编辑走节点写路径；
   - K1c-2b 第 2 步（公式子式出盒）如果仍要做，单列；否则在
     `formula-nodes.md` 写“暂缓 + 现有回退边界”。
4. 对每个保留的旁路加审计断言：不产生 undo 泄漏、不破坏 annotation、不改
   `document-revision`（或明确说明为什么改）。

**文件 ownership**：

- `code/base/standard-buffer.lisp`、`document-adapter.lisp`
- `code/gui/clim-esa/chat/chat-commands.lisp`
- `code/document/*.lisp`、`code/gui/clim-esa/document-editor.lisp`
- `documentation/document-contract.md`、`documentation/formula-nodes.md`
- `dev/audits/check-document-write-paths.lisp`、`check-undo.lisp`、
  `check-annotation-authority.lisp`、`check-layout-authority.lisp`

**验收**：

- [ ] 旁路表进审计；用户正文写 0 个未解释旁路。
- [ ] `standard-buffer` 仍只 1 处、`chat-commands` 仍 ≤ 4 处；新增处必须同步
      allowlist + 理由，ratchet 只减不增。
- [ ] 软换行有明确裁决，`document-contract.md` §6 与审计一致。
- [ ] 公式：K1d 落地或写成明确边界；K1c-2b 第 2 步有“做/不做”的结论。
- [ ] `check-document-write-paths` / `check-undo` / `check-annotation-authority` /
      `check-layout-authority` 全绿。

**风险**：每个写路径都牵 undo/annotation；一次只改一类，先加断言再改行为。
公式节点路径不要和聊天外观修复混在一起。

---

### LM1-D API 稳定/实验分层（P3，A/B 之后）

**问题**：`eikonal.api` 439 个导出，约 155 个本地无外部引用；包作者无法判断
“哪些能依赖、哪些会变”。

**做法**：

1. 先做**分类表**，不删代码：
   - `:stable`：九个包 + `extending.md` 已用的面；v13 冻结；
   - `:experimental`：typeset 盒协议、平台 provider/自省细节、为未来插件留的面；
   - `:internal`：不该从 `eikonal.api` 导出的（只从内部系统导出）。
2. 机制：新增 `eikonal.api` 的“面清单”（一个 sexp/表格，或
   `deftype`/`register-api-symbol`），不要求改每个 `defpackage`。
3. 审计：
   - 九个包不得引用 `:experimental`（除非清单里显式声明）；
   - 稳定面里的符号必须有文档字符串；
   - 导出表与分类表必须一一对应（新增/删除都红）。
4. 文档：`api-stability.md` 写“稳定面的冻结规则 + 升版流程”；`extending.md`
   只列稳定面；`package-index.md` 不动。

**文件 ownership**：

- `code/api/packages.lisp`、`code/api/*.lisp`
- `documentation/api-stability.md`、`documentation/extending.md`
- `dev/audits/check-package-api-boundary.lisp`（或新 `check-api-surface.lisp`）
- 九个包的 `tests`（只加断言，不改包行为）

**验收**：

- [ ] 439 个导出全部有 `:stable` / `:experimental` / `:internal` 分类，0 个未分类。
- [ ] 九个包只依赖 stable（或有显式 experimental 声明）；审计可复现。
- [ ] `api-stability.md` 写清稳定面的兼容承诺与升版条件。
- [ ] `check-package-api-boundary` 仍绿；新增 surface 审计进 `check-all.sh`。

**风险**：分类会暴露历史 export 的混乱；不要在本任务里删符号，只分类+标注。
真正的收缩另立任务。

## 3. 顺序与窗口拆分

```
LM1-A 命令契约 ──> LM1-B 自省同源 ──> LM1-D API 分层
       │
       └──────> LM1-C document 写路径（可与 A 并行，独立文件）
```

- **A**：一个窗口，先做；B/D 都依赖它的元数据来源。
- **B**：A 完成后一个窗口；主要改审计 + harness 渲染。
- **C**：可与 A 并行；只碰 document/chat 写路径，不碰 `platform.lisp`。
- **D**：A/B 之后；只碰 `code/api` + 文档 + 包测试，不碰行为。
- 如果只能先做一个：**A**。它决定“平台”是不是只有一张白名单。

## 4. 总验收

完成四块后跑：

```sh
./dev/check-all.sh --full          # 103+ 审计
./dev/check-package-repos.sh       # 九包 + 跨仓
./dev/check-all.sh --workspace     # harness 伞（可单独安排）
python3 tools/check-doc-facts.py
python3 tools/check-file-size.py
```

新增/扩展的审计必须进 `dev/check-all.sh` 的 `run_audit` 列表，不能只做手工探针。

## 5. 非目标

本任务**不做**：

- GIF/WebP 动画、系统剪贴板贴图/拖放、缩略图重采样；
- LSP、完整 Info、包 HTTP 归档/签名/tar 包、包索引增量、autoload 生成；
- strict out-of-order undo（K3）；
- CI/GitHub Actions；
- 应用层 UI 细节（聊天列宽/行高/composer 控件、主题剩余绘制点）；
- 删除 `eikonal.api` 符号（只分类，不收缩）。

这些不是“地基”的承重墙；要做另立任务，不要混进 LM1。

## 6. 风险与回滚

- **宏改动**：`define-user-command` 波及全部命令；先加可选参数、默认旧行为，
  旧 policy 表保留一个版本作 fallback。
- **undo 回归**：document 写路径每改一类都先加审计；失败时 revert 单个文件，
  不整块回滚。
- **API 分类**：只加元数据/文档，不删导出；分类表可整体 revert。
- **依赖窗口**：A 的元数据形状一旦定下，B/D 才能并行；先写一个最小
  `register-command-metadata` 原型给 B/D 看，再铺开。

## 7. 结果

> 完成后填：改了哪些文件、跑过哪些命令、审计数字、遗留/阻塞。
