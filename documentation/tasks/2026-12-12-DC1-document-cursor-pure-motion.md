# DC1 document cursor 纯层运动基底（不涉及 GUI）

> 状态：**completed（2026-12-12）**。D0–D7 全部落地；下面的 API/数字以本页
> §7 的实测为准，§2–§4 保留规划时的设计意图，供对照。
>
> 已确认口径（2026-12-12）：
> ① **paragraph 按 A** —— text-document 按空行分段、结构文档按根层 block 分段，
> 由 `document-paragraph-mode` 区分；
> ② **范围只保证 text-document** 的 `edit:line`/`move-cursor-to-line`，
> tree/结构文档的 line 语义另开窗口；word/paragraph 先用 gap 引擎。
>
> 目标：**不加载 GUI**（`eikonal.editor`）时，`eikonal.buffer:document-cursor`
> 在 `eikonal.text.editing` 协议下是一个完整、可预测、可测试的纯层光标：
> 所有单位移动、区间/apply、mark/删除都能用，位置语义只有一套，且与
> `eikonal.focus` 的 document navigable 共用同一个运动引擎。
>
> 非目标：视觉行/软换行/goal column 的屏幕语义（view 层）；mode-aware 分词
> （WB1 由模式系统提供，纯层只留可选 hook）；一次改完 GUI 命令；tree document
> 的完整编辑（先做 text-document，tree 只走同一位置引擎的可复用部分）。

---

## 0. 为什么现在做

FM2 给 `document` 加了 `eikonal.focus:navigable-*`（character/word/line/
paragraph），证明 **focus cursor** 能在纯层移动；但 **edit cursor**
（`document-cursor`）仍是半成品。2026-12-12 的纯层实测（只 quickload
`eikonal.base`，不加载 GUI）：

```
edit:move ITEM/LINE/SEMI-LINE/LINE-BOUNDARY/BUFFER-BOUNDARY   ok
edit:move BUFFER/SEMI-BUFFER/WORD/SENTENCE/PARAGRAPH          NO-APPLICABLE-METHOD
edit:delete ITEM                                             NO-APPLICABLE-METHOD
edit:delete WORD                                             NO-APPLICABLE-METHOD
edit:apply-from-cursor ITEM                                  NO-APPLICABLE-METHOD
edit:map-items ITEM                                          NO-APPLICABLE-METHOD
```

这不是“差几个单位”，而是纯层编辑协议的基底不完整：

1. **单位缺失**：`buffer` / `semi-buffer` / `word` / `sentence` / `paragraph`
   只有 GUI 方法（`word-motion.lisp`、`document-unit-motion.lisp`），纯层没有。
2. **`apply-from-cursor` 全仓没有方法**：`delete` 的 item/line 默认方法、
   `changing-case`、`commenting`、`mark-object` 都卡在
   `NO-APPLICABLE-METHOD`。
3. **两个方法分派写错**：`document-cursor-move.lisp` 的 `map-items` 和
   `compute-region-arguments` 把第二参数（unit）specialize 在
   `document-cursor` 上，方法永远不会命中。
4. **`items` 忽略 unit/direction**：`(items document-cursor t t)` 永远返回
   整篇 item 向量；`region` 没有实现。
5. **两套 cursor 运动语义**：`edit:` 的 document-cursor 和
   `eikonal.focus:text-cursor` 各自走 line/column 或 gap；FM2 的 paragraph
   是“根层 block”，GUI 的 paragraph 是“空行分段”，扁平 text-document 上前者
   不动。
6. **没有纯层探针**：`check-document-navigable` 只覆盖 focus 侧；document-cursor
   的单位矩阵没有回归。

所以 DC1 先夯基底：位置/边界/单位/区间/apply 全部在纯层完成，GUI 只是消费者。
之后的 GUI 接线（去重）单独开窗口。

---

## 1. 现状事实（2026-12-12 核对）

### 1.1 对象与文件

| 对象 | 位置 | 现状 |
| --- | --- | --- |
| `document-cursor` | `code/buffer/storage/document-cursor.lisp:42` | 只有 `document` + `position`；无 anchor/marks/goal column |
| 移动单位 | `code/buffer/storage/document-cursor-move.lisp` | item/line/semi-line/line-boundary/buffer-boundary |
| 插入/删除原语 | `code/buffer/storage/document-cursor-edit.lisp` | insert-item/newline/items、delete-item-forward/backward |
| 行/列投影 | `code/buffer/storage/text-document.lisp:220` | `text-document-line-column` / `text-document-position`；只适合 text-document |
| GUI 补齐单位 | `word-motion.lisp:138`、`document-unit-motion.lisp:100+` | word/sentence/paragraph/buffer/semi-buffer，依赖 `buffer-text`/`%buffer-point-offset` |
| focus 侧 | `code/base/document-focus-navigable.lisp` | character/word/line/paragraph，独立实现 |

### 1.2 方法表

| `edit:move` 单位 | 纯层 | GUI 加载后 | 备注 |
| --- | --- | --- | --- |
| `item` | 有 | 有 | 走 line/column 原语；行尾跳到下一行 |
| `line` / `semi-line` / `line-boundary` | 有 | 有 | 保留列；`line-boundary` 到行首/行尾 |
| `buffer-boundary` | 有 | 有 | 到文档首/尾 |
| `buffer` | **无** | 有（GUI） | 纯层 `NO-APPLICABLE-METHOD` |
| `semi-buffer` | **无** | 有（GUI） | 同上 |
| `word` | **无** | 有（GUI，WB1） | 纯层 `NO-APPLICABLE-METHOD` |
| `sentence` | **无** | 有（GUI） | 同上 |
| `paragraph` | **无** | 有（GUI，空行） | 同上 |
| `page` | **无** | 无 | 本任务不做，明确 signal |

### 1.3 区间/apply 方法

- `apply-from-cursor`：**全仓无方法**；`(delete item/line)`、`changing-case`、
  `commenting`、`mark-object` 在 document-cursor 上都不可用。
- `map-items`：方法 specialize `(function (cursor document-cursor) (unit
  document-cursor) ...)`，第二参数是 unit，永远不命中；应为 `(unit t)` 或
  按单位分派。
- `compute-region-arguments`：同样错 specialization。
- `items`：`(unit t) (direction t)` 返回整篇向量；不减 unit、不看 direction。
- `document-cursor` 没有 mark/region；mark 在 `edit:site` 上
  （`text-buffer-site`），但 `mark-object` 依赖 `apply-from-cursor`，所以也走不通。

### 1.4 focus 与 edit 的语义差

- focus `:character` = `document-gap-next/prev`（缝隙代数）；
  edit `item` = line/column 原语。两者在文本行上基本一致，但没有共享实现。
- focus `:line` = line-break 节点；edit `line` = text-document 行索引。
- focus `:paragraph` = 根层 block；edit 纯层无；GUI = 空行分段。三者语义不统一。
- focus `:word` = gap 上的词字符分类；GUI = `word-boundary-offset`（WB1 偏移）。
- focus `:sentence` 不存在；edit 纯层不存在。

---

## 2. 设计决定（先定语义，再写实现）

### 2.1 唯一位置真相

`document-cursor` 的真相是 **document position**（doc 协议的 path+offset，
规范拼法 canonical）。`line/column` 只是 text-document 的投影：

- 读：`text-document-line-column` 只用于兼容访问器和 GUI 显示；
- 写：`move-cursor-to-line` 只在需要按行/列定位时用（行/列投影）；
- **运动单位不得先转成 `buffer-text` 偏移再转回来**（纯层不再走
  `%buffer-point-offset` 那条 GUI 路径）。

### 2.2 分层与共享引擎

```text
eikonal.document       位置/节点/gap 代数（已有；不改语义）
eikonal.buffer         document-motion.lisp（新）：纯位置运动引擎
                       document-cursor*.lisp：edit: 适配器
eikonal.base           document-focus-navigable.lisp：focus 适配器（委托 eikonal.buffer）
GUI                    只保留命令/模式分词覆盖；删除自己的 document-cursor 单位方法
```

`document-motion.lisp` 只依赖 `eikonal.document` + `eikonal.text.editing`，
不依赖 base/GUI；导出纯函数：

```lisp
;; position API（都返回位置或 NIL；不写 cursor）
(document-position-character-next/prev document position)
(document-position-line-start/next/prev document position)
(document-position-word-next/prev document position &key kind)
(document-position-sentence-next/prev document position)
(document-position-paragraph-next/prev document position)
(document-position-buffer-start/end document)
(document-position-clamp document position)          ; 越界夹取
(document-position-boundary-p document position direction unit)
```

单位边界判定在此统一；`edit:move` 和 `eikonal.focus:navigable-*` 都只是适配器。

### 2.3 单位语义表（必须写死并测试）

| 单位 | forward | backward | 边界 |
| --- | --- | --- | --- |
| `item` | 下一个内容原子（字符 / inline-object / 换行后的下一行首） | 上一个 | 文档首/尾 |
| `line` | 下一行同列（列夹到行宽） | 上一行同列 | 第一/最后一行 |
| `semi-line` | 行尾 | 行首 | 已是行首/行尾时仍可再走一个 item？按 text-editing 语义：semi-line 在行首/尾退化为 item |
| `line-boundary` | 行尾 | 行首 | 无边界错误 |
| `buffer` | 文档尾 | 文档首 | 无边界错误 |
| `semi-buffer` | 文档尾 | 文档首 | 已在端点时按 item 退化？保持 text-editing 语义 |
| `buffer-boundary` | 文档尾 | 文档首 | 无边界错误 |
| `word` | 当前/下一个词的词尾（Emacs M-f） | 前一个/当前词首（M-b） | 文档首/尾 |
| `sentence` | 句末标点 + 尾随空白/收尾引号之后 | 上一句首 | 文档首/尾 |
| `paragraph` | 下一段首 | 本段/上一段首 | 文档首/尾 |
| `page` | 本任务不实现：显式 `document-cursor-unsupported-unit` | 同左 | — |

**paragraph 的唯一定义（2026-12-12 确认：A）**：

- A. text-document：空行分段（与 GUI `document-unit-motion` 一致）；
  tree/结构文档：根层 block 分段（与 FM2 focus 一致）。
  由 `document-paragraph-mode` 泛型回答 `:blank-line` / `:block`，默认
  `:blank-line`，结构文档覆盖 `:block`。
- B. 全部按根层 block；text-document 没有 block 时 paragraph = buffer。
  （不推荐：用户可见行为会和 GUI 不同。）

**word 分类**：纯层默认 prose（字母数字 + 非 ASCII 非空白；CJK 标点按非词
字符），保留 `document-word-boundary-provider` 可选 hook；不直接依赖 mode。
GUI 的 WB1 分词以后通过 hook 注入，不在本任务里改。

### 2.4 边界/错误契约

- `edit:move` 到边界：signal `document-cursor-boundary-error`，方向明确；
  `edit:buffer-boundary-error-p` 返回 T（已有）。
- `move` 失败不得留下半移动状态：先算目标位置，成功后才写 cursor。
- 非法位置：`document-cursor-range-error`；detached cursor 统一条件
  `document-cursor-detached`（新增，或复用 range error；二选一，实现前定）。
- `cursor-same-p` 用 **canonical gap 相等**（不是拼法相等），避免 move 循环
  把 run-end 和下一 gap 当成两个位置。
- 移动单调：forward 的 `doc:position<` 严格递增；backward 严格递减；同一
  gap 的两种拼法先 canonical。

### 2.5 区间/apply 语义

- `apply-from-cursor`：实现一个 document-cursor 方法，按 unit/direction
  反复调用 continuation，直到 `unit` 完成；用 `map-items` / 预计算边界，
  不直接操作 buffer-text。
- `map-items`：修正 specialization 为 `(unit t)`（或按 `item/line/prose`
  分派）；每次产出 `(cursor item)` 与编辑协议一致。
- `items`：返回 unit/direction 覆盖的 item 序列，不是整篇；`region` 用
  mark + point 排序后的区间。
- `compute-region-arguments`：按 `(target document-cursor) (unit t)` 分派；
  region 时从 site 的 mark 取另一端。
- `mark/region`：继续用 `edit:site` 的 point/mark（text-buffer 已有），
  不把 anchor 塞进 document-cursor；焦点侧的 anchor/marks 另做桥（D5）。

### 2.6 与 focus/session 的统一

- `document-focus-navigable.lisp` 的 character/word/line/paragraph 改为调用
  `document-motion` 的同一函数；删除 base 里的重复扫描。
- `session-focus-cursor` 的 location 仍由 session caret 派生；移动命令之后
  由调用方写 session caret（FM2 已修 pane 侧），本任务只保证**位置函数一致**。
- 新增 parity 探针：同一 document/fixture 上 `document-cursor` 每个单位的
  结果与 `eikonal.focus` navigable 的结果逐项比较。

---

## 3. 切片（每个切片一个提交，先红后绿）

### D0 审计与红基线（半日）

**做**：
- 新建 `dev/probes/check-document-cursor-units.lisp`（纯层、不开 GUI）：
  - 单位 × 方向 × fixture 矩阵：翻页/空文档/单字符/单行/多行/空行/前后空白/
    CJK/inline object；
  - 当前预期：buffer/semi-buffer/word/sentence/paragraph 在纯层
    `NO-APPLICABLE-METHOD`；`delete item/line`、`apply-from-cursor` 也红；
  - `items`/`region` 语义断言。
- 新建 `dev/probes/check-document-motion-fuzz.lisp` 骨架（固定 seed，先放着，
  D6 接）。
- 静态检查：`eikonal.buffer`/`eikonal.base` 的纯层文件不出现
  `eikonal.editor`、`buffer-text`、`%buffer-point-offset`（运动路径）。
- 把本文件 §1 的事实写成探针失败输出，作为“红前”证据。

**退出**：探针能稳定复现所有缺口；不修改产品代码。

### D1 契约与共享原语（1 天）

**做**：
- `code/buffer/storage/document-motion.lisp`：位置级 primitive（character /
  line / buffer 边界 / clamp / canonical / boundary-p）。
- `code/buffer/packages.lisp`、`eikonal.buffer.asd` 加文件与导出。
- 条件：`document-cursor-detached`（若确定需要）；
  `document-cursor-unsupported-unit`（page）。
- 单元测试（可先在探针里，后搬 `eikonal.buffer/tests` 若存在）：
  character/line/buffer 边界、空文档、canonical 相等、clamp。

**退出**：`document-motion` 原语全绿；无 GUI 依赖；旧 item/line 移动行为不变
（同一组位置断言）。

### D2 结构单位适配（1 天）

**做**：
- 在 `document-cursor-move.lisp` 实现/改写：
  `buffer`、`semi-buffer`，把 `item`/`line`/`semi-line`/`line-boundary`/
  `buffer-boundary` 改成调用 `document-motion`（不再 line/column 来回转，
  仍保留 `cursor-line-number`/`cursor-column` 投影）。
- 边界错误统一；`move` 原子性（先算后写）。
- 反例：行尾 item、空行、最后一行、inline object、detached。

**退出**：D0 矩阵的结构单位全绿；forward/backward 逆操作断言通过。

### D3 散文单位（2 天）

**做**：
- `word`：纯层默认分类、跨行/跨 inline object、CJK/标点/空白、开头/结尾；
  `document-word-boundary-provider` 可选 hook（GUI 以后接 WB1）。
- `sentence`：`. ! ? 。！？` + 收尾引号/括号；空白规则。
- `paragraph`：按 §2.3 决定 A/B；`document-paragraph-mode` 泛型；
  text-document 空行、结构文档 block；空文档/单段/连续空行。
- 与 GUI 的现有边界行为做对照用例（只读对照，不改 GUI）。

**退出**：D0 矩阵的 prose 单位全绿；边界/空输入/畸形空白不崩；与 GUI 用例
逐项一致（只读对照）。

### D4 区间 / apply / mark / 删除（2 天）

**做**：
- 修 `map-items`、`compute-region-arguments` 的 specialization；
- 实现 `apply-from-cursor`（document-cursor）；
- 重写 `items`（unit/direction/region），保持 `item` 旧调用兼容；
- `delete` item/line/semi-line/word/sentence/paragraph 走通；
- `mark-object` / `region` / `changing-case` / `commenting` 至少各一条冒烟；
- 明确 `edit:site` mark 与 cursor 的分工，不复制第三份选择状态。

**退出**：删除/大小写/注释/选区冒烟全绿；`delete word` 后文本符合预期；
`NO-APPLICABLE-METHOD` 清零。

### D5 与 focus / session 统一（1 天）

**做**：
- `document-focus-navigable.lisp` 的 character/word/line/paragraph 改调
  `document-motion`；保留 focus 的 `focus-move` 边界/`:exit` 语义。
- 新增 parity 断言：同一 fixture 上 `edit:move` 与
  `eikonal.focus:navigable-focus-move` 的目标位置一致。
- 检查 `session-set-caret`/`session-focus-cursor` 的 canonical 化只有一处；
  避免 session 和 cursor 各算一次。

**退出**：parity 探针全绿；`check-document-navigable` 仍 26/0；
FM2 的 manager/pane 探针不回归。

### D6 fuzz / 性能 / 清理（1 天）

**做**：
- `check-document-motion-fuzz.lisp`：固定 seed 随机文档（空/单行/多行/空行/
  CJK/对象/长行）× 随机单位/方向/delete；每步断言：
  - 位置合法、canonical；
  - forward 单调、backward 单调；到头只报 boundary error；
  - cursor 不 detached；不会无限循环（步数上限）；
  - delete 后文本与逐 item 操作等价。
- 性能：1MB 文本 + 10k 次移动，记录 p50/p95；word/sentence/paragraph
  必须 O(文档长度) 以内且不分配整篇字符串（用 gap 行走）。
- 清理：删除纯层不再需要的 line/column 往返；更新注释/文件头
  （旧 `P2 之后逐个补` 的 TODO 标记为已实现或删除）。

**退出**：fuzz 1000 步 0 失败；性能数字写入任务页；无新增 style warning。

### D7 文档与队列（半日）

- 结果写本文件 §6；更新 `documentation/tasks/README.md`、`documentation/
  README.md`（当前任务段）、`focus-model.md` 的 L1/L2.5 指针、`CHANGELOG.md`。
- `dev/probes/README.md` 增加两个新探针。
- 新的纯层探针加进 `make test` 或 `make focus-acceptance`（按依赖决定；
  `make test` 只跑纯层更合适）。

---

## 4. 验收判据（硬）

1. **纯层可加载**：只 `(ql:quickload "eikonal.buffer")` / `"eikonal.base"`，
   不加载 `eikonal.editor`；`asdf:system-depends-on` 闭包不含 editor。
2. **单位矩阵**：11 个单位 × forward/backward × 至少 8 个 fixture；
   `NO-APPLICABLE-METHOD` = 0；边界 = 明确 `document-cursor-boundary-error`。
3. **逆操作**：对每个单位、每个合法起点（除边界外），
   `forward` 后 `backward` 回到 canonical 同一 gap；`backward` 后 `forward`
   同理（line 保留列，允许 clamp 的显式例外）。
4. **单调**：forward 的位置按 `doc:position<` 严格递增，backward 严格递减。
5. **区间/apply**：`delete item/line/word/sentence/paragraph`、
   `apply-from-cursor`、`map-items`、`items`、`compute-region-arguments`、
   `mark-object` 全部有纯层方法且行为可断言；旧调用不回归。
6. **parity**：`document-cursor` 与 `eikonal.focus` 在
   character/word/line/paragraph 上同 fixture 同结果（允许 focus 的
   `:exit` 边界包装）。
7. **fuzz**：1000 步随机操作，0 失败、0 死循环、0 非法位置。
8. **性能**：1MB 文档 10k 次移动，记录 p50/p95；不劣于当前 item 移动的
   2 倍（word/paragraph 允许更慢，但必须 O(n) 且不建整篇字符串）。
9. **静态**：纯层运动文件不出现 `buffer-text` / `%buffer-point-offset` /
   `eikonal.editor`；运动路径不 typecase 内容类型（除 document 能力泛型）。
10. **回归**：`make test`、`check-document-navigable`、FM1/FM2 焦点探针全绿；
    cursor-writes 不升。

---

## 5. 风险与待决

1. **line/column 双模型**（已定）：本任务只保证 text-document 的
   `edit:line`/`move-cursor-to-line`；tree/结构文档的 paragraph/word 用
   `document-motion` 的 gap 实现，结构文档的 line 语义另开窗口。
2. **paragraph 语义**（已定 A）：text-document 空行分段、结构文档根层 block
   分段，由 `document-paragraph-mode` 区分；D3 首个提交写死。
3. **word 分词**：纯层默认分类与 WB1 模式分词不同。保留 hook；GUI 后续
   通过 hook 接入，避免两个实现分叉。
4. **mark/selection 真相**：site 的 mark 与 focus cursor 的 anchor/marks
   是两套。本任务只把 site mark 的 region 走通；统一到 focus 是后续窗口。
5. **性能**：逐 gap 走 word/paragraph 在长行上可能 O(n)；需要缓存行起点或
   使用 document 的行索引（text-document），并记录 p95。
6. **GUI 去重**：本任务不删 GUI 方法；D5 parity 只保证语义一致。GUI 方法
   删除/改委托单独开窗口，避免同时动两条线。

---

## 6. 拥有文件（预计）

- 新增：`code/buffer/storage/document-motion.lisp`、
  `dev/probes/check-document-cursor-units.lisp`、
  `dev/probes/check-document-motion-fuzz.lisp`。
- 修改：`code/buffer/storage/document-cursor.lisp`、
  `document-cursor-move.lisp`、`document-cursor-edit.lisp`、
  `code/buffer/packages.lisp`、`code/buffer/eikonal.buffer.asd`、
  `code/base/document-focus-navigable.lisp`、`dev/probes/check-document-navigable.lisp`。
- 文档/探针：本文件、`dev/probes/README.md`、`documentation/README.md`、
  `documentation/tasks/README.md`、`documentation/focus-model.md`、`CHANGELOG.md`。
- 不碰：GUI 文件（`word-motion.lisp`、`document-unit-motion.lisp`）在本任务只
  读不写；`code/chat/*`、`dev/agent-eval/bugfix/run-turn.lisp`。
- 规则：只 `git add` 自己改的文件；不 `git add -A`。

---

## 7. 结果（2026-12-12）

**结论**：纯层 `document-cursor` 现在是完整、可预测、可测试的运动/编辑基底：
11 个单位在 8 个 fixture × 2 方向上都有方法（page 明确 unsupported），
`apply-from-cursor` / `map-items` / `items` / `region` / `delete` / `mark-object` /
`case` / `comment` 在纯层可用；focus `navigable-*` 与 edit cursor 共用
`document-motion`，同一 fixture 上逐步一致（line 的列保留差异显式钉住）。

### 7.1 切片与改动

代码与探针的提交是 `9d72db41`（本页与其它文档的更新是紧随其后的 docs 提交）。

- **D0 红基线**：新增
  [dev/probes/check-document-cursor-units.lisp](../../dev/probes/check-document-cursor-units.lisp)：
  在开工前（HEAD `a5e09ef4`）跑出 **538 检查 / 201 失败**，失败就是 §1 的
  `NO-APPLICABLE-METHOD` 与分派错误；同时新增 fuzz 骨架的思路（D6 落地）。
- **D1 引擎**：新增 `code/buffer/storage/document-motion.lisp`（`eikonal.buffer-storage`
  组件，排在 `document-cursor` 前）：canonical gap、character/line/buffer 边界、
  clamp、word/sentence/paragraph（空行/根层 block 两种 paragraph mode）、
  `document-position-move` 单位分派、`document-cursor-detached` /
  `document-cursor-unsupported-unit` 条件。**放置偏差**：规划写
  `code/buffer/eikonal.buffer.asd`，实际放 `eikonal.buffer-storage`——line 单位要
  用 `text-document` 的行索引（精确的 `edit:line` 语义），`eikonal.buffer` 里没有
  这个类；依赖方向仍是纯层（不加载 GUI）。
- **D2 结构单位**：`document-cursor-move.lisp` 全部重写为「先算目标 → 成功后才写」；
  item/line/semi-line/line-boundary/buffer/semi-buffer/buffer-boundary 都走引擎；
  `edit:cursor-same-p` / `cursor-before-p` 改成 **canonical gap** 比较。
- **D3 散文单位**：word（prose 分类 + `document-word-boundary-provider` hook）、
  sentence（`.!?。！？` + 收尾引号/空白）、paragraph（`document-paragraph-mode`：
  text-document/扁平文档 `:blank-line`，结构文档 `:block`）。
- **D4 区间/apply/删除**：新增 `apply-from-cursor`（按 **item 步数** 迭代，不用固定
  端点，避免删除后节点下标失真）；修 `map-items`（`(unit t)` 与两个 cursor 的区间）、
  重写 `items`（unit/direction；`(items cursor t t)` 保持整篇旧语义）、`(setf items)`、
  `compute-region-arguments`；`delete` 在 document-cursor 上统一走 apply（覆盖
  text.editing 的 prose 端点实现）；`mark-object` / `region` / `changing-case` /
  `commenting` 冒烟在 units 探针里。
- **D5 focus 统一**：`code/base/document-focus-navigable.lisp` 删掉自己的一套扫描，
  character/word/line/paragraph 全部委托 `document-motion`；新增
  [parity 探针](../../dev/probes/check-document-cursor-parity.lisp)。
- **D6 fuzz/性能**：新增
  [fuzz/性能探针](../../dev/probes/check-document-motion-fuzz.lisp)；固定 seed
  1000 步随机 move/delete。清理：删除 line/column 往返（结构单位），纯层文件不出现
  `buffer-text` / `%buffer-point-offset` / `eikonal.editor`（units 探针静态检查）。
- **D7 文档**：本页、`documentation/tasks/README.md`、`documentation/README.md`、
  `documentation/focus-model.md`、`CHANGELOG.md`、`dev/probes/README.md`；
  `make focus-acceptance` 与 `dev/probes/run-all.sh` 收录三个新探针。

### 7.2 跑过的命令与数字

| 命令 | 结果 |
| --- | --- |
| `sbcl --load dev/probes/check-document-cursor-units.lisp`（开工前） | 538 检查 / **201 失败**（红基线） |
| 同上（修后） | **546 / 0**，`DOCUMENT-CURSOR-UNITS-OK` |
| `sbcl --load dev/probes/check-document-cursor-parity.lisp` | **313 / 0**，`DOCUMENT-CURSOR-PARITY-OK` |
| `sbcl --load dev/probes/check-document-motion-fuzz.lisp` | **4 / 0**；fuzz 1000 步 0 失败（move=784 / delete=216 / boundary=241） |
| 同上性能行（1MB = 1,002,398 字符 / 2,399 行） | item 10k：p50 0µs / p95 10µs / 总 19ms；word 2k：p50 20µs / p95 30µs / 总 38ms；paragraph 1k：p50 20µs / p95 30µs / 总 23ms |
| `sbcl --load dev/probes/check-document-navigable.lisp` | **26 / 0**（FM2 行为不回归） |
| `make test` | **383 / 0**（`TEST-OK`） |
| `make test-fast` | **414 / 0**，2331–2346ms（预算 5000ms） |
| `python3 dev/probes/check-cursor-writes.py --strict` | 通过（基线 49，未增长） |
| `check-focus-port-writes.py --strict` / `check-focus-rederive.py --strict` | 通过（基线 14 / 16，未增长） |
| `make focus-acceptance` | 退出 0；23 个探针 OK、`@@@ 失败` 0；含 document-navigable 26/0、multi-frame 10/0，cursor/port/rederive 三个静态写扫描通过 |

性能口径：`get-internal-real-time` 单次分辨率不够逐次计时，探针按每 100 次一批
取墙钟再除；1MB 文档有 2,399 行且每 5 行一个空行，paragraph 不需要每次扫到文档尾。

### 7.3 偏差与未做

1. **line 的两个适配器语义不同**：`edit:line` 是「下一行同列（列夹到行宽）」，
   focus `:line` 是「下一行行首」。这是既有语义，DC1 不合并；parity 探针在行首
   逐项比较、在列 >0 时显式断言「edit 保留列、focus 到行首」。
2. **互操作不是盲目互逆**：word/sentence/paragraph 的 M-f/M-b 从单位中间出发本来就
   不互逆（Emacs 语义）。units 探针断言「单位边界闭合」：`backward(forward(x))`
   仍落在同一个 forward 目标的单位里；严格互逆只对 item 断言。
3. **paragraph 与 GUI 的 forward 目标不同**：DC1 §2.3 已确认「下一段首」；GUI
   `document-unit-motion` 的 forward 是「本段末（空行前）」。本任务不改 GUI；GUI
   接线时按本页口径改。空行定义是「行内没有非空白字符、也没有 inline object」，
   所以只含空白的行也算空行（GUI 的 `\n\n` 字面匹配不会）。
4. **tree document 的 line 语义未做**（按 §2.3/§5 的范围）：line 只在
   `text-document` 上承诺精确行号；结构文档的 word/paragraph 走 gap 引擎，line 走
   line-break 行界（与 FM2 原行为一致），完整语义另开窗口。
5. **word 分词**：纯层默认 prose 分类；CJK 标点（U+2000–206F、3000–303F、
   FE30–FE4F、FF00–FF65）按非词字符，CJK 文字字符按词字符。GUI 的 WB1 仍走自己的
   `word-boundary-offset`，以后通过 `document-word-boundary-provider` 注入，未接。
6. **session caret 的 canonical 化**没有新增第二处：`session-*` 仍由 session 写，
   DC1 只保证位置函数一致；D5 只验证了 parity，未改 session。
7. **GUI 方法未删**：`word-motion.lisp` / `document-unit-motion.lisp` 的旧单位方法
   保留（本任务只读不写），D5 parity 只保证语义一致；去重另开窗口。
8. **性能**：item 移动 p95 10µs 满足「不劣于当前 item 移动 2 倍」的量级；word/
   paragraph 在 1MB/2,399 行文档上 p95 30µs。长单行（无换行）的越行扫描仍是
   O(行长)，未加行起点缓存；fuzz/性能只在本机 SBCL 2.6.0 上跑过。

### 7.4 遗留（建议下一窗口）

- GUI 去重：删除 `word-motion.lisp` / `document-unit-motion.lisp` 的 document-cursor
  单位方法，改走 `document-motion`；把 WB1 分词接进
  `document-word-boundary-provider`。
- tree document 的 line/paragraph 细化（表格单元格、嵌套 block 的行语义）。
- 词/句/段的 mode-aware 分词与 IME/软换行（view 层）仍不在纯层。
- 活窗口 L3：本任务只做纯层探针；`run.sh` 里的 M-f/M-b/M-e/M-a/C-n/C-p 与
  删词/删段尚未逐键人工验收。
