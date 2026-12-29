# 数学模式（Math mode）

> 状态：current（交互/所有权）；最后核对：2026-12-30。本文是数学模式的可写真相：它和 document 节点、
> 公式树、光标各自拥有什么。跨主题词汇见
> [model-and-interaction.md](model-and-interaction.md)。

## 0. 一句话

**数学模式是在一个公式 `inline-object` 上打开的编辑模式：document 只看见一个节点，
公式内部的结构光标属于 math 的 edit-state，不是 document 位置。**

## 1. 三层与所有权

| 层 | 是什么 | 位置/真相 |
| --- | --- | --- |
| document | 一个 `inline-object`，kind `:math-formula` | document 位置只指到整个公式（缝隙在公式左右），一个节点、一个盒 |
| 公式树 | `formula-expression`（`formula-tree` / `math-*` 语义节点） | math 的 edit-state `path + offset`；结构选区/子式地址 |
| 模式/交互 | `.eikon` 的 math 输入（eikon-mode） | 键位、结构光标、聚焦底色、候选/模板 |

两套位置不可混：document 的 `path + offset` 停在公式对象，math 的 edit-state
在公式树内部；不要把结构光标塞进 document caret。公式排版结果是
`formula-box`（TeX box），文档级断行把它当一个断点单元。

| 关注点 | 拥有者 | 不允许 |
| --- | --- | --- |
| 公式作为文档内容 | document（`inline-object` + 事务） | math 直接改 document 树 |
| 公式内部结构 | math 的 `formula-tree` / edit-state | document 为子式建节点/位置 |
| 结构光标/选区 | math 的 edit-state（`INLINE-OBJECT-EXTEND-SELECTION`） | 复用 document caret cell |
| undo/历史 | document object-edit epoch（有 session 时） | math 维护第二套历史（无 session 的预览才允许本地栈） |
| 键位/进入退出 | eikon-mode | 其它模式偷偷绑定 |

## 2. 进入与退出

- `C-m` 插入 inline 公式，`C-M` 插入 display 公式（同一个
  `EIKONAL.MATH:INSERT-FORMULA-AT-CARET`，只差 `:style`）；`C-c C-m` 插入空公式
  并进入。
- 在公式上 `C-c C-e` 进入结构编辑；公式内 `C-c C-q` 退出，`C-c C-]` 把光标放到
  公式**后面**；区域内再按 `C-m` 退出，落在公式末尾。
- 方向键在子式之间走（左右按版面，上下走分子/分母）；**到边就退出**（分式分母先
  回到分式本身，再按一次才退出）。光标在公式左/右侧时按左右键会重新进入，从哪边
  进落在哪边。GUI 方向键走 `INLINE-OBJECT-MOVE` → `FORMULA-EDITOR-MOVE`，到边
  deactivate 后由 document 光标接管左右、上下改走 document 纵向移动；focus 的
  `:token` 只服务结构格单位。
- `Enter` 是打完公式后在它**后面**换行，换行节点不插到公式前。
- 结构选区：`C-c C-@` 设/取消锚点，`C-c C-A` 全选当前父节点内容格，
  `C-c C-+` 追加选区；`C-c C-a/x/v` 子式 copy/cut/paste。公式内
  `C-c C-i/t/k/l` 委托 math 的 insert/type/delete/last。
- 普通键入按 TeXmacs 数学键盘语义：开定界符 `(` `[` `{` `|`（含中文输入法的
  全角形式）自动配成 FENCE 并进入内容格，闭定界符跳出；选区上按开定界符、`^`、
  `_` 或二元算符会把选区包进新结构。显式结构入口：`M-f` 分数、`M-s` 平方根、
  `M-t` 表格；`/` 与 `\` 是字面字符。脚本/取反：`M-a` 上脚本、`M-b` 下脚本、
  `M-n` 取反；选区上会包住整个选区，焦点落在新结构的空槽/内容里。

键位总表见 [eikon-mode.md](eikon-mode.md) §4。

## 3. 与文档光标的边界

- document 光标**不进入**公式内部，只在公式左/右侧缝隙；左右键在对象边界跳过整个
  对象，除非对象自己接管（math 的结构编辑）。
- 结构光标在公式内部走，不产生 document 位置；退出时 document 光标落在公式前/后。
- 公式的聚焦/选区绘制由 math 的盒与结构光标负责；document surface 不画方块光标
  覆盖它（`inline-object-caret-p` 的让步，见 [caret.md](caret.md) §5）。
- 公式 object-edit 会让所在段落失效（`NOTE-DOCUMENT-OBJECT-EDIT`），但 document
  位置/事务仍是权威；连续键入合并成一条 undo。

## 4. 排版与限制

- inline 公式走 TeX 文本样式（小一号、上下标贴边）；display 公式独占一行并居中，
  离开后按 Enter 新建的行回到左对齐。display 编号是排版产物（按文档顺序生成），
  不写进 document；聊天投影不打开编号。公式盒/结构光标/候选框位置由
  `formula-box` 与 math 呈现层给。
- 整盒是一个断点单元；子式参与断行已实现但**开关默认关闭**
  （`eikonal.math::*formula-subformula-breaking-p*`），等真实窗口事件循环验收。
  公式内部不是 document 位置，任何 document 级的「进子式」操作都需要 math 的
  edit-state。公式树由固定构造器集合构成；缺包/未知公式按原子或占位降级。
- 无 session 的预览/测试用 math 本地 undo 栈回落；有 session 时以 document undo
  为准。
- 希腊字母绘制前统一换成 LM Math 的数学斜体码点；`mu` 的两个码点 U+03BC 与
  U+00B5 都落到 U+1D707。符号码点别名规则见附录 A。
- **TeXmacs 键位尚未覆盖**：`M-O`（算符）未绑定；`M-f`/`M-s` 之后的 Tab 变体循环
  （`tfrac`/`dfrac`/变体根）未实现，当前 Tab 只循环字母和乘号变体。
- 探针：`check-formula-nodes`、`check-formula-input`、`check-formula-undo`、
  `check-formula-inline`、`check-rd1-formula`；改对象路径再跑相邻的 `check-caret-*`。

## 5. 编辑 cell、caret 与删除意图（ME1 2026-12-25；ME2 2026-12-27 补角色/gap 口径）

- **节点角色（ME2，2026-12-27）**：`nodes.lisp` 的 `formula-node-editing-role` 是唯一
  分类入口：`:char-atom`（number/variable/symbol）、`:text-atom`（TEXT/UPRIGHT）、
  `:empty`、`:literal-delimiter`、`:operator-head`（BIG/命名算符/limits 算符）、
  `:container` 与 `:metadata`（SPACING/MID/REF 及 metadata 参数）。节点类、路径叶、
  cell、替换格与 source box 消费都从这张表派生；新增节点类没有角色时覆盖探针失败。
  `formula-content-leaf-paths`、path 有效性、`formula-atomic-value-p` 的旧 cons 分支
  与节点形态同口径。
- **cell 身份**：可停 cell 是 `formula-cell-paths` / `formula-cell-value-p` 的集合。
  TEXT/UPRIGHT 的包装节点是 cell/leaf，字符串参数只是 payload，不是 cell 或 caret 路径；
  literal delimiter 也是原子格（整叶删除、offset 0 替换）。算符节点本身不是 cell，只有
  头格 `(PATH 0)` 是 cell/替换 owner，由既有 `formula-operator-head-cell` 协议给出：
  BIG/命名算符头格清整个算符并保留 body。不要另立第二套 cell/owner 本体。
- **caret**：math edit-state 的 caret 是 `path + offset + 边界 affinity`。多字符文本叶用
  字符 offset；单字形算符没有格内 offset，左右两端由 `atom-caret-start-p` 区分。
  document caret 的 `side` 是另一层协议，不能与 math affinity 混用。
- **gap / 删格后的输入（ME2）**：删格、塌缩或整格删除后，caret 是删口的 **gap**，
  不是“下一格左缘的 cell focus”。gap 记录父序列路径、格下标与 virtual 标记：
  真实序列的 gap 在剩余格之间；序列只剩一格或公式根是单格时，它是 `virtual` 的一格
  虚拟序列，只有真正放入第二格时才物化为 `math-sequence`（页面仍不保存单格 seq）。
  删首/中/末格分别把 gap 放在剩余序列开头/删口/末尾，剩余格保持原路径。
  在 gap 上键入内容字符（字母、数字、符号表字形，以及 `\`、`/`、`, ; : ?` 这类字面
  字符）：先物化一个新 cell（下一格是 `(EMPTY)` 时原地填槽），再走现有键入路径，
  **不替换下一格**；下一格类型（变量、标识符、数字、TEXT/UPRIGHT、算符、复合格）不
  影响判定。结构键先在 gap 落新格，再按该格走原有结构语义；粘贴同样先物化 gap 格。
  空格/Tab 不消费 gap；Backspace/Delete/方向键先离开 gap 落到锚点格对应边，再走原
  语义。gap 在点击/聚焦新格、退出、undo/redo、选区改写、错误恢复和外部 document
  caret 移动时清除。
  序列的格数、塌缩与物化都按角色表过滤 SPACING 等 metadata，不直接数原始参数。
- **删除意图（作者 2026-12-25 确认 A：按命令意图）**：
  - Backspace / Delete / 整格选区删除 = 删内容；C-k / cut = 留槽；FRAC/SUP/模板永远留
    `(EMPTY)`。
  - 变元序列（LIST）的内容格删空即摘格；literal delimiter、TEXT/UPRIGHT 整叶同理。
    删到只剩一格时塌成该格，不生成空 LIST；本身只有一格时清空仍留一个 `(EMPTY)`。
  - BIG/命名算符头格清成 `(EMPTY)`、保留 body，不按普通序列格摘掉。
  - 空公式根 / 空自动配对 fence 上 Backspace 仍删整个对象/环境。结构删除、C-k、cut
    各算一步 undo；连续键入/删除按现状合并。
- **no-box cell**：HPHANTOM / VPHANTOM / SMASH 的后代是显式无可见盒的 cell（TeX 语义
  本就是丢宽度、高度/深度或墨迹）；其余 canonical cell 必须有真实或合成的 source box。
- 数学编辑测试不设新门禁，按各测试文件头命令手动复跑；完整检查与数字见 ME1
  历史提交（工作记忆任务页已按规则删除）。

## 附录 A：公式节点与页面方言

- `eikonal.math:formula` 通过 `api:document-object-kind` 回答 `:math-formula`，
  kind 由 math 包加载时注册；文档里包在 `doc:inline-object` 中（一个节点、一个盒）。
  内容在 `formula-expression`，排版结果在 `formula-box`。
- 有 document session 时，**打字和结构命令都走原地 object-edit**
  （`NOTE-DOCUMENT-OBJECT-EDIT`，`:key` 合并连续键入，document undo 是权威历史）。
  仍换对象的只有 presentation replace / `formula-replace-in-document` /
  `formula-commit-edit` 等显式 API。无 session 的预览保留本地 undo 栈。公式内
  光标/结构选区由 math 的 edit-state path/offset 表达。
- **页面方言**：`.eikon` 里公式原子是字符，不再写 `(var "a")` 或 `math-literal`。
  `#\a`/`#\E`/`#\ε` 是 `math-variable`；`#\=`/`#\†`/`#\∞`/`#\∑` 是 `math-symbol`，
  class 由码点反查（`symbol-index.lisp` 的 `*SYMBOLS-UNICODE*` / `*SYMBOLS*` /
  `*EXTRA-SYMBOLS*` / `*BIG-OPERATORS*`）。`"sgn"` 是多字符变量；字面文字写
  `(text "…")`，间距 `(spc :thin)`，直立符号 `(uprt "…")`；正体算符
  `(op "sin")` / `(lim "lim" #\n)` / `(app "sin" #\x)`，名字是字符串；大算符
  `(big #\∑ #\k)`。字符变量不 intern（`math-variable-origin` 为 NIL），避免符号表
  膨胀。常用算符是读端别名（`(sin x)` = `(app "sin" x)`，`+function-alias-names+`）。
  写端与读端一一对应，`write → read → write` 逐字相同；页面不登记 `var` /
  `operator` / `operator-limits` / `application`，写它们得到占位。
- **符号码点别名**：同一符号名可以登记多个码点。`mu` 同时有 U+00B5（微符号，
  TeXmacs 旧写法）与 U+03BC（希腊小写 mu）；`symbol-name-of-code` 对两者都答
  `mu`，`symbol-code-of-name` 对 `mu` 答 U+03BC，`#\μ` 与 `#\µ` 都反查到 `mu`。
  生成器 `dev/tools/generate-symbols.py` 与 `generate-symbols-unicode.py` 为码点不在
  希腊区的希腊字母名补上希腊区码点，并按 `(name, code)` 排序使希腊区码点成为规范项；
  旧文档里的 `µ` 仍照排。探针 `code/math/tests/check-greek-italic-codepoints.lisp`
  锁定这些规则。
- 标识符：未知多字母名字 intern 成大写普通符号（落 root form 的包，默认
  `CL-USER`），单大写字母用 keyword 保留大小写；该方向待产品取舍。
- `formula-break-pieces` 把顶层 `seq` 按二元/关系算符切成断点单元（算符留行尾），
  core 侧有 `inline-object-break-pieces` / `paint-inline-object-piece` /
  `typeset-object-piece-box`；开关见 §4。
- 往返保真：只有被事务改到的子式重新生成，未改子式保持 `eq`，段落缓存只失效被改
  对象所在段。缺 `eikonal.math` 时页面公式是 `:FOREIGN` 占位。
- 不做：公式富文本注解进节点（颜色仍由 `formula-ink` 在盒上表达）；跨公式自动
  编号/引用；改 TeX 排版算法。
