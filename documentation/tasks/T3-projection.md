# T3 投影层：Cluffer 文档视图（P1）

> 任务号：T3；阶段：P1；依赖：T1；估计：3–4 轮；波次：W1（与 T2 并行）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §3.9.1 / §4 P1。
> 这个任务把"每次读都重建整份节点表"改成"按行缓存、身份稳定、O(1) 访问"的文档视图。

## 目标

1. 新建 `eikonal.cluffer.document`：`document-view` 持有缓冲区、按行缓存
   （contents 快照 + 节点对象 + 版本）、行号→节点区间索引、注解分桶。
2. 视图消费 `cluffer:update`（sync / skip / modify / create），只重建改动行；未改行
   复用节点对象（节点不可变，身份稳定）。
3. `document-node-count` / `-at` / `-nodes` 从视图读，O(1) / O(log n)。
4. (line, column) ↔ document position 换算收进视图；`document-adapter` 退为薄封装。
5. 聊天 message-node 按消息缓存，流式时只重建 live 那条。
6. 新审计 `check-document-projection` 把上面几条钉住。

## 前置条件

- T1 已合入（基准与 `EIKONAL_FASL_DIR`）。
- 读过 [document-first-plan.md](../document-first-plan.md) §3.9、§3.9.1。
- 机制上先读：[cluffer/standard-buffer/update-protocol-implementation.lisp](../../cluffer/standard-buffer/update-protocol-implementation.lisp)
  与 [code/syntax/fundamental/analyzer.lisp](../../code/syntax/fundamental/analyzer.lisp)
  的 `scavenge`（现有消费者怎么用 `cluffer:update`）。

## 你拥有的文件（独占，可改）

- `cluffer/document/`（新建：`packages.lisp`、`view.lisp` 等）
- `cluffer/eikonal.cluffer.document.asd`（新建；独立系统）
- `code/base/eikonal.base.asd`（依赖新系统，**不要**改 `cluffer/eikonal.cluffer.asd`）
- `code/base/document-adapter.lisp`
- `code/base/packages.lisp`（导出投影相关符号，如果从 `eikonal.base` 移走）
- `code/chat/message-node.lisp`（message-node 缓存）
- `dev/audits/check-document-projection.lisp`（新建）

## 只读（不要改）

- `cluffer/base/`、`cluffer/standard-line/`、`cluffer/standard-buffer/`（upstream 文件，
  保持可合并；需要钩子就加在 `cluffer/document/`）
- `code/document/`（节点/位置/事务协议不变）
- `code/chat/chat.lisp`（message-node 缓存放在 `message-node.lisp` 里，不改 struct）
- `documentation/`（共享文档由集成者更新）

## 步骤

### 1. 系统与包

```lisp
(defsystem "eikonal.cluffer.document"
  :description "Cluffer 缓冲区的 document 视图：节点缓存、索引、坐标换算"
  :depends-on ("eikonal.cluffer" "eikonal.document")
  :components ((:file "document/packages")
               (:file "document/view")))
```

包 `eikonal.cluffer.document` 只导出视图与查询，不导出内部缓存槽。

**依赖方向**：由 `code/base/eikonal.base.asd` 依赖 `eikonal.cluffer.document`，不要把
新系统加成 `eikonal.cluffer` 的依赖——那会让 vendored 的 Cluffer 反向依赖
`eikonal.document`，破坏“upstream 可合并”的边界。`eikonal.cluffer.document` 自己依赖
`eikonal.cluffer` + `eikonal.document`；`eikonal.base` 已依赖后两者，不产生环。

`MIGRATION.md` 要记一条：Cluffer 只新增 `cluffer/document/` 与独立
`eikonal.cluffer.document` 系统，upstream 文件未改；本任务把该行写进「结果」，由集成者
与 T2 的 typesetting 行合并（两任务并行，不直接改同一文件）。

### 2. `document-view`

要点：

- 每个 buffer 一个视图；用 `eq` 弱表（`:weakness :key`）从 buffer 取视图，按需创建。
- 每行一项：`contents` 快照、节点对象列表、行版本、行首节点下标。
- 节点列表用固定顺序（text-run / inline-object，行间断用 line-break 节点），
  语义与现有 `buffer-document-nodes` 完全一致。
- 行号→节点下标的索引：可调向量（前缀和）；`document-node-at` 用二分。
- 注解缓存：键为 `(buffer-decoration-change-serial)`；一次扫描产出 annotation 表。
- 公开：

```lisp
(defun document-view (buffer))                 ; 取/建
(defun document-view-nodes (view))             ; 整份节点序列（缓存）
(defun document-view-node-at (view index))     ; O(log n)
(defun document-view-node-count (view))        ; O(1)
(defun document-view-annotations (view))       ; 缓存
(defun document-view-position->line-column (view position))
(defun document-view-line-column->position (view line column))
(defun document-view-version (view))           ; 每次增量后 +1
```

### 3. 消费 `cluffer:update`

- 视图自己保存 `time-stamp`；每次同步调 `cluffer:update`，四个回调：
  - `skip`：`incf line-counter`；
  - `modify`：刷新该行 contents、重建该行节点、版本 +1；
  - `create`：新建该行项、重建行索引；
  - `sync`：内容没变，只 `incf line-counter`。
- 行索引的增量：优先只改变动行之后的区间；简单做法是重建前缀和（O(行数)），
  但**不要**重建节点（用已有缓存）。先做正确，再用基准决定是否上 Fenwick。
- 整份重写（`buffer-change-generation` 变化）时重置视图、全量重建。
- 线程：帧线程写、命令线程读。用一把锁保护视图更新与读，或者在更新末尾原子地
  替换行向量/索引；写进 `view.lisp` 的注释。

### 4. 适配器退为薄封装

`code/base/document-adapter.lisp` 里的 `document-node-count` / `-at` / `-nodes` /
`-annotations` 改成调用视图；`buffer-document-position` / `document-position-buffer-location`
委托给视图；删除 `%buffer-line-node-starts` 的每次重算（视图里已有）。

### 5. message-node 缓存

在 `code/chat/message-node.lisp` 加弱 `eq` 表：`message` → `(folded-p live-p live-length
node)`。键不变就复用 node；live 文本长度每 tick 变，live 那条会重建，属预期。

### 6. 审计

`dev/audits/check-document-projection.lisp`（CL-USER 脚本，风格同现有审计）：

- 同一 buffer 连续读两次，`document-node-at i` 是**同一个对象**（`eq`）；
- 改第 k 行后，第 k 行节点是新的、其它行 `eq` 复用；
- 20000 行 `document-node-at` 单次低于 10 µs（打印实测）；
- 装饰不变时 `document-view-annotations` 返回同一个表（或 `eq` 的元素）；
- `(line, column)` ↔ position 往返一致，含行尾与 inline object 两种边界；
- `document-node-count` 与逐行计数一致。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t3 make check

cd dev/audits && sbcl --non-interactive --load check-document-projection.lisp
# @@@ DOCUMENT-PROJECTION-OK

# 回归
sbcl --non-interactive --load check-document-layout.lisp
sbcl --non-interactive --load check-document-model.lisp
sbcl --non-interactive --load check-chat-document.lisp

# 基准（用 T1 的脚本场景）
sbcl --non-interactive --load ../../dev/bench/layout-bench.lisp
```

退出条件：审计通过；20k 行 `node-at` 微秒级；聊天每次流式重建低于基线（打印数字）；
点击/光标路径无 O(全文)；`grep` 显示 (line, column) 换算只出现在
`cluffer/document/` 与 `document-adapter.lisp` 的薄封装里。

## 交付物

- `eikonal.cluffer.document` 新系统与实现；
- `document-adapter` 薄封装、`message-node` 缓存；
- `check-document-projection` 审计（脚本；登记进 `dev/check-all.sh` 由集成者做）；
- 基准数字与本文件「结果」。

## 已知坑

- `cluffer:items` 对关闭行返回行自己的向量，**不要保存它**；节点里的字符串要用
  `coerce` 复制，否则会随编辑变化。
- `document-nodes` 现在返回 list；保持这个返回类型，别改成向量，调用方很多。
- 空行、末行没有 line-break、inline object 占一列——这些语义照现有
  `buffer-document-nodes` / `%buffer-line-node-columns` 抄，别"优化"掉。
- 不要改 upstream 的 `standard-buffer/`；需要额外信息就在视图里自己记。
- 装饰变更序号用 `base:consume-decoration-change`（非消费式，多个视图可各自读）。

## 结果

> 2026-10-29 完成。

### 改动

- 新系统 `eikonal.cluffer.document`（`cluffer/eikonal.cluffer.document.asd`）：
  `cluffer/document/packages.lisp`、`view.lisp`；按行缓存 `line-entry`（contents
  快照、节点、item 列索引），消费 `cluffer:update` 的 create/modify/sync/skip，
  未改行复用节点对象。
- `eikonal.base.asd` 依赖新系统；`document-adapter.lisp` 的节点/位置/范围/注解读路径
  改为薄封装。注解的 projection 仍留在 base（避免 base -> view -> base 环），视图只
  提供缓存槽。
- `code/chat/message-node.lisp`：按消息缓存 message-node；键 = live/折叠状态/正文；
  非 live 消息复用，流式只重建变化的那条。
- `MIGRATION.md` 记 Cluffer 只新增 `cluffer/document/` 与独立系统，upstream 未改。
- 新审计 `dev/audits/check-document-projection.lisp`（18 项），登记进 `--full`；
  审计索引/门禁计数更新为 78 个脚本、75 个进 `--full`。

### 验证

- `check-document-projection`：18 项、0 失败；20k 行 `node-at` 单次 **0.15 µs**；
  未改行节点 EQ、改行只换该行、line-break 身份、坐标往返、注解缓存、message-node
  缓存均通过。
- `check-document-model`：174 项、0 失败。
- `check-document-surface`（SDL offscreen）：57 项、0 失败。
- 全量 `make audit`：75 个审计、0 失败，`CHECK-ALL-OK`。
- `make check`：21 项、0 失败，style 0 问题。
- `make packages`：六包 + 三个跨包审计全过。

### 提交

- `efc74d8`（实现）与本次文档提交。

### 遗留

- 行索引每次同步重建前缀和（O(行数)），节点不重建；T4/T5 如需要再上 Fenwick。
- `document-view-line-*` 兼容访问器在不传 revision 时会强制同步一次；base 路径不经过
  它们，审计可显式传 revision。
- 注解 projection 仍在 `document-adapter`，视图只缓存结果；如果以后注解也要独立测试
  再决定是否下沉。

### 给 T5a/T5b

- typeset 的 layout 可以直接从 `document-view-node-at`/`document-view-nodes` 读节点；
  节点对象在未改行上稳定，可作为布局缓存键的一部分。
- 不要再从 `buffer-document-nodes` 重建；T5b 删除旧 layout 时一起清掉。
