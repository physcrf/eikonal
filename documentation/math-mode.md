# 数学模式（Math mode）

> 状态：current（交互/所有权）；详细节点设计见
> [formula-nodes.md](formula-nodes.md)（design）。最后核对：2026-12-11。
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
- `Enter` 是「打完这块公式、在它**后面**换行」，换行节点不会插到公式前面。
- 结构选区：`C-c C-@` 设/取消锚点，`C-c C-A` 全选当前父节点内容格，
  `C-c C-+` 追加选区；`C-c C-a/x/v` 子式 copy/cut/paste。
- 公式内 `C-c C-i` / `C-c C-t` / `C-c C-k` / `C-c C-l` 分别委托 math 的
  insert / type / delete / last。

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
  [formula-nodes.md](formula-nodes.md) §0）。

## 7. 验收

以探针输出为准（不在这里手抄固定条数）：`check-formula-nodes`、`check-formula-input`
（结构编辑/键入/撤销）、`check-rd1-formula`（键入/删除的 layout/refresh p50/p95；
当前 refresh 红是因为整页复用开关临时 NIL，见 [probes/README](../dev/probes/README.md)）。
改了对象/公式路径，再跑 `check-caret-*` 里与 inline object 相邻的项。

## 8. 相关

- [formula-nodes.md](formula-nodes.md)：公式节点/公式树的详细设计与落地阶段
- [eikon-mode.md](eikon-mode.md)：`.eikon` 页面格式与键位（§4）
- [rich-text.md](rich-text.md)：inline-object 框架
- [caret.md](caret.md)：document 光标格与对象边界的让步
- [tables.md](tables.md)：单元格里的公式（同为 inline-object）
- [model-and-interaction.md](model-and-interaction.md)：统一词汇/不变量
