# eikon 模式（`.eikon` 全量文档）

> 状态：current；最后核对：2026-12-16（PF1.4：写端产 `(preamble …)` 新格式；旧 `;;;` 读路径 PF1.5 删；导言命令 `:commands`）。
> 实现：`../code/eikon/`（UD3 起并入 core，系统名 `eikonal.eikon` 保留）；
> eikonal 核心只提供 document / session / 页面 codec 框架与文档格式注册表。

## 0. 一句话

`.eikon` 是 eikonal 自己的全量文档：**一棵 document tree 是内容真相**，写成一个
可运行的 Lisp 页面；可以放富文本、公式、图片、链接、嵌入文档和块。模式、格式与命令
由 core 的 `eikonal.eikon` 文档系统提供；eikonal 核心自身不硬编码 `.eikon` 这个后缀。

`.eikon` 与 `.md` 是同一套 document 模型的两种 codec，不是两套模型；差异在
mode / capabilities / view。

## 1. 页面格式（v1，PF1）

`.eikon` 是**页面**，不是任意可执行文件：只有登记过的页面操作符会运行。文件由四个
纯文本段组成，第一段必须是导言：

```lisp
(preamble :version 1
          :requires ("eikonal.hyperlink" "eikonal.image" "eikonal.math")
          :style generic
          :title "First-Order Parquet Calculation"
          :commands ((H_S (sub (accent :hat #\H) #\S))))

(definitions
  (quartic (image "figs/quartic.png" :width 640)))

(document
  "text"
  (math ...)
  (image ...)
  (link ...)
  (embed :path "chapter.eikon")
  (block :heading (list "Title") :attributes (:level 1)))

(pagedata
  (spectrum-png :png "iVBOR…")
  ;; PF1.7：可选的 zlib 压缩；PAYLOAD 是 zlib 字节的 base64。
  (payload-2 :png "eJz…" :compression :zlib))
```

- `preamble` 必须第一个；`definitions` / `document` / `pagedata` 各**至多一次**，
  顺序任意；`document` 恰好一个。求值顺序是 definitions → pagedata → document
  （与文本位置无关，所以数据段可以压在文件末尾）。
- 导言是托管区：`:version` 必须是 1，`:requires` 是 ASDF 系统名字符串表；
  `:style` / `:title` / `:read-only` / 未知键进 `document-fields`。写端按规范形式
  重排（requires 重算、键排序），注释不保留。
- **导言命令**（`:commands`）：像 LaTeX 的 `\newcommand`，每个条目是
  `(NAME BODY)` 或 `(NAME (PARAM…) BODY)` 的页面级模板。零参数命令在正文里可以
  直接写成符号 `H_S`，也可以写调用形式 `(H_S)`；带参数写 `(hat #\H)`。参数先按
  页面规则求值，再替换进模板，模板本身仍只走同一个白名单解释器。命令名不能占用
  已登记的页面操作符、`quote` / `list`，也不能重名；参数个数不对、直接/间接递归
  展开都会落 `:runtime-error` 占位。命令体里的 provider 即使命令当前没被正文用到，
  也计入写端的 `:requires`；保存时正文写的是**展开后的**页面形式，`:commands`
  定义留在导言里。
- **正文不写包前缀**：命名空间 = 核心格式词汇 + `:requires` 里 provider **登记过的
  页面操作符**（不是整包导出）。两个 provider 登记同名不同符号时报
  `page-operator-conflict`。限定名写法照旧可读。
- `definitions` 已落地（PF1.3/1.4）：`(definitions (NAME EXPR)…)` 在 pagedata 之后、
  document 之前求值，`(definition NAME)` 取站点拷贝（对象走 MAKE-LOAD-FORM 重建），
  同一模板用在两处不会共享实例。写端把定义表和引用写回：正文里与定义值结构相等的
  元素写 `(definition NAME)`，不再展开成完整对象。
- `pagedata` 已落地（PF1.2）：base64 与 `#(...)` 两种编码都读成字节，
  `(data-ref NAME)` 取 payload 拷贝；写端把嵌入图片的字节按内容去重写进
  `(pagedata …)`（base64），正文写 `(image (data-ref NAME) …)`。
  **PF1.7**：条目可带 `:compression :zlib`（zlib/RFC 1950，和 PDF 的
  `/FlateDecode` 同一个信封），此时 PAYLOAD 是 zlib 字节的 base64/字节向量。
  写端默认 `eikonal.page:*page-payload-compression*` = `:auto`（payload ≥1 KiB
  且至少省 2% 才压，旧格式条目字节不变）；`nil`/`:none` 关，`:zlib` 强制。
  读端只看条目里的声明，不看这个变量；坏 zlib 报 `page-data-corrupt`。
- **数据表自求值**（PF1.0）：CAR 不是「非关键字符号」的表按数据解释，
  `(:level 1)`、`("eikonal.image")` 不再是函数调用；`:attributes (:level 1)` 因此
  能载入。未知**符号**开头的表仍按未登记操作符落占位，不会静默变数据。
- 旧 `;;;` 注释头从 PF1.5 起**不再接受**（`page-preamble-missing`）；旧笔记用
  `tools/migrate-page-preamble.py`（PF1.6）一次性迁移。
- 页面包保持存活，`'a` 这类 quote 符号的身份不会丢；`(var "a")` 的字符串身份仍是
  canonical 写法。
- 页面写法一律用短名：`document`、`block`、`math`、`image`、`drawing`、
  `link`、`citation`、`pdf`、`tex`、`embed`、`figure`、`xref` 等。
  Lisp 侧保留 `HYPERLINK`、`CROSS-REFERENCE`、`EMBEDDED-DOCUMENT`、
  `PDF-IMAGE`、`TEX-BLOCK` 等构造器，但它们不是页面操作符；旧页面名读入后按
  未登记操作符落占位（`.eikon` 没有历史兼容层）。

- **原子是字符**（方言 2026-12-04）：`#\a` 是变量（字母），`#\=`/`#\+`/`#\†`/`#\∞`
  是带 TeX spacing class 的符号原子；多字母标识符写字符串（`"sgn"`）；字面文字写
  `(text "and")`。eikonal 不维护 TeXmacs 式可计算的公式语义，公式就是排版对象：
  `(seq #\a #\= #\b #\+ #\c)` 里的 `=`/`+` 只带
  TeX 的 Rel/Bin spacing class，不建立 relation/infix 分组；`a = b = c` 就是
  两个 `#\=` 字符，没有链式解析。数字直接写（`1`、`2.5`）。
- 正体算符三类，名字是字符串：`(op "sin")`（名字单独）、`(lim "lim" #\n)`
  （下方上下限，尾随 NIL 省略）、`(app "sin" #\x)`（名字 + 参数）。直立数学符号用
  `(uprt "d")`，叙述性文字用 `(text "and")`，间距用 `(spc :quad)`。
- **常用算符有别名**：`(sin x)` == `(app "sin" x)`，`sin cos tan cot sec csc
  sinh cosh tanh arcsin arccos arctan log ln exp sgn tr det Re Im dim ker` 都可以直接
  带参数写。别名只影响读入：写端仍只写规范形式 `(app "sin" …)`，所以同一形状之后
  仍是唯一形式（读→写会归一，不会抖动）。
- 只有真正影响版面的结构才分组：`(frac a b)`、`(radical x)`、`(sup x 2)`、
  `(sub #\x 2)`、`(fence :paren #\x)`、`(big #\∑ #\k)`（大算符第一参数收字符，也收
  `:sum` 这类名字；单个 `#\∑` 只是小号 Ord 符号）。`/` 是普通斜杠字符；要
  堆叠分式写 `(frac …)`，不要期待 `/` 自动变分式。
- 写端把编辑器里的 infix（加减乘）节点展开成这种平坦序列（同样的字符、同样的
  顺序），所以保存后的页面不会再有 `(+ …)` 包装。relation 节点 2026-11-29 已整个
  删除：编辑器里键入 `a = b` 直接就是平坦序列，没有关系分组。
- requires 里缺失的 provider 不 import：正文里的无前缀符号会 intern 到页面包，
  解释器按未登记操作符处理成占位（页面只读），不会崩。

> **2026-11-25 MC1**：公式已从 quoted list 改成构造器 + `math-*` 语义节点
> （MC1a/MC1b），页面 import 已落地（MC1d）；`big` 是算符原子、上下限走
> `sub`/`sup`，积分体是 `seq` 里的兄弟。**旧 quoted-list 页面不再隐式解析**：
> `math`（`make-math-formula` 的页面短名）只收节点，
> 旧 quoted-list 页面直接得到占位（页面只读）；
> 不保留迁移入口/兼容层（.eikon 格式没有历史债务）。

- 读：真 CL reader 逐形式读（缺包时按需建空壳、读完即删）→ 白名单解释
  `eval-page-form`；未登记操作符不执行，参数也不求值；正文在 `(preamble :requires …)`
  对应的页面命名空间里读，页面包保持存活；
- 缺 provider / 未登记操作符 / 运行时失败 → `placeholder-object`：行内显示 `?`，
  整段显示源码，纯文本投影与保存写回源码；页面默认只读；
- 写：节点 → 页面元素 → 可运行形式；页头 `eikonal-requires` 从内容推导，
  遇到未登记操作符在写盘时报错；对象用标准 `make-load-form`；
- 块：`:block` 页面元素，block kind/children/attrs 在节点上；
- 不保留旧公式/旧页面的迁移入口：`.eikon` 只认当前节点形式；quoted-list
  页面直接报错成占位，格式没有历史兼容层。
- 版本：只认 `eikonal-version: 1`；没有页头、缺 `eikonal-requires` 或版本不是 1 都拒绝。
  不保留更早的 v1/v2/v3 分支；
- 只读：`;;; eikonal-read-only: t` 进 session 的只读门；页面里出现占位时也默认只读；
- 原子写：同目录临时文件 + rename，保留权限位与符号链接；写失败旧文件不动。

**旧 `.eik` 后缀已于 2026-11-14 退役**：不再登记为文档格式，不再有只读 legacy 分支。
旧文件按普通纯文本打开；要恢复对象结构，把文件改名为 `.eikon` 再打开（不自动改名）。

## 2. 注册与分派

- 核心 `eikonal.base` 提供 `register-document-format` / `document-format-for-path`
  与 `tree-document` 基类；不硬编码任何具体后缀。
- `eikonal.eikon` 加载时注册：
  - 类型 `"eikon"` → `eikon-mode`；
  - reader `eikon-document-load`、writer `write-eikon-document-to-stream`、
    serializer、form-function；
  - `define-file-type ("eikon")`。
- 打开/保存按后缀分派；没有注册的后缀走纯文本。
- 卸载时 `unregister-eikon-format` 摘掉格式与文件类型；不承诺热卸载 ASDF 代码。

## 3. 模式与 session

`eikon-mode` 声明：

```text
:text.edit :text.markup :selection :copy
:inline.link :inline.image :inline.object :object.edit
:block.heading :block.list :block.quote :block.code :block.table :block.edit
```

- 所有编辑走 `session-edit` / document 事务；不允许的操作在开事务前拒绝；
- 主编辑区用 `:tree` backend 的 document surface；
- `C-x C-v` 在 line view（只读源码）与 surface 之间切换，回 surface 复用同一棵树；
- 每个窗格独立 session / view state / 撤销归属。

## 4. 命令与键位

| 键 | 命令 |
| :--- | :--- |
| `C-m` | 插入行内公式（`:style :inline`）并进入输入（math） |
| `C-M` | 插入 display 公式（`:style :display`）并进入输入（math） |
| `C-c C-m` | 插入空公式并进入输入（math） |
| `Tab` / `Shift-Tab` | 公式输入中：焦点在单个字母上时展开/循环字母变体，在乘法式操作数里循环 `*`/`times`/`ast`/`cdot`/`star`；否则跳到下/上一个空槽 |
| `C-c C-]` | 退出公式输入（光标放到公式后） |
| `M-f` / `M-s` / `M-t` | 公式输入中：插入分数 / 平方根 / 2×2 表格（TeXmacs 式结构入口） |
| `M-n` / `M-a` / `M-b` | 公式输入中：取反 / 上脚本 / 下脚本（TeXmacs 式结构入口） |
| `C-c C-\` | 按键入前缀补全公式符号名（重复按循环） |
| `C-c C-;` | 从补全列表选择并插入公式模板 |
| `C-c C-'` | 从补全列表选择并插入公式符号 |
| `C-c C-|` | 按当前前缀弹出图形符号菜单并插入 |
| `C-c C-}` | 弹出按类别分组的模板调色板 |
| `C-c C-@` | 在任意子式上设置/取消结构选区锚点 |
| `C-c C-A` | 选中当前父节点下的全部内容格 |
| `C-c C-+` | 把当前选区加入附加选区（多段选择） |
| `C-c C-a` / `C-c C-x` / `C-c C-v` | 公式子式 copy / cut / paste（有选区时按范围） |
| `C-c C-e` | 编辑当前对象；公式内进入结构编辑（退出用 `C-c C-q` / `C-c C-]`） |
| `C-c C-l` | 插入/编辑链接（link） |
| `C-c C-i` | 插入图片 / 编辑 alt（image） |
| `C-c C-d` | 插入嵌入文档 |
| `C-c C-o` | 打开光标处的链接/对象/嵌入文档 |
| `C-c C-t` | 表格：插入/切换单元格（模型/导航见 tables.md） |
| `C-c C-h/j/q/k` | 章节标题（自动编号，级别 1）/列表/引用/代码 |
| `M-1` / `M-2` / `M-3` | 插入 section / subsection / subsubsection（自动编号） |
| `C-x C-s` | 保存 `.eikon` |
| `C-x C-v` | line view ↔ surface |

`C-c C-h` / `M-1` 插入一级章节标题，`M-2` / `M-3` 分别插入二、三级标题，都会
提示标题文字。eikon-mode 下标题按层级自动编号
（`1`、`1.1`、`2`…，编号不写进文档）；`M-x heading-promote` / `heading-demote` /
`heading-set-level` 改级别后重新编号，`C-c TAB` 折叠/展开该章节。

数学模式的进入/退出、结构光标与 document 光标的边界统一记在
math-mode.md；这里只列 eikon 的键位。

`C-m` / `C-M` 是同一个插入路径（`EIKONAL.MATH:INSERT-FORMULA-AT-CARET`）的两个
数学样式：`C-m` 走 `:style :inline`（TeX 文本样式：小一号、上下标贴边），`C-M`
（Ctrl+Shift+m）走 `:style :display`。两者都仍是一个 `inline-object` 节点、都直接
进入公式输入；只在 eikon 模式的文档 surface 上生效，别的模式/窗格里这两个键不动。
display 公式独占一行并居中，离开后按 Enter 新建的行回到左对齐。

公式里普通键入的定界符默认自动配对（`(` `[` `{` `|`，含全角形式），这是
TeXmacs 数学模式的默认；`/` 和 `\` 是字面字符，分数用 `M-f`、根号用 `M-s`、
表格用 `M-t`。

插进去的是一块**行内小区域**：空公式的盒撑到 1.2em × 0.7em，聚焦时铺一层主题的
很浅的聚焦底色 + 结构光标，看得出来「这里在打数学」；不再画整块公式的焦点边框，
空公式用更强的 region 底色。
进去之后：方向键在子式之间走（左右
按版面、上下换分子/分母），**到边就退出**（分式分母先回到分式本身，再按一次才退出）；光标停在公式左/右侧时按左右键会重新进去
（从哪边进落在哪边的格）。区域内再按 `C-m` 退出，光标落到公式末尾；按 `Enter` 是
「打完这块公式、在它**后面**换行」（换行节点不会插到公式前面），用户 2026-11-22。

公式输入中普通方向键按子盒中心在子式之间走（到边退出公式；分式分母先回到分式）；`(TEXT "...")`
叶内左右按字符走，可直接插入/退格；连续插入合并成一条 undo。`C-c C-q` 退出
结构编辑；`C-c C-]` 才把光标放到公式后。不在公式里时 `C-c C-q` 是插入
引用块。`C-c C-e` 在公式上进入结构编辑，不能再用它退出。`C-c C-i` / `C-c C-t` / `C-c C-k` /
`C-c C-l` 在公式里分别委托 math 的 insert / type / delete / last。

`M-x eikon-save-as` 另存为新的 `.eikon`；`M-x eikon-import-document` 把另一个
`.eikon` 的内容铺平插入（不保留引用）。

## 5. 嵌入文档

`embedded-document-object` 保存 path / title / read-only，首版按引用：

- 显示文件名与只读预览；
- 目标缺失或包缺失 → 占位框 + 原因；
- 保存只写引用，不内联整页；
- `C-c C-o` 在独立 surface 打开。

## 6. 文件身份与只读

- 内容真相是 tree document；保存后更新路径与落盘页面快照；
- 「改没改」看撤销历史位置（BK1 P0 起 O(1)：保存时的栈顶/编辑数/对象 epoch），
  不是字符串，也不在热路径重算整份页面形式；审计仍可深比页面形式；
- 只读来源三档：页面 header（`tree-document-read-only-p`）、文件权限（`chmod -w`）、
  页面里出现占位（缺 provider / 未登记操作符 / 运行时失败；见 §1）。
- 另存成功后清只读 header，用户可以继续编辑；
- 旧 `.eik` 不再进入这套分派。

## 7. 规模（BK1 P0 + EL1，2026-11-26）

文件页面默认整份读入/整篇排版；BK1 P0 加守卫与 O(1) 热路径，EL1 P1/P2 加行索引 +
惰性盒、增量几何复用与流式页面写。

- **打开尺寸分档**：`*TREE-DOCUMENT-SMALL-SIZE-LIMIT*` 4MiB（small，现行整篇路径）、
  `*TREE-DOCUMENT-OPEN-SIZE-LIMIT*` 48MiB（可编辑上限；环境变量
  `EIKONAL_OPEN_SIZE_LIMIT_MB` 可覆盖，NIL 关闭）、`*TREE-DOCUMENT-LARGE-SIZE-LIMIT*`
  48MiB（large 档上限，与打开上限同值）。`TREE-DOCUMENT-LOAD` 在解析前发
  `DOCUMENT-TOO-LARGE`；>48MiB 走只读源码分页（64K 一页，可读完整文件，缓冲区只读
  不可保存），不是把 48MB 塞进排版器。
  4–48MiB large 档默认可编辑（20MiB 多段页打开 1.9s、滚动 3ms、改一段 36ms；
  40MiB 中文多段页实测载入 0.46–0.51s、首排 5.21–5.34s、RSS 约 282–291MB，1GB 堆，见
  [typesetting.md](typesetting.md) §5）。
  单段 >16Mi 字符或 >1Mi CJK 字符走只读分页；惰性盒阈值已降到 1.5Mi 字符，
  40MiB 中文多段页会走惰性路径。超限页首次打开只给前 16K 字符的预览摘要；
  `M-x open-raw-source` 默认只读 2M 字符。
  EL1 P4 的决定：**50MB 只读**（不做懒脊），50MB 页打开实测 28ms；只读视图走
  源码分页（`M-x source-pager-next-page`/`-previous-page`/`-goto-percent`，
  `M-x source-pager-search` 可搜文本并翻到命中页，20MB 末尾 280–305ms）。
  源码分页是分页查看，不是连续滚动/行号/布局跳行。
- **元素数守卫**（EL1 §3.1 第二道）：文件字节在可编辑档内，但载入后顶层元素 >20 万或
  节点总数 >40 万时发 `DOCUMENT-TOO-COMPLEX`，同样转只读预览。阈值是
  `*DOCUMENT-MAX-TOP-LEVEL-ELEMENTS*` / `*DOCUMENT-MAX-NODES*`。
- 基线脚本 `dev/bench/eikon-large.lisp`（4/10/20/25/50MiB；不进 quick/full 门禁），
  数字见 EL1 §1.1。
- **`modified-p` 热路径**：保存时记撤销栈顶事务、它的编辑数、对象编辑 epoch 与
  revision；`TREE-DOCUMENT-MODIFIED-P` 先比 revision，再比这些 O(1) 标记。撤销回保存点
  会回到同一事务对象，所以「改了再撤回去」仍算没改；继续打字并进栈顶事务会改变编辑数；
  公式/链接/引用的原地编辑由 epoch 兜住。按顶层块分栈的脏集合由 BK1 P2 落地
  （include 按章保存）。
- **autosave**：`+AUTOSAVE-MAX-CHARACTERS+` 24M 字符；页面保存已流式写（EL1 P2，
  4.26MiB 保存 80ms），autosave 快照仍是整串序列化。
- **外部改动检测（L8）**：tree 页面在载入/上次保存成功时记下盘上文件的
  `file-write-date` 与字节数；`TREE-DOCUMENT-SAVE` 写盘前比较，外部改过就停在
  `DOCUMENT-SAVE-CONFLICT` 上，默认**不静默覆盖**。恢复项 `:overwrite`（显式覆盖，
  M-x `document-save-overwrite`）与 `:cancel`（保留磁盘版本，`C-x C-r` 重读）。
  另存到新路径不做这项比较；没有路径的临时页跳过。
- **载入去重**：主窗格已经显示同一路径的 tree 页面时，`OPEN-PATH` 切回原 session，
  不重读（重读会丢掉未保存改动）。缓冲区的去重仍走 `FIND-BUFFER-FOR-OBJECT`。

2026-11-26 本机实测（SBCL 2.6 / 离屏 frame / 1GB 堆；原 `dev/audits/check-eikon-scale.lisp`
25 项全绿；该审计已随 2026-11-23 审计收缩退役）：

| 场景 | 结果 |
| :--- | :--- |
| 25MB / 50MB `.eikon` 超限 | 不解析、进程存活；只读源码分页打开 **35ms / 28ms** |
| 20MiB / 2 万段可编辑 | 打开 **1.9s**、RSS +183MB、滚到中段 **3ms**、改一段重排 **36ms** |
| 4MB tree 页面 `modified-p` | 修改前后都 **<0.001ms/次**（与页面大小无关） |
| 4MB 页「改了再撤销」 | 不算改；重做又算改 |
| 20MB autosave 快照 | 写/读 190ms，长度一致 |
| 同路径再打开 | 同一 session，revision 不变，改动还在 |

2026-12-04 中文/40MB 补测（SBCL 2.6 / 1GB 堆 / 固定度量，`dev/bench/eikon-large-cjk.lisp`）：

| 场景 | 结果 |
| :--- | :--- |
| 40MiB 中文多段（1,400 段 × 10k 字） | 载入 0.46–0.51s、首排 5.21–5.34s、280k 视觉行、RSS 约 282–291MB；走惰性盒；保存 69ms、autosave 快照 42MB/62–76ms |
| 40MiB 中文单段（13.9M 字） | 解析后由 CJK 单段守卫拒绝（0.4s），只读，不 OOM |

**中段键入（O1，2026-12-04）**：同一份 40MiB 多段页，段内键入 1 个普通字符不再拆
顶层节点（2,800 → 2,800），第 0/中/末段重排 p50 **99/114/109ms**（修前 5.04/2.54s），
末尾追加 78ms；p95 175–242ms 是整页 28 万行盒克隆 + GC 尖峰。顶层**结构**插入
（新增 text-run 节点）仍会平移后续段落的绝对 base，实测 2.95s，属已知边界（O2
条件项未做）。复现：`make large-edit-latency`（打印 `@@@ EIKON-LARGE-EDIT`）。

## 8. Style 与页头字段（BK1 P1）

- 页头 `;;; eikonal-style: <名>` 声明 style；旧页没有该字段按 `generic` 解释。
  声明了但系统没加载的 style：**只读打开**并提示，页头原文保留；`M-x eikon-load-style`
  按 `eikonal.eikon.<name>` 加载后重开（有未保存改动时不自动重开）。
- style 是数据，不执行页面代码：核心 `eikonal.eikon` 有注册表/继承/契约
  （`eikon-style`、`define-eikon-style`、`find-eikon-style`、
  `check-style-conformance`），`eikonal.eikon.generic` 是第一个 style 系统
  （heading 1–6、`1`/`1.1` 编号）。核心另有最小 `plain` 回退，只在 generic 未加载时
  用于打开/编辑，不写进页头。
- style 契约版本 `:contract` 与页面格式 `eikonal-version`、style 包版本
  `eikonal-style-version` 分开；契约 v1 由核心声明。
- 页头字段是**文档的**：已知字段（style/title/author/date/edition）进
  `eikon-document`（`eikon-document-field`，可 `setf`），未知 `eikonal-*` 字段原样
  保留、保存写回。字段只存字符串，不在这里做标题页排版。
- 页头字段是标题/作者/日期/版次的**唯一来源**。`:title-page` 生成块只表示“这里
  放标题页”，不再保存一份独立的 title/author 属性；新建书等入口也写页头字段。
  摘要、前言、致谢等富文本内容属于 document，不放进页头字段；摘要用
  `M-x eikon-insert-abstract` 插入为 `:abstract` 内容块。
- **文档标题带**：普通 `.eikon` 页（没有首块 `:title-page`、也没有同名首标题）在
  阅读面顶部显示只读标题带，由 `DOCUMENT-DISPLAY-TITLE` 从页头 `eikonal-title`
  派生；它画在内容原点上面、随正文一起滚动，不产生 document 节点、不写回文件、
  不参与编辑。首块 `:title-page` 或同名标题由文档自己显示标题时，标题带让位。
- 已接第一片：book style（level 1–3）、TOC/标题页生成块、style 切换、新建书
  （P3）；`:include` 见 §9。还没接的：编号规格仍是数据、排版仍用现有 1–6 表
  （P3 剩余）；大纲面板、TOC 页码、正文「第 N 章」标签。

## 9. Include 与生成块（BK1 P2）

- **`:toc` 目录**：`M-x eikon-insert-toc` 在普通 `.eikon` 文档顶部（有标题页时在其后）
  插入 `:toc` 生成块，深度取 style 的 `:toc :depth`；已有目录不重复插入，只刷新。
  条目带 `#标题锚点` 链接，点击跳转；保存只写声明，打开时按标题骨架重算。
- **`:include` 块**只在文件里存 `:path`（相对**包含它的文件**）和可选 `:title`，
  children 是加载后的正文。保存只写声明，绝不把正文摊进父页；`M-x
  eikon-insert-include` 插入声明，`M-x eikon-load-include-blocks` 手动重新加载。
- 打开页面默认自动加载顶层 include（`*EIKON-AUTO-LOAD-INCLUDES*`，T）；
  `*EIKON-INCLUDE-LOAD-BUDGET*` 与单章/全部卸载已在 P5 落第一片；把变量绑 NIL
  就是懒加载模式，未加载块显示「▶ include …（未加载）」占位。
- 加载状态是运行时的，不进文件：`:unloaded` / `:loaded` / `:missing` / `:cycle` /
  `:error`。缺文件、循环（加载栈里已有同一绝对路径）都变成**块级**占位 + 原因，
  整本书仍可编辑；这与「页面级 placeholder 整页只读」是两条策略。
- 保存：先写「已加载且脏」的 include 子文件，再写父页；未修改的章不碰（mtime 不变）。
  子页保留自己的页头字段/style/use。**按顶层块的脏集合**由事务提交/撤销/重做维护
  （`TREE-DOCUMENT-DIRTY-ROOTS`），块内编辑由 tree backend 记成顶层 block 的 replace。
- **生成块** `:toc` / `:title-page` 只存声明与显示属性，children 不落盘；内容由
  style 从大纲/页头算出（P3）。其中 `:title-page` 只读页头字段，不保存第二份
  title/author 元数据。`EIKON-HEADING-SKELETON` 给出「标题 + include」的有序骨架，
  已加载的 include 递归给出子章标题，供 P3 的 TOC/编号共用。
- 还没接的：include 内的嵌套块、save-as 时 include 路径随新目录重定位、跨章连续
  滚动/章级 undo/100 章全量加载（P5 剩余）、book style 的「只允许章级」命令层限制
  （P3 剩余；核心保持宽容）。

## 10. 验证

- `eikonal.eikon`：`check-eikon-format` / `check-eikon-mode` / `check-eikon-surface` /
  `check-sketch`（SK1：页面往返、惰性、逐帧、鼠标、键盘焦点）；
- 核心：`check-file-io` / `check-eikon-cross` / `check-api-surface`；
- 退役：`.eik` 不再有注册格式、不是 document 文件、不自动进 `eikon-mode`；
- 审计以脚本输出为准，数字不写死在这里。

## 11. 相关

- [document-model.md](document-model.md)：节点/事务/位置
- [document-contract.md](document-contract.md)：写路径与唯一真相
- [mode-system.md](mode-system.md)：mode / capabilities / session
- [package-index.md](package-index.md)：五个可安装包

## 12. 引用、图与文献（XR1，2026-11-27）

页面可写：

```lisp
(xref "eq/one")                       ; 指向公式/节/图/表/citation 的交叉引用
(figure "fig.png" :caption "Bands" :label "fig/bands")
(block :table (list ...) :attributes (:caption "Params" :label "tab/p"))
(eikonal.ebib.page:citation :keys '("knuth1984"))
(block :bibliography '() :attributes '(:title "References"))
(block :list-of-figures '())
```

引用在运行时按目标 identity 解析；label 是保存句柄（保存前按目标种类物化为
`auto/<kind>-N`，formula/figure/块都支持）。编号/题注/图表目录由
`eikonal.eikon` 的引用索引在排版时派生，不写进页面；`relink-cross-references` 在页面
打开/include 加载后补齐 identity。citation 仍归 ebib，eikon 只安装
numeric/author-year 显示 provider；文献条目身份是 `(book database, key)`，
`cite/<key>` 只是引用句柄。

2026-11-27 第一轮审查后，以下行为是现行契约：

- **identity**：公式与标题/图/块共用 `eikonal.document` 的 id 空间，`by-identity`
  不会因为 formula 的独立计数器撞号；公式跨节点替换仍复制 `formula-identity`。
- **include 编号**：`document-numbering` 穿过已加载 `:include` 的子页顶层；多章书
  的章号/TOC/引用号连续。figure 是 display 对象但不消耗公式号，只有
  `typeset-numbered-equation-p` 为真的 display 公式进公式表。
- **插入引用**：`M-x eikon-insert-cross-reference` 可选引用索引里的所有目标（公式、图、
  表、代码、节、include、块）；选未命名目标时先物化 auto label。同一目标的所有引用
  共用 label。
- **bibliography 时序**：页面打开时先建书级 database，再生成块、relink；索引缓存
  键含 database/style。生成块在 layout 前由 `typeset-document-prepare` 按文本差异
  刷新，citation 插入/编辑/undo 后不需手动 refresh。
- **numeric**：正文显示 `[1]`/`[1, 2]`，不再套 author-year 的圆括号；缺 key 保留
  `[key?]` 且不分配号；切回 author-year 会清掉 numeric 缓存。
- **导出**：`M-x eikon-export-book-pdf` 默认跑 XeLaTeX（ctex），导言区带
  `amsmath`/`caption`；图表题注用 `\caption*` 写字面号，citation 用
  `\hyperlink` 对齐 `\hypertarget`，外置章手写 `\chapter` 也带标题 label，
  LaTeX label 做 ASCII 化。导出前的生成块从同一索引投影，不再依赖缓存 children。
- **边界**：`M-x eikon-goto-bibliography-entry` 仍跳到 `:bibliography` 块首；
  裸图片/link/PDF/嵌入文档等无编号行内对象仍不建索引条目，不能由
  `eikon-insert-cross-reference` 选。

## 13. Sketch 演示动画（SK1，2026-12-10）

页面里放一个 `sketch-object`，用 Processing/sketch 风格的代码画动画；**页面不存
代码**，只存来源与参数：

```lisp
(sketch "demos/wave.lisp" :class "WAVE"
        :width 480 :height 320 :fps 20
        :params (:amplitude 80) :alt "wave demo")
```

- 编程模型在 `eikonal.image` 的子系统 `eikonal.sketch`（`code/eikon/image/sketch/`，
  系统定义 `code/eikon/eikonal.sketch.asd`）：只依赖 `eikonal.clim`，
  没有 SDL/OpenGL、没有第二个事件循环、没有外挂进程。`defsketch` 生成类，body 是
  每帧的 `draw`；`setup`/`update` 可选。笔/颜色/形状/变换映射到 CLIM 图元：
  `make-pen`、`with-pen`/`with-fill`/`with-stroke`/`no-fill`/`no-stroke`、
  `background`、`rgb`/`rgba`/`gray`、`rect`/`circle`/`ellipse`/`line`/`polyline`/
  `polygon`/`ngon`/`text`/`image`、`with-translation`/`with-rotation`（度）/
  `with-scaling`/`push-matrix`/`pop-matrix`/`with-font`。写演示用便利包
  `eikonal.sketch.user`（形状与 `*time*`/`*frame*` 都不用包限定）。
- **惰性 + 显式运行**：打开 `.eikon` 不 `load`/`eval` 任何源码，对象画占位框并提示
  `M-x sketch-run-at-point`；命令先显示文件路径确认，`load` 后建实例、跑 `setup`、
  开始播放。缺文件/类/异常都进对象自己的失败原因，占位框显示原因。
- **播放**：帧时钟接在 document surface 已有的动画 tick 上（上限 20fps、滚出视口
  停）；`TICK` 钩子推进 `update`/帧号/时间，绘制只重画对象那块矩形。
  `M-x sketch-pause/resume/reset/stop-at-point`。每帧有形状数/时间预算，超了只停
  该对象。
- **鼠标**：对象自己声明收鼠标时（有 `on-click`/`on-mouse-*`），按下/拖动/松开都
  送进 demo（局部像素、y 向下），拖出对象盒也继续送；捕获期间不拉文本选区。
  `on-hover`/`on-enter`/`on-leave` 只有 demo 声明 `on-hover` 时才收。按下只发一次
  down，`on-click` 在松开时发。
- **键盘（v1）**：命中的 demo 收全部绑定键（可打印字符、方向/翻页/编辑键、F1–F12、
  `C-a`…`C-z`、`M-<char>`）；`C-x`/`M-x` 仍解析到编辑器前缀，`C-c`/`C-g` 归
  sketch，`Esc` 退出。焦点只看「光标是否还在这个对象上」：状态挂在 view-state 的
  包私有槽，会话命令表由注册的 provider 接管；光标移走/停播/换 buffer 后自动落回
  普通编辑。聚焦时对象画 2px 焦点框，编辑器方块光标隐藏。
- **导出**：`draw-inline-object` 本来就被导出层画进录制流，所以 SVG/PDF 里是矢量
  图元；导出取**当前帧**。没运行的对象导出为占位（导出不替你 `load` 代码）。
- **验证**：`make test`（核心 383/0）；eikonal.eikon 的 `tests/check-sketch.lisp`
  （页面往返/惰性/逐帧/鼠标一次 down/键盘投递/焦点 provider/C-x、M-x、Esc 绑定，
  30 项）与 `tests/check-eikon-format.lisp`、`tests/check-eikon-package.lisp`。
