# 数学模式（Math mode）

> 状态：current（交互/所有权）；详细节点设计见本文附录 A（原 公式节点文档，design）。
> 最后核对：2026-12-14。
>
> 本文是「数学模式」的**可写真相**：它和 document 节点、公式树、光标各自拥有
> 什么。跨主题词汇见 [model-and-interaction.md](model-and-interaction.md)。

## 0. 一句话

**数学模式是在一个公式 `inline-object` 上打开的编辑模式：document 只看见一个节点，
公式内部的结构光标属于 math 的 edit-state，不是 document 位置。**

## 1. 三层，不要混

| 层 | 是什么 | 位置/真相 |
| --- | --- | --- |
| document | 一个 `inline-object` 节点，kind `:math-formula` | document 位置只指到**整个公式**（缝隙在公式左右），一个节点、一个盒 |
| 公式树 | `formula-expression`（`formula-tree` / `math-*` 语义节点） | math 的 edit-state `path + offset`；结构选区/子式地址 |
| 模式/交互 | `.eikon` 的 math 输入（eikon-mode） | 键位、结构光标、聚焦底色、候选/模板 |

- document 的 `path + offset` 与 math 的 edit-state path/offset **不是同一套位置**：
  前者停在公式对象，后者在公式树内部。不要在 GUI 里把结构光标塞进 document caret。
- 公式的排版结果是 `formula-box`（TeX box）；文档级断行把它当一个断点单元
  （见 §5）。

## 2. 所有权

| 关注点 | 拥有者 | 不允许 |
| --- | --- | --- |
| 公式作为文档内容 | document（`inline-object` 节点 + 事务） | math 直接改 document 树 |
| 公式内部结构 | math 的 `formula-tree` / edit-state | document 为子式建节点/位置 |
| 结构光标/选区 | math 的 edit-state（`INLINE-OBJECT-EXTEND-SELECTION`） | 复用 document caret cell |
| undo/历史 | document object-edit epoch（有 session 时） | math 自己维护第二套历史（无 session 的预览才允许本地栈） |
| 键位/进入退出 | eikon-mode | 其它模式偷偷绑定 |

## 3. 进入与退出

- 插入并进入：`C-m` 插入 inline 公式、`C-M` 插入 display 公式（同一个
  `EIKONAL.MATH:INSERT-FORMULA-AT-CARET`，只差 `:style`）；`C-c C-m` 插入空公式并进入。
- 在公式上编辑：`C-c C-e` 进入结构编辑；公式内 `C-c C-q` 退出结构编辑，
  `C-c C-]` 把光标放到公式**后面**；区域内再按 `C-m` 退出，落在公式末尾。
- 方向键在子式之间走（左右按版面、上下走分子/分母）；**到边就退出**公式
  （分式分母先回到分式本身，再按一次才退出）；光标在公式左/右侧时按左右键会重新
  进入（从哪边进落在哪边的格）。
- GUI 方向键走 `INLINE-OBJECT-MOVE` → `FORMULA-EDITOR-MOVE`；到边 deactivate 后，
  左右退出由 document 光标接管，上下改走 document 纵向移动；focus 的 `:token`
  只服务结构格单位，不再冒充方向键（MC3）。
- `Enter` 是「打完这块公式、在它**后面**换行」，换行节点不会插到公式前面。
- 结构选区：`C-c C-@` 设/取消锚点，`C-c C-A` 全选当前父节点内容格，
  `C-c C-+` 追加选区；`C-c C-a/x/v` 子式 copy/cut/paste。
- 公式内 `C-c C-i` / `C-c C-t` / `C-c C-k` / `C-c C-l` 分别委托 math 的
  insert / type / delete / last。
- 普通键入按 TeXmacs 数学键盘的语义：开定界符 `(` `[` `{` `|`（含中文输入法
  产生的全角形式）默认自动配成 FENCE 并进入内容格，再按闭定界符跳出；选区上
  按开定界符、`^`、`_` 或二元算符会把选区包进新结构。
- TeXmacs 的显式结构入口：`M-f` 分数、`M-s` 平方根、`M-t` 表格；`/` 和 `\`
  是字面字符，不是分数入口。
- TeXmacs 的脚本/取反入口：`M-n` 取反、`M-a` 上脚本、`M-b` 下脚本；选区上
  按这些键会包住整个选区，焦点落在新结构的空槽/内容里。

键位总表在 [eikon-mode.md](eikon-mode.md) §4；这里只写进入/退出的语义。

## 4. 与文档光标的边界

- document 光标**不进入**公式内部：它在公式左侧或右侧的缝隙上（`caret.md` 的
  caret cell）。左右键在对象边界上的行为是「跳过整个对象」，除非对象自己接管
  （math 的结构编辑）。
- 结构光标在公式内部走，**不产生 document 位置**；退出时 document 光标落在公式
  前/后（由退出命令决定，见 §3）。
- 公式的聚焦/选区绘制由 math 的盒与结构光标负责；document surface 不画自己的
  方块光标去覆盖它（`inline-object-caret-p` 的让步，见 `caret.md` §5）。
- 公式的 object-edit 会让所在段落失效（`NOTE-DOCUMENT-OBJECT-EDIT`），但 document
  位置/事务仍是权威；连续键入合并成一条 undo。

## 5. 排版

- inline 公式：TeX 文本样式（小一号、上下标贴边）；display 公式独占一行并居中，
  离开后按 Enter 新建的行回到左对齐。
- 整盒是一个断点单元（窄宽度可断行）；子式参与断行（K1c/L5）已实现，**开关默认
  关闭**，等真实窗口事件循环验收。
- display 公式的编号是排版产物（按文档顺序生成），不写进 document；聊天投影不打开
  编号。
- 公式盒/结构光标/候选框的位置由 `formula-box` 与 math 的呈现层给，document 不
  重新算一套。

## 6. 已知限制

- **公式内部不是 document 位置**：任何「把光标放进公式子式」的 document 级操作都
  需要 math 的 edit-state，不能靠 `path + offset` 拼。
- **子式断行默认关闭**：实现存在，开关默认 NIL；打开前按 L3 在活窗口验收。
- **无 session 的预览/测试**：math 保留本地 undo 栈作为回落；有 session 时以
  document undo 为准，不要混用。
- 公式树由固定构造器集合构成；缺包/未知公式按原子或占位降级（见
  本文附录 A §0）。
- **TeXmacs 键位尚未覆盖**：`M-O`（算符）还没有绑定；`M-f`/`M-s` 之后按 Tab
  切换 `tfrac`/`dfrac`/变体根这类 TeXmacs 变体循环也还没有（当前 Tab 只循环
  字母和乘号变体）。

## 7. 验收

以探针输出为准（不在这里手抄固定条数）：`check-formula-nodes`、`check-formula-input`
（结构编辑/键入/撤销）、`check-rd1-formula`（键入/删除的 layout/refresh p50/p95；
当前 refresh 红是因为整页复用开关临时 NIL，见 probes/README）。
改了对象/公式路径，再跑 `check-caret-*` 里与 inline object 相邻的项。

## 8. 相关

- 本文附录 A（原 公式节点文档）：公式节点/公式树的详细设计与落地阶段
- [eikon-mode.md](eikon-mode.md)：`.eikon` 页面格式与键位（§4）
- [rich-text.md](rich-text.md)：inline-object 框架
- [caret.md](caret.md)：document 光标格与对象边界的让步
- [tables.md](tables.md)：单元格里的公式（同为 inline-object）
- [model-and-interaction.md](model-and-interaction.md)：统一词汇/不变量

## 附录 A：K1 公式节点写路径（设计与落地规划，原 公式节点文档，2026-12-14 并入）

> 2026-11-24：当前 `check-formula-nodes` 46 项、`check-formula-input` 349 项。
> 下面各阶段记的 18/24/39 是写作当时的数字，保留为历史。

> 状态：design（详细设计）；**数学模式的统一入口/所有权见本文 §0–§7**，本附录只写公式节点/公式树的落地。最后核对：2026-12-04（审计状态复核；§1「现在」按 MI1/object-edit 现状核对；MC1 关联见下；vbox 已删除）；
> UD1 路径位置已落地；§2.3、§3.5 与测试条数按代码核对）。
> 相关：[README.md](README.md) §3.1「直接编辑的下一层」、
> 迁移期规划（归档） 的 K1/L5、
> 迁移后缺口队列（归档包）。

> **2026-11-25 关联（MC1）**：MC1 把公式内部的 Lisp 表达式 AST 换成构造器 +
> `formula-tree` / `math-*` 语义节点（`big` 无 body，上下限走 `sub`/`sup`）。
> 本文的**文档级** `formula-node`（`doc:inline-object` 包一个 formula）和
> document 路径/事务不受影响；MC1 是 §2.1 目标树里公式内部那一层的实现方式。

> 2026-11-05（2026-11-06 对齐）：UD1 已把「路径位置」落成 document 的位置语义；K1 的
> 子式位置用同一套 `path + offset` 形状，但它是 **math 的 edit-state**，不是
> document 位置（document 只指到整个公式）；见 [math-mode.md](math-mode.md) 与
> UD1。

### 0. 一句话

把公式从「缓冲区里的一个原子 item」升级成**真正的 document 节点树**：子式有位置、编辑走
节点事务、排版能与正文一起断行；原子 item 只留作缺包/未知公式的降级形态。

### 1. 现在是什么样

- `eikonal.math:formula` 通过 `api:document-object-kind` 回答 `:math-formula`；
  kind 由 math 包加载时注册，文档里包在 `doc:inline-object` 节点里（一个节点、一个盒）。
- 公式内容存在 `formula-expression`（数学树），排版成 TeX box 存在 `formula-box`。
- 有 document session 时：**打字和结构命令都走原地 object-edit**
  （`NOTE-DOCUMENT-OBJECT-EDIT`，`:key` 合并连续键入，document undo 是权威历史）。
  仍会换对象的只有 presentation replace / `formula-replace-in-document` 这类显式
  API。没有 session 的预览/测试保留本地 undo 栈作为回落。
- 因此：document 位置仍只指到「整个公式」；公式内的光标/结构选区由 math 的
  edit-state path/offset 表达（MI1 M3，`INLINE-OBJECT-EXTEND-SELECTION`），不是
  document 位置。整盒可以是一个**断点单元**（K1c-1，窄宽度下会断行）；子式参与
  断行（L5）已实现，开关默认关闭，等真实窗口事件循环验收。

### 2. 目标模型

#### 2.1 节点

```text
document
  └─ formula-node            (:formula，来源 source/序列化格式)
       └─ math-sequence      (:math-sequence，子节点按顺序)
            ├─ math-atom     (:math-atom，文本/数字/标识符)
            ├─ math-fraction (:math-fraction，分子/分母)
            ├─ math-script   (:math-script，底/上标/下标)
            └─ ...
```

- 每个数学结构对应一个节点类，实现 `doc:node-children`（子式顺序即位置顺序）。
  **实现现状**：K1a 的 `math-node`/`formula-node` 只读树已于 2026-11-24 退役
  （MR1 P1.4）；上面的树仍是目标形状，当前文档里公式仍是 `doc:inline-object`
  包一个 formula，子式位置用 edit-state path/offset 表达。
- **根节点带原文**（TeXmacs 串或 Markdown `$...$` 源），作为序列化/降级依据；
  子节点不各自保存源码，避免同一内容两份真相。
- 节点身份稳定：一次事务内未改动的子式保持 `eq`，这样 layout 的段落缓存与
  `check-layout-incremental` 的复用语义仍然成立。

#### 2.2 位置与光标

- 公式内部的位置用 document 位置（路径 + 字符偏移）表达，不再用
  `formula-edit-state-path`；路径语义与块/单元格共用（UD1）。
- 光标可视化：`document-surface` 的 caret 由「盒 + 偏移」算，公式子式的盒由
  math typesetting 的 TeX box 提供，因此光标能落在分子/分母/上下标里。
- 选区、复制：`document-fragment` 天然能带公式子树（节点 + 注解）。

#### 2.3 编辑事务

- 结构命令（`x^2`、`(a+b)`、根号、`M-f` 分数……）从「改对象 + object-edit 闭包」
  改为**节点替换事务**：用 `doc:document-replace` 把目标子式节点换成新子树。
- 连续键入（`+`、数字、名字）仍可以先落成 `math-atom` 的文本节点编辑；一个命令内的
  多次键入合并成一次事务（沿用 T7 的事务/合并规则）。
- `formula-edit-state-undo/redo` 与 `formula-note-object-edit` **只保留在无 session
  的回落路径**（预览/测试）；有 session 时撤销统一走 document undo。公式对象只保留
  「排版结果 + 来源」的缓存角色。

#### 2.4 排版

- `typeset-node ((node formula-node))` 把公式子树排成盒；子式的盒是 `hbox/vbox`
  的组合，**行内公式的最外层仍是一个可断点单元**（L5 第一步），后续再允许在
  二元运算符/逗号处断行。
- 与 `:line-break :optimal` / `:justify` 共存：公式盒只提供宽度/高度/深度，
  不参与拉伸。

### 3. 落地阶段

| 阶段 | 内容 | 验收 |
| :--- | :--- | :--- |
| K1a | 节点类 + `formula-node` 包装现有公式对象；`node-children` 暴露只读子式；位置/命中能进子式 | 新 audit：构造 `a+b`，位置能指到 `a`/`+`/`b`；布局与原原子盒逐像素相同 |
| K1b | 结构命令改节点事务；撤销/重做走 document undo；删掉公式局部栈 | 公式撤销审计（现有 `check-formula-*`）全绿；`check-document-undo` 增加公式用例 |
| K1c | 布局：公式子树出盒，行内公式作为断点单元；`check-layout-incremental` 覆盖公式编辑 | 20k 行含公式文档的首次/编辑耗时不低于现有探针 |
| K1d | 清理：`document-object-edit` 只留给缺包对象；文档与 status 收口 | 当时 audit/跨仓 `make packages` 全绿（门禁已拆） |

工作量按 backlog 的估计 3–4 轮；K1a 可以独立先做，不破坏现有撤销（原子 item 仍在）。

### 3.1 K1a 落地（2026-10-30，2026-11-24 退役）

> **已退役**：K1a 的只读节点树与合成文本偏移是第二套位置表示，实际排版/编辑没有
> 接它；MR1 P1.4 删除了类、文本偏移 API 与文档内省方法。本节保留为历史，现行
> 节点辅助（identity/路径定位、内部坐标、提交、选区 range）仍在
> `formula-nodes.lisp`。

`code/math/formula-nodes.lisp` + `tests/check-formula-nodes.lisp`（18 项，随
`make test` 跑）。落地的范围**只有只读节点树与文本坐标**，文档表示、撤销、排版都没动。

- **节点**：`formula-node`（`node-kind` = `:FORMULA`）包着现有公式对象；根是表达式树
  的 `math-node`。`node-children` 按文本顺序给出 `[算子, 参数…]`，算子的路径是
  `:HEAD`，参数是下标列表（与 `formula-path-value` / `formula-child` 同一套编号）。
- **文本坐标**：每个节点的文本由表达式派生 —— 原子是小写名字，形式是
  `"(" head " " arg1 " " arg2 ")"`。于是 `(+ a b)` 的文本是 `"(+ a b)"`，
  偏移 1 / 3 / 5 分别指到 `+` / `a` / `b`。**不用** TeXmacs 原文做坐标：原文是标记，
  偏移会落在 `<math|…>` 上；根节点的原文另存（`formula-node-source`），留给 K1b 往返。
- **位置 API**：`formula-node-path-at-offset`、`formula-node-expression-at-offset`、
  `formula-node-node-at-path`、`formula-node-offset-of-path`。
- **版面不变**：`formula-node-box` 直接取 `formula-typeset-box`，审计断言它与公式对象的
  盒逐项相同 —— K1a 没有第二套排版。
- **退化路径**：`formula-expression` 是 TeXmacs 字符串（没有表达式树）时，根为 NIL，
  `node-children` 为空；节点本身仍可用。

留给 K1b：把 `formula-node` 接进文档（替换 inline-object 的原子 item）、结构命令改
节点事务、撤销走 document undo；`formula-edit-state` 的路径与这里的 `:HEAD`/参数下标
需要合并成一套（否则同一条公式有两个路径词汇）。

### 3.2 K1b 第一步：节点替换原语（2026-10-30）

`formula-replace-in-document`（`formula-nodes.lisp`，测试 24 项里的 6 项）：

- 找到公式在文档里的**行内对象节点范围** `[index 0, index+1 0)`；
- 按同一缩放/墨色/数学样式把新表达式排成**新公式对象**；
- `session-edit :insert-object :range … :nodes (list (make-inline-object new))`
  —— 一次 document 事务；
- 返回新对象；没有 session 或公式不在文档里时退回原地重排（与 K1a 之前相同）。

测试证明了 K1b 要的核心性质：旧对象不被修改；document undo 把旧节点放回、redo 再换
新节点。**这是 K1b 历史记录**：后续 K1b-2c 已把命令切到值式提交，焦点与缓存问题已解决；
本节的“还没切过去”只描述当时状态。

### 3.3 K1b-2a：命令提交 = 换节点 + 焦点跟到新对象（2026-10-30，历史）

> **2026-11-24 更新**：`with-formula-edit` 已统一走
> `formula-commit-object-edit`；本节记录的是 K1b-2a 当时的换节点方案，保留作历史。

`with-formula-edit` 的收尾从“note-object-edit 闭包”改成 `formula-commit-edit`：

1. 用新表达式排一个新对象，`session-edit :insert-object` 替换文档里的节点（一次事务）；
2. **旧对象的表达式退回 BEFORE** —— 否则撤销恢复的旧节点内容仍是编辑后的；
3. 编辑状态的 `FORMULA` 指向新对象；路径与键入串不动（子式位置没变）；
4. 模式没声明 `:INLINE.OBJECT`（纯文本等）时捕获 `DOCUMENT-OPERATION-NOT-ALLOWED`，
   退回旧的 object-edit 路径 —— 换节点失败不能让编辑本身失败。

正文（`retypeset-formula` + 值式编辑）仍是原地改对象；把 BODY 改成值式编辑是 K1b-2b。

**已知边界**：文档级 undo/redo 之后，编辑状态还指着上一次提交的新对象，而文档里换成了
旧对象；下一次编辑找不到节点范围会退回原地重排。真机上要由命令循环在 undo 后重建
编辑状态（K1b-2b 一并处理）。**未覆盖**：真实 surface 里的 `api:current-document-session`
解析没有自动审计，只有显式传 `:session` 的 headless 用例。

### 3.4 K1b-2b：编辑状态按节点下标重新对文档（2026-10-30）

问题：K1b 之后一次编辑会换掉节点里的公式对象，文档 undo/redo 又会把旧对象放回来；
`formula-edit-state` 里缓存的对象会过期（第三次编辑就“找不到节点、退回原地重排”）。

做法：

- `formula-edit-state` 增加 **`node-index`**（公式在文档里的行内对象下标），
  `activate-structure-formula` 进入编辑时算好它；
- `formula-edit-state-formula` 变成**读取时解析**：有下标就取文档里那个节点上的对象，
  取不到才用槽里的值。于是 undo/redo 之后 state 立刻指向文档现状，不需要核心加
  钩子；
- `formula-edit-state-refresh` 额外把失效的焦点路径清掉（撤销可能让路径越界）；
- 退出编辑时清掉下标（否则读公式会“复活”文档里的对象）；
- `*formula-edit-document*` 动态覆盖：没有当前 session 的审计/批处理直接指定文档。

测试：`check-formula-nodes` 39 项（以脚本输出为准），含提交后解析到新对象、撤销后解析
回旧对象、路径失效被清、重做后又解析到新对象。

仍然留下的一小步（K1b-2c）：编辑 BODY 还是“原地改对象”，提交时再把旧对象退回 BEFORE；
真正值式编辑（只算新表达式、完全不碰对象）可以在 K1d 清理时做。

### 3.5 K1c-1：行内公式作断点单元 + 公式编辑后的增量排版（2026-10-30）

`check-layout-perf` 新增一节（14 项检查）：

| 检查 | 实测 |
| :--- | :--- |
| 行内公式是断点单元（120px 宽的一行放「正文+公式+正文」，断成 4 行） | ✅ |
| 2000 段各含一条公式的首次排版 | 23 ms（阈值 3000） |
| **改其中一条公式后重排**（节点替换，对象身份变了） | 3 ms（阈值 800） |
| 改公式后段落数不变（2000） | ✅ |

结论：`%breakpoint-p` 已经把手边/手后是**非文本盒**的位置当断点，`typeset-object-box`
不是 text-box，所以「行内公式作断点单元」在引擎里**本来就成立**，不需要新代码；段落缓存
按节点身份失效，K1b 的「换节点」只重排受影响的那一段（3ms 数字就是证据）。

**K1c-2 已落地**（2026-11-03，见 §3.6）：core 有 `inline-object-typeset-box`
（默认回落 `inline-object-metrics`），math 为 `formula` 特化它并返回 `hbox`；子盒挂在
`typeset-object-box` 上、按 `BOX-SOURCE` 命中。剩下的是子式参与断行（L5，另立），
不是「出盒」本身。
（L5）。

### 3.6 K1c-2a：对象自带行内盒的协议（2026-10-30）

core 新增 `INLINE-OBJECT-TYPESET-BOX (object &key stream width)`（`editor.base`，
经 `eikonal.api` 导出），默认返回 NIL；`typeset-node ((node inline-object))` 先问它，
拿到盒就直接用它的宽/高/深，拿不到才回落到 `INLINE-OBJECT-METRICS` 的 CLIM 度量。

`eikonal.math` 为 `formula` 特化它，返回 `formula-typeset-box`（TeX 盒）。于是：

- 公式的几何只由 TeX 排版器决定，CAD 的文本度量不再参与；
- 测试（`check-formula-nodes` 39 项里的 2 项）：公式确实提供了盒，且 typeset 出的
  `typeset-object-box` 与 `formula-typeset-box` 的宽/高/深逐项相同（几何零变化）。

**K1c-2b（历史第一步；第二步已落地）**：让公式的节点树**递归出盒**（每个子式一个
`hbox`/`vbox` 子盒，带路径），这样断行、命中、光标才能真正进子式。当时需要：

1. `eikonal.api` 暴露 `make-hbox` / `make-vbox`（盒模型已经有 hbox/vbox 与 children）；
2. math 把 TeX 盒树转成带路径的子盒树并作为 provider 的返回值；
3. core 的绘制/命中能递归子盒（`paint-box` 已有 hbox 方法的话只差路径信息）。

#### 3.6b K1b-2c：结构编辑改成值式提交（2026-10-30，历史）

> **2026-11-24 更新**：`with-formula-edit` 现在统一原地 object-edit（§3.13）；
> 本节描述的「值式 draft + 换节点」是 K1b-2c 当时的收尾，draft 机制仍保留。

结构命令不再「原地改公式对象 → 提交时换节点 → 把旧对象改回 BEFORE」：

- `formula-edit-state` 增加 `%draft`；命令用 `FORMULA-EDIT-SET-EXPRESSION` 交**新表达式**
  （replace / insert / delete / wrap / clear-cell / replace-content 六处），
- `FORMULA-COMMIT-EDIT` 接受 `:after`：有 session 时把新表达式排成新对象换掉节点，
  **旧对象自始至终没被改过**，不需要回滚；没有 session（纯函数审计、预览）时才把新
  表达式装回旧对象、走 object-edit 闭包；
- 焦点移到提交之后：`(FORMULA-EDIT-STATE-FORMULA-OR-ERROR STATE)` 已经是进文档的新对象，
  路径按它校验；
- 验证：`eikonal.math` 的 `make test` **639 项全过**（含结构编辑/点击/undo 全套）。

#### 3.7 K1c-2b 第 1 步：core 的「打包成盒」原语（2026-10-30）

`eikonal.typesetting` 新增 `HBOX-FROM-BOXES`：给一串子盒，算好子盒位置与 hbox 的
宽/高/深，**扩展不用自己重算几何**。经 `eikonal.api` 导出（连同 `make-hbox` /
`make-vbox`）；`VBOX-FROM-BOXES` 已于 2026-11-29 删除（无调用者、无纵向布局）。

- 原 `check-typesetting-parity` 11 项（已退役）：hbox 宽=子盒宽和、子盒 x 累加、
  高/深取最大；vbox 高=子盒高和、宽取最大、子盒 x 归零；
- 旧 `check-package-runtime` 143 项（2026-11-23 退役）：API 确实导出这四个名字。

下一步（K1c-2b 第 2 步）：math 把 TeX 盒树转成带子式路径的子盒树，作为
`INLINE-OBJECT-TYPESET-BOX` 的返回值；core 的绘制/命中再按子盒递归。**在那之前，
公式在版面上仍是一个整盒**（几何由 TeX 盒决定，行为与今天一致）。

#### 3.8 K1d：删掉「悄悄退回 object-edit」的回落（2026-10-31）

`formula-commit-edit` 原来在 `:insert-object` 被模式拒绝时（模式没有
`:inline.object`）静默退回 object-edit：就地改对象 + 闭包撤销。那条路**不进文档
事务**，撤销与文档不一致，也绕过了能力边界。现在明确报错
「这个模式不允许行内对象，公式结构编辑不可用」。

- **没有 session** 的预览/测试路径不变（还是 object-edit + 本地撤销栈）；
- 缺包（`:foreign`）对象本来就不能结构编辑，不受影响；
- 验证：`eikonal.math` `make test` 639 项全过；eikonal `make test` 绿。

#### 3.9 K1c-2b 第 2 步（math 侧）：子式盒带路径（2026-10-31）

`eikonal.math` 新增 `FORMULA-SUB-BOXES`：按表达式顺序返回 `(PATH . BOX)`。几何取自
TeX 盒（源码标注 `ANNOTATE-FORMULA-SOURCE-BOXES` 已把子式路径写在 `TEX:N-SOURCE`
上），宽/高/深按公式缩放换算；core 的 `BOX` 结构新增 `SOURCE` 槽（`BOX-SOURCE`
访问器，经 `eikonal.api` 导出），**core 只透传，不解释**。

- 测试（`check-formula-inline` 6 项）：对象盒存在、宽度为正、`x^2` 带子盒、
  `BOX-SOURCE` 命中、落在子盒内、分式比原子更高；
- 下一步：`INLINE-OBJECT-TYPESET-BOX` 返回 `hbox`/`vbox` 子盒树，core 的绘制/命中
  按 `BOX-SOURCE` 递归（命中子式、断行时把子式当独立单元）。

#### 3.10 K1c-2b 第 2 步（core 侧）：版面接住子盒树（2026-10-31）

- `TYPESET-OBJECT-BOX` 增加 `CHILDREN`（`TYPESET-OBJECT-BOX-CHILDREN`，导出）：公式
  provider 返回 hbox 时，子盒挂在版面节点上，整盒几何仍是 TeX 的宽/高/深；
- `TYPESET-NODE` 的 inline-object 分支**不再要求有 stream**：盒提供者不依赖 CLIM 流
  （公式用自身缩放），`headless` 排版也能拿到子盒树；
- `eikonal.math` 的 `INLINE-OBJECT-TYPESET-BOX` 返回 hbox（几何不变，children 是
  带 `BOX-SOURCE` 路径的子式盒）；
- 测试：`check-layout-perf` 新增 4 项（OBJECT 存在、子盒数量、SOURCE 路径、整盒几何
  不变），14 → 18 项；`eikonal.math` `make test` 全过。

**下一步**：命中/绘制按 `CHILDREN` + `BOX-SOURCE` 递归（点进分数的分子/分母），以及
断行时把子式当独立单元（L5）。

#### 3.11 K1c-2b：子盒命中原语（2026-10-31）

core 新增两个通用原语（`eikonal.editor.base`，经 `eikonal.api` 导出）：

- `INLINE-OBJECT-SUB-BOXES (object &key stream width)`：对象自带的子盒列表
  （provider 返回 hbox/vbox 时）；
- `INLINE-OBJECT-SUB-BOX-SOURCE-AT (object x y &key stream width)`：局部像素命中的
  子盒 `BOX-SOURCE`；坐标与 `INLINE-OBJECT-CLICK` 的局部坐标一致。

公式的点击**今天已经**走 `FORMULA-PATH-AT-POSITION`（走 TeX 的 `N-SOURCE` 标注，
最深命中优先）；这两个原语是给**新的**对象（图片热点、将来的 sub-box 消费者）用的
通用几何，不必各自重算。

`check-layout-perf` 增加了子盒相关的断言（子盒数量、命中 `(0)`、命中 `(1)`、落在
子盒外 NIL）；具体条数以 `report-audit` 输出为准（静态数是 13 个 `check` + 11 个
`check-ms`）。

#### 3.12 K1d / K1c-2b 第 2 步：裁决（2026-11-03，LM1-C）

- **K1d 已落地**（§3.8）：`document-object-edit` 只服务「没有 session 的预览/测试」
  与缺包对象；核心命令层不再挂 object-edit 闭包，普通缓冲区里的公式结构编辑走节点
  写路径。原 `check-document-bypass` 曾断言 `code/gui/**` 里 0 处 `note-document-object-edit`；
  该审计已随 2026-11-23 收缩退役，当前仍为 0（2026-12-04 复核）。
- **K1c-2b 第 2 步已落地**（§3.9–3.11）：子式盒带 `BOX-SOURCE`、版面接住子盒树、
  子盒命中原语都在。剩下的「断行时把子式当独立单元（L5）」**单列**，不在 LM1 范围；
  L5 后来已实现（断点单元/core 接缝/piece 点击/raster 验证），不再按整盒断行；
  但 `*formula-subformula-breaking-p*` 仍默认关闭，等真实窗口事件循环验收。

**L5 第一片（✅ 2026-11-26）**：`eikonal.math:formula-break-pieces` 落地——纯函数，
给定公式与最大宽度，把顶层 `seq` 按二元/关系算符切成断点单元（算符留在行尾），
返回 `formula-piece` 的 `start/end/x/width/height/depth`；宽度够或非顶层 seq 时返回
NIL。`code/math/tests/check-l5-break.lisp` 9 项。

**L5 第二片（✅ 2026-11-26，默认关闭）**：core 侧接缝已落地——
`inline-object-break-pieces` / `paint-inline-object-piece` 协议、
`typeset-object-piece-box`、`%boxes-for-nodes` 接受一组盒、piece 绘制默认裁剪到
piece 的 x 范围后画整条公式。开关是 `eikonal.math::*formula-subformula-breaking-p*`
（默认 NIL，版面行为不变）；打开后 headless 版面测试断言 → 3 个 piece 盒。
**L5 第三片（✅ 2026-11-26）**：piece 点击偏移接上——每个 piece 盒的 object 是
`formula-piece-view`，`inline-object-click` / `inline-object-position-at` /
`inline-object-select-internal` 都把 `piece.x` 加回整条公式坐标；点击路径改用
盒上的对象（piece view）而不是永远取 node 的 formula。`check-l5-break` 12 项
（含 piece 视图偏移到公式末段）。

**L5 第四片（✅ 2026-11-26，headless）**：长公式——80 对 `x_i +` 的公式在
1/4 宽度下切成 5 个断点单元、打开开关后版面 80 个 piece 盒，断点计算与版面都在
毫秒级（门槛 200ms / 1000ms）；source 标注偶尔漏掉个别原子时，用前后邻居盒估一个
空位盒，不放弃断行。`check-l5-break` 19 项（含 M-x `formula-toggle-subformula-breaking` 的开/关）。
**L5 第五片（✅ 2026-11-26，raster）**：用 raster 后端走真实 CLIM medium 画一个
piece，逐像素检查墨迹不超出裁剪右缘（4 项，原 `dev/audits/check-l5-raster.lisp`，已退役）；
整条公式画出来明显更宽，证明不是“公式本来就这么窄”。**L5 第六片（✅ 2026-11-26，raster）**：跨片选区——给公式一个跨多个子式的
结构选区，raster 画整条选区与按 piece 窗口裁剪两次，确认选区底色在第一个 piece
被裁在窗口内、第二个 piece 仍画出（4 项，原 `dev/audits/check-l5-selection.lisp`，已退役）。
**L5 第七片（✅ 2026-11-26，raster）**：滚动/多窗格——同一 L5 版面在 raster 里
以 `:y 0` 与 `:y 20` 画两次，墨迹整体下移 20px；同一版面画到第二个窗格像素一致
（5 项，原 `dev/audits/check-l5-scroll.lisp`，已退役）。顺手修了 piece 的 presentation 记录：
`typeset-paint` 里漏写包名，presentation 上下文下会调用未定义函数。
**仍未收口**：真实窗口的事件循环交互（鼠标/键盘）没有验收；默认仍关闭。


#### 3.13 提交路径与标识符：现状（2026-11-24 更新）

**提交路径（已统一为原地 object-edit）**

- 打字与结构命令：都走 `FORMULA-COMMIT-OBJECT-EDIT`。`NOTE-DOCUMENT-OBJECT-EDIT`
  的 `:key` 把连续键入合并成一次 undo；段落缓存按节点/对象编辑指纹失效；
  `undo`/`redo` 闭包在离开公式后仍能按逻辑 identity 找回对象。
- 没有 document 的预览/测试：保留本地 undo 栈；有 document 时 document undo 是
  唯一权威，本地栈在每次成功提交后清空。
- 仍可换节点的显式 API：presentation replace、`formula-replace-in-document`；
  `formula-commit-edit` 保留为显式换节点原语（现在主要由 `check-formula-nodes` 使用）。
- 测试锚点：`check-formula-undo`、`check-formula-inline`、`check-formula-nodes`、
  `check-formula-typing-engine`（headless 本地 undo）。
- 2026-11-24 的 A 方案（结构命令也原地）已落地；旧 B（打字换节点）不再考虑。

**标识符（当前行为）**

- 未知多字母名字 `intern` 成大写普通符号，落在 root form 的包（默认 `CL-USER`）；
  单个大写字母用 keyword `:X` 保留大小写；多字母的大小写丢失，符号表随输入增长。
- 可选方向：专用 identifier 包（简单，仍 intern）、uninterned 符号 + 每公式符号表 +
  序列化（正确但动 `.eikon` 页面形式）、字符串原子（动排版/比较）；或维持现状。

**待决**：A/B/C 与标识符方向需要产品取舍；在决定前不启动会改 K1 语义或 `.eikon`
兼容性的重构。

### 3.14 页面方言：原子是字符（2026-12-04）

`.eikon` 页面里的公式原子不再写 `(var "a")`，也不再有 `math-literal`：

- `#\a` / `#\E` / `#\ε` 是 `math-variable`（字母就是变量，大小写由字符本身保证）；
- `#\=` / `#\†` / `#\∞` / `#\∑` 是 `math-symbol`，class 由码点反查表给
  （`symbol-index.lisp`：`*SYMBOLS-UNICODE*` 出名字、`*SYMBOLS*` / `*EXTRA-SYMBOLS*` /
  `*BIG-OPERATORS*` 出 class 与字形）。`#\∞` 因此走 CM 的 ∞（655361），不是文本字体那个；
- `"sgn"` 是多字符变量；字面文字写 `(text "…")`，间距写 `(spc :thin)`；直立数学符号写 `(uprt "…")`（`upright`/`spacing` 不再登记）；
- 正体算符：`(op "sin")` / `(lim "lim" #\n)` / `(app "sin" #\x)`，名字是**字符串**
  （符号头挂在包上，跨页面包 `node-equal` 会不等）；
- 大算符：`(big #\∑ #\k)`，第一参数收字符（构造时反查成 `:SUM`），也收名字；
- 字符变量的 `math-variable-origin` 是 NIL：不把 `"ε"` intern 进某个包（§3.13 的符号表
  膨胀坑）。旧 quoted-list 视图用 `VARIABLE-VIEW-SYMBOL` 把字符翻回 `TAU` 这类名字。

常用算符是**读端别名**：`(sin x)` 与 `(app "sin" x)` 建同一个节点（`+function-alias-names+`，
为此 `eikonal.math` 用 `:shadow` 收下 `sin/cos/tan/sinh/cosh/tanh/log/exp` 这几个 CL 名字，
包内唯一的 `CL:SQRT` 已限定成 `cl:sqrt`）。写端不写别名。

写端与读端一一对应（`#\c` / `"name"` / `(op …)` / `(lim …)` / `(app …)` / `(big #\∑ …)`），
所以 `write → read → write` 逐字相同。页面不再登记 `var` / `operator` / `operator-limits` /
`application`：它们是 Lisp 侧构造器（导入器在用），页面写它们会得到占位（无兼容层）。

### 4. 风险与对策

- **往返保真**：公式子树 → TeXmacs/Markdown 序列化必须逐字回写未改部分。对策：根节点
  保留原文，只有被事务改到的子式重新生成；在 `code/math/tests/` 增一条子式往返
  用例（未改子式逐字相等）。
- **缓存失效**：节点身份变化会让段落缓存整体失效。对策：未改动子式保持 `eq`，
  事务只替换被编辑路径上的节点；2026-11-23 起段落缓存还按节点/对象编辑指纹只失效
  被改对象所在段。
- **缺包降级**：`.eikon` 里的公式在没装 `eikonal.math` 时仍是 `:FOREIGN` 占位；
  K1 不影响这条路径。
- **性能**：公式子树节点化后节点数变多。对策：`check-layout-perf` 已有 20k 行探针，
  K1c 加一条含公式的用例。

### 5. 不做

- 不做公式的富文本注解（颜色/字体）进节点；颜色仍由 `formula-ink` 在盒上表达。
- 不做跨公式的自动编号/引用（留给 `eikonal.math` 的编号层）。
- 不在本项里改 TeX 排版算法；K1 只改「文档怎么表示公式」。
