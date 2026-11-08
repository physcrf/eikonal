# DS1 — 单一存储（目标 D）：去掉 cluffer，document 成为唯一存储

> 状态：design（2026-11-08 建立，未开工）。
> 上位：[document-contract.md](../document-contract.md)（目标 A / §6 非目标）、
> [document-model.md](../document-model.md)；
> 相关：[document-contract.md](../document-contract.md) §2 写路径、
> [status.md](../status.md) §3 缺口。
> **注意**：本任务提出**重开** `document-contract.md` §6 的「不把存储换成节点（目标 B）」；
> 开工前必须先做 P0 的决策修订，否则与现行契约冲突。

## 0. 一句话

用 document 节点树做**唯一存储**：纯文本是退化 document（行级节点），
删掉 cluffer、`stealth-mixin`、adapter 的 block 拒绝与两处 raw 写白名单，
把位置、光标、事务、撤销、布局、通知收成**一条路径**。

## 1. 为什么重开这个决定

2026-11-02 的目标 A 是「document 是唯一编辑契约，Cluffer 是私有存储」，§6 把
「不把存储换成节点（目标 B）」列为非目标。当时的隐含前提是：

- cluffer 可以装下所有 Lisp 对象（包括表格/图），复杂对象有自己的子编辑面，
  光标可以轻松进入。

实际实现不是这样：

- cluffer 只装扁平 item：字符、换行、`inline-object`；
- 表格/列表/代码块是 `simple-document` 的 **block 树**；
- `document-adapter` 只接受 text / line-break / inline-object，**block 直接拒绝**
  （这就是 buffer 里放不下表格的原因）；
- 光标进表格靠 **document 的 path 位置**，不是 cluffer item / 子编辑面。

也就是说：目标 A 的**写路径**成立，但“cluffer 统一对象序列 + 光标进任意容器”从未存在。
DS1 是把这个前提摆正后的一次重新选择：**与其保留双 backend，不如让 document 成为唯一存储。**

## 2. 现状（2026-11-08 实测）

| 项 | 数字 / 事实 |
|---|---|
| `cluffer/` | **3,476 行**；`eikonal.cluffer:` 约 200 处 |
| `text-editing/` | **6,742 行**；`edit:point` 66 处、`move-cursor-to-line` 33 处 |
| `code/base/document-adapter.lisp` | 575 行；buffer→document 投影；block 拒绝 |
| `stealth-mixin/` | 76 行，MOP hack：把 `buf:buffer-mixin` 混进 `base:buffer` |
| raw 写白名单 | `standard-buffer` 引导填充 1 处、`derived-buffer` 4 处；由 `check-document-write-paths` 钉住 |
| 门禁 | 127 个审计；`check-document-write-paths`、`check-document-bypass`、`check-buffer-switch` 等 |
| 双 backend | buffer（cluffer）与 tree（`simple-document`），共用 document 协议 |

## 3. 目标架构

```text
node      := leaf | container
container := sequence<node>
position  := (container-path . offset)
cursor    := document cursor
layout    := inline | block（属性，不是类型）
caret     := atomic | editable（profile + 按 kind 覆盖）
```

必须成立的不变量：

1. **一个存储**：document 节点树；纯文本是只有 `text-run` / `line-break` 的退化 document。
2. **一个位置**：`(path . offset)`；`(line, column)` 由它派生，不再有第二套坐标。
3. **一个光标**：document cursor；`edit:point` 返回它，不再是 cluffer cursor。
4. **一个事务 / 撤销**：一次操作只多一条根撤销；不再有 cluffer 历史。
5. **一个布局入口**：`typeset-document`；软换行仍是行粒度（契约 §6 的永久边界不变）。
6. **一个通知/失效源**：document revision；analyzer/cache 只从它派生。

行级存储的设计（性能关键）：

- **不是** per-character node；每行一个 `text-line` 节点（字符串）或
  `text-run` + `line-break`，按实测选；
- 每次 revision 重建 **line-start 索引**（adapter 已有 `%buffer-line-node-starts` 的先例），
  让 `(line, column) ↔ position` 是 O(1)/O(log n)；
- 批量构建（`fill-buffer-from-stream` 一次建完），不要逐字符 append；
- 保留懒布局语义到 document。

## 4. 阶段

### P0 — 决策修订 + 基线（2–3 天）

- 写 `documentation/document-contract.md` 的修订（或 `archive/2026-11-DS1-decision.md`）：
  说明 §6 非目标为什么不再成立、D 的收益/代价、回滚条件。
- 基线基准（脚本放 `dev/bench/`，只报告不判定）：
  - 1k / 10k / 100k 行：打开、滚到末尾、中间插入、删除区间、搜索、撤销；
  - 内存与启动时间。
- 盘点：`cluffer:` / `buf:` / `edit:point` 全部调用点，按阶段归组。
- **出口**：决策修订合并；基线数字写入本文件 §5；盘点表进本文件 §6。

### P1 — `text-document` backend + conformance（2–3 周）

- 新增 `code/base/text-document.lisp`（或独立系统）：
  - 从字符串构建行级 document；序列化回文本；
  - 实现 document 协议：读、写、事务、位置、注解；
  - revision/通知；line-start 索引。
- 写 **conformance 套件**：同一组操作分别跑 cluffer backend 与 text-document，
  逐项比较（见 §6）。
- **出口**：conformance 两边全绿；基准达到或记录差距（见 §5）。

### P2 — text-editing / 光标 / 命令（2–3 周）

- 给 document cursor 实现 `text-editing` 的 `site` / `point` / `mark` /
  `insert-items` / `move-cursor-to-line`；`buffer-mixins` 的 `(c:buffer (point …))`
  改成 document 断言。
- `completion` / `isearch` / `platform` / `gui-commands` / `files`：
  不再直接读 `cluffer:line-number` / `cursor-position` / `buf:filepath`，
  改用 document position / buffer accessor。
- **出口**：应用层直接 `cluffer:` 引用 = 0（adapter/backend 除外）；
  补全、搜索、文件、平台检查全绿。

### P3 — 切换标准 buffer / 文件 I/O / 布局（2–3 周）

- `standard-buffer` / `derived-buffer` 改为 text-document：
  - `fill-buffer-from-stream` 建 document；
  - transcript 重建走 document 事务（撤销抑制），删除两处 raw 写白名单；
  - read-only / modified / file-format / lazy-layout / properties 迁到 document/session。
- 切换后跑全量 127 审计 + conformance + 基准。
- **出口**：127 审计全绿；buffer/tree 两 backend conformance 一致；
  性能门槛通过（或按 §5 的 fallback 设计处理）。

### P4 — 删库（1 周）

- 删除 `cluffer/` 系统与全部 `eikonal.cluffer:` 引用；
- 删除 `stealth-mixin/`（没有 cluffer buffer 协议就没有这个 MOP hack）；
- 删除/缩小 `document-adapter.lisp`；
- 更新 `document-contract.md` §6、`document-model.md` §2.1、`status.md`、
  相关审计与白名单。
- **出口**：`grep -r eikonal.cluffer` = 0；127 审计全绿；最终基准入档。

## 5. 性能门槛（P0 定基线，P1/P3 判定）

| 场景 | 基线 | D 的门槛 |
|---|---|---|
| 1k 行：打开 / 滚动 / 编辑 / 搜索 / 撤销 | cluffer 实测 | ≤ 1.2× 基线 |
| 10k 行：同上 | cluffer 实测 | ≤ 1.2×（p95） |
| 100k 行：打开、滚到末尾、中间插入、搜索 | cluffer 实测 | ≤ 1.5×（p95） |
| 内存（100k 行） | cluffer 实测 | ≤ 1.5× |
| 启动（加载 100k 行） | cluffer 实测 | ≤ 1.2× |

不过关时的 fallback（仍是 D，不退回 cluffer）：

1. 行级节点改成 `text-line`（一行一个字符串节点，隐式换行）；
2. 用 rope / line-vector 做内部存储，document 协议不变；
3. 懒索引 + 分块。

**不要**用 per-character node 换性能。

## 6. Conformance 矩阵（P1 起）

同一组用例，cluffer backend 与 text-document 各跑一遍，结果必须一致：

| 组 | 用例 |
|---|---|
| 文件 | 空文件、单行、无尾换行、CRLF、100k 行、只读 |
| 编辑 | 行首/行尾/中间插入；删除字符/整行/区间；split/join line |
| 光标 | 左右、行首/行尾、上下行（列保持）、跨行选择 |
| 选区 | 单行、多行、跨块（tree）、反向选择 |
| 事务 | 一次命令一条撤销；连续输入合并；redo |
| 注解 | 插入/删除后 span 平移；跨行 annotation |
| 搜索/补全 | 大小写、正则、从光标向前/后、预览 |
| 嵌套 | 表格里套列表/代码块的光标进出（tree） |

## 7. 收益 / 删除清单

- `cluffer` 3,476 行 + `stealth-mixin` 76 行（MOP hack）+ adapter 的 block 拒绝；
- 两处 raw 写白名单（`standard-buffer` / `derived-buffer`）与对应守卫；
- “两套坐标”的长期维护成本（completion/isearch/platform 的特判）；
- `document-contract` 从“一个编辑契约 + 双存储”变成“一个存储”；
- 嵌套容器天然支持，不再有“buffer 装不下表格”。

## 8. 风险与缓解

| 风险 | 缓解 |
|---|---|
| 大文本性能回退 | P0 基线 + P1/P3 门槛；fallback 到行级/rope，不退回 cluffer |
| `text-editing` 的 point 重写 | 先实现 `site` 适配层；不动 6.7k 的其余部分；必要时只换 buffer-mixins |
| 按行命令（C-a/C-e/↑/↓/isearch） | 用 document 位置 + 视觉行映射；软换行边界不破 |
| buffer 语义迁移（read-only/modified/format/properties） | 逐项建 conformance 用例，先测后切 |
| codec/raw span | 纯文本是退化 document；Markdown 源码保真仍由 codec raw span 承担 |
| 测试面大 | 分阶段跑 `--only`；P3 前不动 cluffer，可随时回滚 |
| 与现行契约冲突 | P0 先修订 §6；未修订前不开工 |

## 9. 不做

- 不做 per-character node；不做 CRDT / 协同编辑；不做跨缓冲区原子编辑；
- 不把软换行做成语义节点（行粒度是永久边界）；
- 不整体删除 `text-editing`（只换它的 cluffer backend）；
- 不做“没有 conformance、没有基准”的大爆炸切换。

## 10. 文件所有权（每阶段一个窗口）

- P0：`documentation/`、`dev/bench/`；
- P1：`code/base/text-document.lisp`（新）、`code/base/eikonal.base.asd`、
  `dev/audits/check-document-*`、conformance 测试；
- P2：`text-editing/code/buffer-mixins.lisp`、`code/base/completion*.lisp`、
  `code/gui/clim-esa/{isearch,platform,files,gui-commands}.lisp`；
- P3：`code/base/{standard-buffer,derived-buffer,document-adapter,document-session*}.lisp`、
  `code/gui/clim-esa` 的 buffer 消费点；
- P4：`cluffer/`、`stealth-mixin/`、asd、审计/文档。
- `document-position` 同一时间只允许一个窗口改（沿用 UD1 约束）。

## 11. 决策门槛

1. **G0**：§6 非目标修订合并；
2. **G1**：conformance 双 backend 一致 + 基准达标（或 fallback 方案被接受）；
3. **G2**：新 backend 上 127 审计全绿；
4. **G3**：G2 之后才允许删 cluffer。
5. G1 失败且 fallback 也失败 → 回到目标 A，记录原因；不硬推。

## 12. 结果

（待填。每阶段写：改了哪些文件、跑过哪些命令、基准数字、遗留。）
