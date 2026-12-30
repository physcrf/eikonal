# eikon 模式（`.eikon` 全量文档）

> 状态：current；最后核对：2026-12-30。实现：`../code/eikon/`（core，系统名
> `eikonal.eikon` 保留）；核心只提供 document / session / 页面 codec 框架与文档格式注册表。

## 0. 一句话

`.eikon` 是 eikonal 自己的全量文档：**一棵 document tree 是内容真相**，写成一个可运行的
Lisp 页面；可放富文本、公式、图片、链接、嵌入文档和块。模式、格式与命令由 core 的
`eikonal.eikon` 提供；核心自身不硬编码 `.eikon` 后缀。`.eikon` 与 `.md` 是同一套
document 模型的两种 codec，差异在 mode / capabilities / view。

## 1. 页面格式（v1）

页面不是任意可执行文件：只有登记过的页面操作符会运行。第一段必须是导言，之后是
`definitions` / `document` / `pagedata` / `annotations` 段（各**至多一次**，顺序任意；
`document` 恰好一个）：

```lisp
(preamble :version 1
          :requires ("eikonal.hyperlink" "eikonal.image" "eikonal.math")
          :style generic :title "…" :commands ((H_S (sub (accent :hat #\H) #\S))))
(definitions (quartic (image "figs/quartic.png" :width 640)))
(document "text" (math ...) (image ...) (link ...)
  (embed :path "chapter.eikon")
  (block :heading (list "Title") :attributes (:level 1)))
(annotations (:start (:path (1) :offset 0) :end (:path (1) :offset 2)
              :attributes (:text-style :strong)))
(pagedata (spectrum-png :png "iVBOR…") (payload-2 :png "eJz…" :compression :zlib))
```

- 段按类别求值：**pagedata → definitions → annotations → document**；`preamble` 必须第一个；
  未知段名与非段形式报 `page-form-error`。导言托管：`:version` 必须 1，`:requires` 是
  ASDF 系统名字符串表，`:style` / `:title` / `:read-only` / 未知键进 `document-fields`；
  写端按规范形式重排（requires 重算、键排序），注释不保留。
- **`:commands`**：`(NAME BODY)` 或 `(NAME (PARAM…) BODY)` 的页面级模板（像 LaTeX
  `\newcommand`）。零参数正文可直接写符号或 `(H_S)`，带参数写 `(hat #\H)`；参数先按页面
  规则求值再替换进模板，模板只走同一白名单解释器。命令名不能占用已登记操作符、`quote` /
  `list`，不能重名；参数个数不对、直接/间接递归落 `:runtime-error` 占位。命令体里的
  provider 即使当前没被用到也计入 `:requires`；保存时正文写**展开后的**页面形式，
  `:commands` 定义留在导言。
- **正文不写包前缀**：命名空间 = 核心格式词汇 + `:requires` 里 provider **登记过的页面
  操作符**；两个 provider 登记同名不同符号报 `page-operator-conflict`。限定名写法仍可读。
- `definitions`：`(definitions (NAME EXPR)…)` 在 pagedata 之后、document 之前求值；
  `(definition NAME)` 取站点拷贝（对象走 `make-load-form`），同一模板用两处不共享实例；
  写端保留定义表与引用，正文里与定义值结构相等的元素写 `(definition NAME)`。
- `pagedata`：base64 与 `#(...)` 都读成字节，`(data-ref NAME)` 取拷贝；写端把嵌入图片字节
  按内容去重写进 `(pagedata …)`，正文写 `(image (data-ref NAME) …)`。条目可带
  `:compression :zlib`（RFC 1950），写端默认 `*page-payload-compression*` = `:auto`
  （payload ≥1 KiB 且省 ≥2% 才压），`nil`/`:none` 关、`:zlib` 强制；坏 zlib 报
  `page-data-corrupt`。
- 数据表自求值：CAR 不是「非关键字符号」的表按数据解释（`(:level 1)` 不是函数调用）；
  未知**符号**开头的表仍按未登记操作符落占位。`annotations` 可选，无注解时不写该段。旧
  `;;;` 注释头不再接受（`page-preamble-missing`），旧笔记用
  `tools/migrate-page-preamble.py` 迁移。
- 页面用短名：`document`、`block`、`math`、`image`、`drawing`、`link`、`citation`、`pdf`、
  `tex`、`embed`、`figure`、`xref` 等；Lisp 侧保留 `HYPERLINK`、`CROSS-REFERENCE`、
  `EMBEDDED-DOCUMENT`、`PDF-IMAGE`、`TEX-BLOCK` 等构造器，但不是页面操作符。旧页面名
  落占位（没有历史兼容层）；`math` 只收节点，**没有 quoted-list 兼容层**。
- **公式是排版对象**：`#\a` 是变量，`#\=`/`#\+` 是带 TeX spacing class 的符号原子；多字母
  标识符写字符串，字面文字写 `(text "and")`；`(seq #\a #\= #\b)` 不建立 relation/infix
  分组，`/` 是普通斜杠、堆叠分式写 `(frac …)`，relation 节点已删。正体算符用 `(op "sin")`
  / `(lim "lim" #\n)` / `(app "sin" #\x)`，直立符号 `(uprt "d")`，间距 `(spc :quad)`；
  `(sin x)` == `(app "sin" x)` 等别名只影响读入。结构分组 `(frac a b)`、`(radical x)`、
  `(sup x 2)`、`(sub #\x 2)`、`(fence :paren #\x)`、`(big #\∑ #\k)`。写端把 infix 节点展开
  成平坦序列。
- requires 里缺失的 provider 不 import：无前缀符号 intern 到页面包，解释器按未登记操作符
  处理成占位（页面只读），不会崩。

**读写与只读**：读时真 CL reader 逐形式读（缺包时按需建空壳、读完即删）→ 白名单解释
`eval-page-form`；未登记操作符不执行、参数不求值；正文在 `(preamble :requires …)` 的页面
命名空间里读。缺 provider / 未登记 / 运行时失败 → `placeholder-object`（行内显示 `?`，
整段显示源码，投影与保存写回源码），页面默认只读。写：节点 → 页面元素 → 可运行形式；
`:requires` 从内容推导，遇未登记操作符写盘报错；对象用 `make-load-form`；块是 `:block`
页面元素；只认 `:version 1`；导言 `:read-only t` 进 session 只读门；页面出现占位也默认
只读；同目录临时文件 + rename，保留权限位与符号链接。

## 2. 注册与分派

核心 `eikonal.base` 提供 `register-document-format` / `document-format-for-path` 与
`tree-document` 基类，不硬编码具体后缀。`eikonal.eikon` 加载时注册：类型 `"eikon"` →
`eikon-mode`；reader `eikon-document-load`、writer `write-eikon-document-to-stream`、
serializer、form-function、`define-file-type ("eikon")`。打开/保存按后缀分派，未注册后缀走
纯文本；卸载用 `unregister-eikon-format` 摘格式与文件类型；不承诺热卸载 ASDF 代码。

## 3. 模式与 session

`eikon-mode` 能力：`:text.edit :text.markup :selection :copy :inline.link :inline.image
:inline.object :object.edit :block.heading :block.heading.numbered :block.list
:block.quote :block.code :block.table :block.edit :code.execute`。编辑走 `session-edit` / document 事务；不允许的操作在开事务前
拒绝。主编辑区用 `:tree` backend 的 document surface；`C-x C-v` 在 line view（只读源码）
与 surface 之间切换，回 surface 复用同一棵树；每个窗格独立 session / view state / 撤销
归属。`.eikon` 页面按窗格可用宽度排版，保留 `:prose` 比例字体但不套 60em 阅读
版心；窗口宽窄变化时正文、公式块和图表跟着铺满或收窄。

## 4. 命令与键位

| 键 | 命令 |
| :--- | :--- |
| `C-m` / `C-M` / `C-c C-m` | 插入行内 / display / 空公式并进入输入 |
| `Tab` / `Shift-Tab`；`M-f` / `M-s` / `M-t`；`M-n` / `M-a` / `M-b` | 公式输入：跳空槽与字母/乘法式变体；分数/平方根/2×2 表格；取反/上脚本/下脚本 |
| `C-c C-\` / `C-c C-;` / `C-c C-'` / `C-c C-|` / `C-c C-}` | 补全公式符号名 / 从补全列表插入模板 / 符号 / 图形符号菜单 / 模板调色板 |
| `C-c C-@` / `C-c C-A` / `C-c C-+`；`C-c C-a` / `C-c C-x` / `C-c C-v` | 结构选区锚点 / 选中全部内容格 / 加入附加选区；公式子式 copy / cut / paste |
| `C-c C-]` / `C-c C-q` | 退出公式输入（光标放公式后）/ 退出结构编辑 |
| `C-c C-e` | 编辑当前对象；公式内进入结构编辑（退出用 `C-c C-q` / `C-c C-]`） |
| `C-c C-l` / `C-c C-i` / `C-c C-d` | 插入链接 / 插入图片 / 嵌入文档 |
| `C-c C-o` / `C-c C-t` | 打开光标处链接/对象/嵌入文档 / 表格插入切换单元格（见 tables.md） |
| `C-c C-h/j/q/k` | 章节标题（自动编号，级别 1）/列表/引用/代码 |
| `M-1` / `M-2` / `M-3` | 插入 section / subsection / subsubsection（自动编号） |
| `C-x C-s` / `C-x C-v` | 保存 `.eikon` / line view ↔ surface |

标题按层级自动编号（编号不写进文档）；`M-x heading-promote` / `heading-demote` /
`heading-set-level` 改级别后重新编号，`C-c TAB` 折叠/展开章节。数学模式边界见
math-mode.md。

**附录**：标题块带 `:appendix t` 属性即标出附录开头（取第一个这样的标题，等价于
LaTeX 的 `\appendix`）。从它起，该级标题改用字母编号（A、B、…，超过 Z 接 AA），
下级写成 `A.1`、`A.2`；正文编号不受影响。`M-x heading-toggle-appendix` 在当前标题上
切换这个属性。LaTeX 导入把 `\appendix` 记到紧随其后的第一个标题上，导出时只在第一个
带该属性的标题前写一次 `\appendix`。附录不改变公式/图/表的编号（与 LaTeX 默认一致）。

`C-m` / `C-M` 是同一插入路径（`EIKONAL.MATH:INSERT-FORMULA-AT-CARET`）的两个样式：
`:inline` / `:display`；都是 `inline-object` 节点并直接进入输入。是否允许插入按
session 模式声明的 `:inline.object` 能力判断（`EIKONAL.MATH::EIKON-FORMULA-SURFACE-P`），
不是按模式类硬判：eikon 页面与聊天输入框都开了该能力，纯文本/日志这类模式没有。
公式里定界符默认自动配对（`(` `[` `{` `|`，含全角）；`/` 与 `\`
是字面字符。方向键按子盒中心在子式间走（到边退出；分式分母先回到分式）；`(TEXT "...")`
叶内左右按字符走；连续插入合并成一条 undo；`C-m` 退出并落到公式末尾；`Enter` 是「打完
这块公式、在它**后面**换行」。不在公式里时 `C-c C-q` 插入引用块；`C-c C-e` 在公式上进入
结构编辑、不能再用它退出；`C-c C-i`/`C-c C-t`/`C-c C-k`/`C-c C-l` 在公式里分别委托 math 的
insert/type/delete/last。`M-x eikon-save-as` 另存为新的 `.eikon`；
`M-x eikon-import-document` 把另一个 `.eikon` 的内容铺平插入（不保留引用）。

### 可执行代码格

`.eikon` 顶层可以放 `:code-cell` 复合块：第一个子块是普通 `:code` 源码块，后面是零个或
多个 `:code-output` 输出块（`:stream` 取 `:stdout` / `:stderr` / `:trace` /
`:result` / `:error`）。格属性 `:id` 在同一文档内唯一（缺 id 时页面读取补全），
`:session` 缺省 `"default"`，可选 `:timeout` 是正整数秒。代码格首版只允许顶层；违反结构
或重复 id 按页面错误打开成只读占位，不会静默修复。

- `C-c C-c`（`code-cell-run`）运行光标所在格；光标在源码或输出上都归到该格。M-x 还有
  `code-cell-run-all`（多于一个格时确认）、`code-cell-interrupt`、
  `code-cell-clear-output`、`insert-code-cell`。聊天输入框里的 `C-c C-c` 仍是聊天打断。
- 代码格画成整宽圆角卡片：格头左侧是语言徽标，右侧是状态（就绪/排队中/运行中/完成/
  错误/已取消/已有结果）和“运行”按钮；点“运行”等同运行该格。源码不另套代码卡，
  输出按流显示“输出/错误/跟踪/结果”标签。格壳和标签由共享排版层绘制，SVG/PNG 导出
  也保持同一外观（点击与瞬态状态只属于 GUI）。
- 内置只执行 Common Lisp；可选 [eikonal.loom](../../eikonal.loom/README.md) 加载后
  注册 `:language "loom"` 的 Loom 格（setup、会话包和公式结果见该 README；未加载时
  仍明确报找不到执行器，不回退 Lisp）。整格先读入再求值（`*read-eval*` 关闭），
  运行时错误停止后续形式；最后形式的值显示为 `:result`，读入错误整格不求值。输出
  分开捕获 `:stdout` / `:stderr` / `:trace`，每格总上限约 256 KiB（超出截断并标记）。
- 同一文档同名 `:session` 的格共享当前包（缺省 `CL-USER`）和镜像里的定义；不承诺会话间
  隔离。`in-package` 只影响该会话后续格的读入/求值，不影响同一格已经预读的后续 form。
- 运行不阻塞 frame 线程；完成后输出替换是一条可撤销的 document 事务，没有输出时不留空
  输出块。撤销只回退文档内容，不回滚 Lisp 镜像里的定义与副作用；关闭或删除文档也不回滚。
- 文本结果之外，runner 可以返回文档节点作为 `:result` 内容；Loom 公式结果以公式节点
  保存、重开仍是公式，不需要时回退文本。含嵌套代码格/输出的结果节点会被拒绝，文档
  输出不变。
- **运行等同于用户主动执行任意 Lisp 代码**，信任级别与 `lisp-eval` 相同（当前 OS 用户
  权限，不是沙箱）。打开、保存、导出、Markdown 围栏和 agent 调用都不会自动执行代码格；
  只读页面拒绝运行。含 `:code-cell` 的文档写 Markdown 会明确报错，Markdown 围栏仍是普通
  `:code` 块。

## 5. 嵌入文档与只读

`embedded-document-object` 保存 path / title / read-only，按引用：显示文件名与只读预览；
目标或包缺失 → 占位框 + 原因；保存只写引用、不内联整页；`C-c C-o` 在独立 surface 打开。

内容真相是 tree document；保存后更新路径与落盘页面快照；「改没改」看撤销历史位置（保存
时的栈顶/编辑数/对象 epoch / revision），不在热路径重算整份页面形式。只读来源三档：导言
`:read-only t`（`tree-document-read-only-p`）、文件权限（`chmod -w`）、页面出现占位。另存
成功后清只读 header。

## 6. 规模

页面默认整份读入/整篇排版；有打开尺寸守卫、O(1) `modified-p` 热路径、行索引、惰性盒、
增量几何复用与流式页面写。打开分档：`*TREE-DOCUMENT-SMALL-SIZE-LIMIT*` 4MiB、
`*TREE-DOCUMENT-OPEN-SIZE-LIMIT*` 48MiB（`EIKONAL_OPEN_SIZE_LIMIT_MB` 可覆盖）、
`*TREE-DOCUMENT-LARGE-SIZE-LIMIT*` 48MiB；`TREE-DOCUMENT-LOAD` 解析前发
`DOCUMENT-TOO-LARGE`，>48MiB 走只读源码分页（64K 一页，不可保存）；4–48MiB 默认可编辑；
单段 >16Mi 字符或 >1Mi CJK 走只读分页；`M-x open-raw-source` 默认只读 2M 字符；只读视图
走源码分页（`source-pager-next-page` / `-previous-page` / `-goto-percent` /
`source-pager-search`），不是连续滚动/行号。元素数守卫：顶层元素 >20 万或节点总数 >40 万
发 `DOCUMENT-TOO-COMPLEX`（阈值 `*DOCUMENT-MAX-TOP-LEVEL-ELEMENTS*` /
`*DOCUMENT-MAX-NODES*`）转只读预览；基准脚本 `dev/bench/eikon-large.lisp` 与
`eikon-large-cjk.lisp`。

`modified-p` 先比 revision，再比保存时记下的撤销栈顶事务/编辑数/对象 epoch 等 O(1) 标记；
撤销回保存点回到同一事务对象；公式/链接/引用原地编辑由 epoch 兜住；按顶层块分栈的脏集合
已落地。autosave 上限 24M 字符。外部改动检测：载入/上次保存记 `file-write-date` 与字节
数，写盘前比较，外部改过停 `DOCUMENT-SAVE-CONFLICT`（不静默覆盖）；恢复项 `:overwrite`
（`M-x document-save-overwrite`）与 `:cancel`（`C-x C-r` 重读）。载入去重：主窗格已有同一
路径 tree 页面时 `OPEN-PATH` 切回原 session。中段键入不拆顶层节点；顶层**结构**插入会平移
后续段落绝对 base，耗时秒级（`make large-edit-latency`）。

## 7. Style 与导言字段

导言 `:style` 声明 style；旧页没有该字段按 `generic`。声明了但系统没加载的 style：**只读
打开**并提示，导言原文保留；`M-x eikon-load-style` 按 `eikonal.eikon.<name>` 加载后重开
（有未保存改动时不自动重开）。style 是数据：核心有注册表/继承/契约（`eikon-style`、
`define-eikon-style`、`find-eikon-style`、`check-style-conformance`），
`eikonal.eikon.generic` 是第一个 style 系统（heading 1–6、`1`/`1.1` 编号）；核心另有最小
`plain` 回退（仅 generic 未加载时用，不写进导言）。style 契约版本 `:contract` 与页面格式
`eikonal-version`、style 包版本 `eikonal-style-version` 分开。

style 的 `:page` 是页面级排版属性表。目前支持 `:paragraph-first-indent`（单位是
英文字符数：实测 N 个 `n` 的宽度；默认 0，`numeric` style 设为 2，即两个英文
字符宽，不是 2×字号）。generic/plain 不写，
所以默认不缩进；版头、块和居中行不缩。

导言字段是**文档的**：已知字段（style/title/subtitle/author/date/edition）进 `eikon-document`
（`eikon-document-field`，可 `setf`），未知 `eikonal-*` 字段原样保留。导言字段是标题/
作者/日期/版的**唯一来源**；`:title-page` 生成块只表示“这里放标题页”；摘要用
`M-x eikon-insert-abstract` 插入为 `:abstract` 内容块。**文档标题带**：普通 `.eikon` 页
（无首块 `:title-page`、也无同名首标题）在阅读面顶部显示只读标题带，由
`DOCUMENT-DISPLAY-TITLE` 从导言 `title` 派生，不产生 document 节点、不写回、不参与编辑；
首块 `:title-page` 或同名标题由文档自己显示标题时让位。尚未接：大纲面板、TOC 页码。

## 8. Include 与生成块

`M-x eikon-insert-toc` 在文档顶部（有标题页时在其后）插入 `:toc` 生成块，深度取 style 的
`:toc :depth`，已有目录只刷新；条目带 `#标题锚点` 链接，保存只写声明、打开时按标题骨架
重算。`:include` 只存 `:path`（相对**包含它的文件**）与可选 `:title`，children 是加载后
的正文；保存只写声明，绝不摊进父页；`M-x eikon-insert-include` 插入声明，
`M-x eikon-load-include-blocks` 手动重载。默认自动加载顶层 include
（`*EIKON-AUTO-LOAD-INCLUDES*`，T），`*EIKON-INCLUDE-LOAD-BUDGET*` 与单章/全部卸载已落地；
绑 NIL 即懒加载。加载状态（`:unloaded` / `:loaded` / `:missing` / `:cycle` / `:error`）
运行时、不进文件；缺文件、循环变**块级**占位 + 原因，整本书仍可编辑。保存先写已加载且脏
的 include 子文件再写父页；未修改的章 mtime 不变；子页保留自己的导言字段/style/use；按顶层
块的脏集合 `TREE-DOCUMENT-DIRTY-ROOTS` 由事务提交/撤销/重做维护。生成块 `:toc` /
`:title-page` 只存声明与显示属性，children 不落盘，内容由 style 算出；
`EIKON-HEADING-SKELETON` 供 TOC/编号共用。还没接：include 内嵌套块、save-as 路径重定位、
跨章连续滚动/章级 undo/100 章全量加载、book style 的「只允许章级」命令层限制。

## 9. 验证与相关

`eikonal.eikon` 子系统：`code/eikon/tests/` 的 `check-eikon-format` / `check-eikon-mode` /
`check-eikon-surface` / `check-sketch`、`check-eikon-cross-reference`；核心：
`dev/checks/` 的 `check-document-model` / `check-document-transaction` /
`check-document-paths` / `check-api-surface`。审计以脚本输出为准。

相关：[document-model.md](document-model.md)（节点/事务/位置）、
[document-contract.md](document-contract.md)（写路径与唯一真相）、
[mode-system.md](mode-system.md)（mode / capabilities / session）、
[package-index.md](package-index.md)（当前运行时包清单）。

## 10. 引用、图与文献

页面可写 `(xref "eq/one")`、`(figure "fig.png" :caption … :label …)`、`(block :table …
:attributes (:caption … :label …))`、`(eikonal.ebib.page:citation :keys '("knuth1984"))`、
`(block :bibliography '())`、`(block :list-of-figures '())`。引用按目标 identity 解析；
label 是保存句柄（保存前按目标种类物化为 `auto/<kind>-N`）；编号/题注/图表目录由
`eikonal.eikon` 引用索引在排版时派生，不写进页面；`relink-cross-references` 在打开/include
加载后补齐 identity。图在内存里是一个 `:figure` 块：图片 child + 可编辑的
`:figure-caption` 文本块；旧 `(figure … :caption "…")` 读入时展开成它，纯文字题注保存时
仍折回旧写法。题注里的图号前缀（`FIG. 1.` / `图 1`）是排版生成的 line prefix，不是
题注文字；题注块含行内对象/样式时写盘保留块形式，避免丢内容。citation 归 ebib，eikon 只安装 numeric/author-year 显示 provider；
条目身份是 `(book database, key)`，`cite/<key>` 只是引用句柄。公式与标题/图/块共用
`eikonal.document` 的 id 空间；公式跨节点替换仍复制 `formula-identity`；
`document-numbering` 穿过已加载 `:include` 子页顶层；figure 不消耗公式号，只有
`typeset-numbered-equation-p` 为真的 display 公式进公式表。
`M-x eikon-insert-cross-reference` 可选所有目标（公式、图、表、代码、节、include、块），
未命名目标先物化 auto label；打开页面先建书级 bibliography database 再生成块、relink，
生成块在 layout 前由 `typeset-document-prepare` 按文本差异刷新。numeric 显示 `[1]`/
`[1, 2]`，缺 key 保留 `[key?]` 且不分配号；切回 author-year 清 numeric 缓存。
`M-x eikon-export-book-latex`（显示名 "Export LaTeX"）把当前书导出成 LaTeX 结构
（book 类 + `\include` 每章），只写 `.tex`、不跑 TeX；加载了 `eikonal.export` 时经
`eikonal.export:export-document` 的 `:format :latex`，否则退回 `eikon-export-latex`。
真正产出 PDF 的入口是 Lisp 函数 `eikonal.eikon:eikon-export-pdf`（默认引擎
`*eikon-latex-engine*` = XeLaTeX，跑两遍；ctex，导言区 `amsmath`/`caption`，图表题注
`\caption*`，citation 用 `\hyperlink` 对齐 `\hypertarget`，label ASCII 化），不是用户
命令。命令与函数都由可选系统 `eikonal.export/latex` 提供，用前需先
`(asdf:load-system "eikonal.export/latex")`；
`eikonal.eikon` 里的 `eikon-export-book-pdf` 只有导出声明、没有定义，不可调用。
`M-x eikon-goto-bibliography-entry` 跳到 `:bibliography` 块首；无编号行内对象不建索引条目。

## 11. Sketch 演示动画

页面里放 `sketch-object` 画动画；**页面不存代码**，只存来源与参数（如 `(sketch
"demos/wave.lisp" :class "WAVE" :width 480 :height 320 :fps 20 :params (:amplitude 80))`）。
子系统 `eikonal.sketch`（`code/eikon/image/sketch/`，`code/eikon/eikonal.sketch.asd`）只
依赖 `eikonal.clim` 与 `eikonal.eikon`，无 SDL/OpenGL、无第二个事件循环、无外挂进程；`defsketch` 生成类，body
是每帧的 `draw`，`setup`/`update` 可选；笔/颜色/形状/变换映射到 CLIM（`make-pen`、`with-*`、
`rgb`/`rgba`/`gray`、`rect`/`circle`/`line`/`text`/`image` 等），演示便利包
`eikonal.sketch.user`。

- **惰性 + 显式运行**：打开 `.eikon` 不 `load`/`eval` 任何源码，对象画占位框并提示
  `M-x sketch-run-at-point`；命令先显示文件路径确认，`load` 后建实例、跑 `setup`、播放；
  缺文件/类/异常进对象失败原因。
- **播放**：帧时钟接在 document surface 动画 tick 上（上限 20fps、滚出视口停）；`TICK` 钩子
  推进 `update`/帧号/时间，绘制只重画对象矩形；`M-x sketch-pause/resume/reset/stop-at-point`；
  每帧有形状数/时间预算，超了只停该对象。
- **鼠标与键盘**：声明收鼠标时（有 `on-click`/`on-mouse-*`）按下/拖动/松开都送进 demo（局部
  像素、y 向下），捕获期间不拉文本选区；命中的 demo 收全部绑定键，`C-x`/`M-x` 仍归编辑器
  前缀，`C-c`/`C-g` 归 sketch，`Esc` 退出。焦点只看「光标是否还在这个对象上」，光标移走/
  停播/换 buffer 后自动落回普通编辑。
- **导出**：`draw-inline-object` 被导出层画进录制流，所以 SVG/PDF 里是矢量图元；导出取
  **当前帧**；没运行的对象导出为占位（导出不替你 `load` 代码）。验证：`make test`；
  `code/eikon/tests/check-sketch.lisp` 与 `check-eikon-format.lisp`。
