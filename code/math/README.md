# eikonal.math

TeX 数学排版包：公式是文档里的行内对象，尺寸由自带的 TeX 引擎算出，
绘制走 CLIM。

这是 `eikonal` 的普通运行时包，取代原 `eikonal/code/builtin-packages/math/` 的内置
副本（内置副本已删除）。仓库根就是包目录，
可以单独构建、单独测试、按 `eikonal-package.sexp` 安装；包索引见
[../eikonal/documentation/package-index.md](../eikonal/documentation/package-index.md)。

> 本文按日期累积，文中的检查数与测试脚本数是**当时快照**；当前事实以
> `make test` 的输出与代码为准。

状态：P1（编辑状态挂 `document-view-state`）、K1（节点写路径）、MI1（TeXmacs
式输入）、MI2（逐键增量输入引擎，2026-11-24）、公式命令表作用域（2026-11-23）
已落地；公式对象只保留数据、排版盒与逻辑 id。仍欠：真正细粒度的提交点——打字和
结构命令现在都走原地 object-edit（document undo，段落缓存按节点失效）；pane layout
仍每键重建（段落复用后实测 <1ms/键）。公式内字符级选区（同一叶内字符范围与混合选区端点）
已落地，见下面的命令表与测试。

> **2026-11-25 现状（MC1 已落地）**：公开 API 只收构造器创建的
> `formula-tree`/`math-*` 节点（以及数字/字符串/符号原子）；`big` 是算符原子、
> 无 body，上下限走 `sub`/`sup`。页面公式是平坦序列 + 字符算符：
> `(seq (var "a") #\= (var "b"))`；`=`/`+` 只带 TeX spacing class，不建
> relation/infix 分组。旧 quoted-list 页面与迁移入口已删除（`.eikon` 没有历史
> 债务）。本文其余部分描述编辑/输入层；其中 `(+ a b)` 一类是编辑器内部视图，
> 不是页面写法。
>
> **2026-11-29 关系节点删除**：MATH-RELATION 类与 `relation` 构造器整个删除
> （eikonal 只排版，不维护数学语义）。编辑器里键入 `a = b` 现在也直接产平坦
> 序列 `(seq (var "a") #\= (var "b"))`；`<=`/`>=`/`!=`/`->` 的升级只是把原子
> 换成 `leq`/`geq`/`neq`/`rightarrow`。infix（加减乘）仍在编辑器内部成组，写端
> 照旧展平。
>
> **2026-11-26 MC2 格模型收口（已落地）**：source path 由排版层写入
> （`math-noads` + `TEX:FIELD` 的 source 槽），字符算符 `= + | ( )` 是内容格；
> `formula-cell-index` 是 `formula-sub-boxes`/caret/click/selection 的唯一来源，
> fence/with content 等复合格有合成并集盒；cell/ink 拆成 `formula-cell-box` /
> `formula-ink-box`。命名算符（`∏/∑/sin/lim`）是 head path 0 上的原子格
> （可停/可点/copy/delete），scripts/body 仍是子格；fence 定界符 v1 保持结构。
> `make test` 39 个脚本全绿，typesetting 665/665；`check-formula-cell-invariant`
> 1889 项、`check-formula-source-boxes` 87 项、`check-formula-input` 411 项。
> 结果与边界见
> [MC2 归档文（batch5 包内）](../eikonal/documentation/archive/2026-11-archive-batch5.tar.gz)。

MI2 把输入层从「每次按键重解析整条键入串」改成真正的增量结构编辑：键入串只表示
当前 token，运算符按优先级包住一个明确的左操作数，空槽是下一个键入位置。于是
`a+b^` 先显示 `(+ A (SUP B (EMPTY)))`，再按 `2` 只填那个指数槽，不会回头变成
`(+ A (SUP B 2))`；`a^(b+c)` 的括号进指数。连续键入（含它长出来的结构）合成一条
undo，Backspace 不会把半截输入写成 `(TEXT …)`。

TeX 排版引擎从原 `eikonal.typesetting` 收编到本仓，放在
[`typesetting/`](typesetting/README.md)，包/系统名为
`EIKONAL.MATH.TYPESETTING`。它不再依赖核心的 `eikonal.typesetting`；
core 的文本排版、断行、分页由核心的 `eikonal.typesetting` 负责（已落地），
不在本包范围内。

## 依赖

- `eikonal.api` — 插件公共面（inline-object / decoration / document / 命令）
- `eikonal.clim` — 绘制、presentation、frame
- 自带的 `eikonal.math.typesetting` — TeX 盒与 Computer Modern 度量
  （源码在 `typesetting/`，随本系统一起编译，不是外部 ASDF 依赖）

公共面是 `eikonal.api`；命令、按键、小缓冲消息、焦点 Esc 钩子都已走 API。
包源码不再直接引用 `eikonal.editor.base` / `eikonal.base` 的内部符号（`eikonal.clim`
仍是绘制与 frame 的公共依赖）。

包级 `:requires` 为空。开发时把本仓库放在 `eikonal` checkout 同级，
`eikonal` 的 `dev/bootstrap.lisp` 会把整个工作区注册成 ASDF 源码树。

## 构建

```sh
sbcl --non-interactive \
  --eval '(asdf:load-asd (truename "eikonal.math.asd"))' \
  --eval '(asdf:load-system "eikonal.math")'
```

基本数学命令库（`eikonal.math.base`）是独立系统，用到命令目录时再加载：

```lisp
(asdf:load-system "eikonal.math.base")
(eikonal.math.base:find-math-command "leq")
```

或从 `eikonal` 里的包加载器：

```sh
EIKONAL_PACKAGE_PATH=$PWD sbcl ...
```

再 `M-x load-package math`。本仓库不依赖 `eikonal.package` 才能构建。

## 公式与 LaTeX 的对比

`docs/formula-latex-parity.md` 记录同一份 `DRAW-TEX-BOX` 公式与 `pdflatex` 的
逐式比较（字体、希腊字母、`\int` 上下限、大算符/根号轮廓、撇号），复现工具在
`eikonal/dev/tools/formula-parity/`。

## 测试

```sh
make test
```

`make test` 先逐个在全新 SBCL 进程里跑 `tests/check-*.lisp`（默认
`SDL_VIDEODRIVER=offscreen`，输出写到 `tests/<name>.out`），再跑
`asdf:test-system "eikonal.math"` 的 TeX 引擎 fiveam 套件（668 项）。
测试通过 `tests/load-system.lisp` 定位 eikonal checkout（默认同级
`../eikonal`，可用 `EIKONAL_ROOT=/path/to/eikonal` 覆盖），加载
`dev/bootstrap.lisp` 拿到工作区注册表，然后显式 `asdf:load-asd` 本仓库的
`.asd` 再 `asdf:load-system "eikonal.math"`。它不会调用
`eikonal.package:load-package`，也不读取内置 math 副本。

| 测试 | 覆盖 |
| --- | --- |
| `check-math-objects` | 对象 API、符号表、presentation、文档形式 |
| `check-math-forms` | 形式表与盒的几何不变量 |
| `check-formula-inline` | 行内对象度量、布局、命中、绘制 |
| `check-formula-structure` | 路径定位、导航、替换/插入/删除、焦点状态 |
| `check-formula-click` | 离屏窗口里点到公式的就地编辑 |
| `check-formula-input` | P4 输入层：符号名/关系解析、Tab 变体与空槽导航、sqrt 模板、退出 |
| `check-api-exports` | 导出边界：文档化 API 仍 external、MI1 遗留 helper 转 internal、导出数 ≤ 210 |
| `check-token-classifier` | MI3.1：纯 token 分类器表测试（模板/延后/拆分、数字待续、词运算符、Unicode） |
| `check-token-boundaries` | MI3.2：Space/Tab/运算符/离开的同一 commit 入口；源码审计旧 finalize 无第二路径 |
| `check-token-escape` | MI3.4：`c o s`/`c*o*s`/TEXT/关闭自动识别四条字面路径 |
| `check-commit-atomicity` | MI3.3：一段键入/退格/模板提交各一条 undo；提交后光标 path |
| `check-input-state` | MI3.0：瞬时输入槽复位与残留审计 |
| `check-token-property` | MI3.5：确定性随机键序列（不报错/无非法状态/退格收敛到 EMPTY） |
| `check-node-paths` | MC1c：节点路径与旧 list 视图的取值/替换/插入/删除/内容下标等价 |
| `check-formula-literal-delimiters` | 开发期默认：括号逐键输入，不自动配对；LDELIM 盒/光标几何 |
| `check-formula-char-range-edit` | 字符范围选区：Backspace/键入/Delete/粘贴只 splice 子串，undo 一步；跨格选区仍按结构清空 |
| `check-formula-source-boxes` | 多字符原子 source box 覆盖整格；seq 根、算符、prime、嵌套 matrix/accent/宽重音/定界符/with/fence 的内容格都有可命中盒 |
| `check-formula-typing-engine` | MI2：逐前缀中间态、优先级包左操作数、空槽括号、词运算符、退格与 undo 粒度（53 项） |
| `check-formula-presentation` | CP3c：算子 source box 遍历（`=`/`+`/`sin`）、结构 form 不投影、子式盒高度/深度、presentation 描边不覆盖公式像素 |
| `tests/typesetting/*.lisp` | TeX 引擎：不变量/正确性/快照/SVG/希腊字母/bug 回归 |

## 文件

| 文件 | 说明 |
| --- | --- |
| `packages.lisp` | `EIKONAL.MATH` 包定义与导出 |
| `symbols.lisp` | **生成文件**：TeXmacs 符号表 |
| `symbols-extra.lisp` | **手写补充表**：生成表缺的算符（`\uparrow`/`\downarrow` 一族，槽位取自 `*FENCES*`）与别名（`to`/`le`/`Re`/`Im`/`dots`） |
| `base/` | `eikonal.math.base`：基本数学命令库（名字 → `MATH-COMMAND`），独立系统，见 [`base/README.md`](base/README.md) |
| `symbols-unicode.lisp` | **生成文件**：符号的 Unicode 回退 |
| `unicode.lisp` | Unicode 退化的运行时安装 |
| `cm-metrics.lisp` | **生成文件**：真实 Computer Modern TFM 度量 |
| `metrics.lisp` | 补齐 typesetting 缺失的 CM 度量 |
| `noads.lisp` | 字符/名字 → noad |
| `formula.lisp` | `FORMULA` 对象、度量、编辑状态、绘制入口 |
| `formula-draw.lisp` | TeX 盒 → CLIM 绘制：盒遍历、字形/轮廓、规则线、`draw-tex-box` |
| `internal-package.lisp` | `eikonal.math.internal`：实现辅助的显式命名空间（22 个） |
| `math-objects.lisp` | Lisp 表达式 → 公式、文档对象方法、命令、运行时登记 |
| `structure-path.lisp` | 路径模型：参数编号、路径读写、content/metadata 参数判定（纯函数） |
| `structure.lisp` | 公式结构编辑：焦点、typed parser、命令与按键、提交 |
| `input-mode.lisp` | P4 输入层：插入空公式、Tab 变体/空槽、退出 |
| `typed-run.lisp` | MI3 纯 token 分类器：模板/符号/数字/词运算符分类与自动识别开关 |
| `input-engine.lisp` | MI2 增量输入引擎：token 键入、优先级包左操作数、词运算符、Backspace/undo 分组 |
| `typesetting/` | 自带的 TeX 引擎（`EIKONAL.MATH.TYPESETTING`） |
| `typesetting/tools/` | 字形/斜度生成、SVG→PDF/PNG、TeX 对照与渲染脚本 |
| `typesetting/examples/` | `render-svgs.lisp` 与示例 SVG |
| `tests/typesetting/` | TeX 引擎 fiveam 套件（`eikonal.math/typesetting-tests`） |
| `tests/check-math-physics.lisp` | 基本命令库 + `eikonal.math.physics`（`physics/`）的审计（44 项） |
| `tests/check-math-punctuation.lisp` | 标点字形：cmmi 58/59 是 . 与 ,，不是 ASCII 的 : 与 ;（6 项） |
| `eikonal-package.sexp` | 运行时包清单 |
| `eikonal.math.asd` | ASDF 系统定义 |

三个生成文件（`cm-metrics.lisp` / `symbols.lisp` / `symbols-unicode.lisp`）由核心
`dev/tools/generate-*.py` 生成；不要手改。重新生成时用那些脚本（`--out` 指到本包），
详见迁移窗口报告。

## 命令与按键

用户命令（`define-user-command`）：

输入模式（P4 第一步）：

- `insert-formula` — 在光标处插入空公式并进入输入；`.eikon` 里由
  `eikon-insert-formula` 绑在 `C-c C-m`（math 自己的命令用 M-x）
- `C-m` / `C-M` 的 inline / display 只差公式对象的 TeX 样式；display **仍是
  inline-object** 节点，但排版时独占一行并居中，不编号（源码位置/事务不变）
- `formula-next-empty-slot` / `formula-previous-empty-slot` — `Tab` / `Shift-Tab`：
  焦点在一个拉丁字母上时先展开/循环 TeXmacs 变体（`a` Tab → α、`p` Tab → π、
  再 Tab → ϖ，`Shift-Tab` 反向）；大写 `I` Tab → 积分号、`S` Tab → 求和号；
  在 `(* a …)` 这类乘法式的操作数里则循环
  `*` → `times`（×）→ `ast` → `cdot` → `star`；在 `f(x)` 末尾的 `)` 上按 `*`
  会把整组当作左操作数。`times` 变体的空右槽可用 Backspace 折叠回左操作数。
  变体/补全替换后，下一个字符按相邻因子接上（α 后输入 `x` 得 αx），不会覆盖刚选
  中的符号。没有变体时才跳到空槽。变体表分别按
  `math/math-kbd.scm` 的 `a var` / `* var` 顺序，只保留符号表里真实存在的字形。
- `formula-exit` — `C-c C-]`，退出并把光标放到公式后面
- `formula-insert-template` — `C-c C-;`，从补全列表选一个模板插到当前焦点
- `formula-template-palette` — M-x，弹出 CLIM 菜单（说明 —— 模板名），选一个插入
- `formula-symbol-palette` — M-x，按当前键入前缀弹出符号候选菜单
- 重音模板（`hat`/`tilde`/`bar`/`vec`…）只在调色板/`formula-insert-template`
  里显式出现，键入时仍是普通标识符
- `formula-choose-template` — `C-c C-}`，弹出按类别分组的模板调色板
- `formula-insert-symbol` — `C-c C-'`，从补全列表选一个符号名替换当前格
- `formula-choose-symbol` — `C-c C-|`，按当前前缀弹出图形候选菜单，选中即替换当前格
- `formula-mark-subexpression` — `C-c C-@`，在任意子式上设置/取消结构选区锚点；
  两个内容叶端点按叶序跨父节点取范围，compound 端点取共同父的兄弟切片；
  选区用主题 region 底色填充（画在公式下面）
- `formula-select-parent` — `C-c C-A`，选中当前父节点下的全部内容格
- `formula-add-selection` — `C-c C-+`，把当前选区加入附加选区，支持多段不连续选择
- `formula-copy-subexpression` / `formula-cut-subexpression` /
  `formula-paste-subexpression` — `C-c C-a` / `C-c C-x` / `C-c C-v`，
  每个 view 自己的结构剪贴板（跨 view 通过 editor kill ring：copy/cut 同时 push）：有选区时按选区 copy/cut（多格成 `(LIST ...)`），
  键入/退格/粘贴替换选区（第一格取值，其余清空）；没有选区时只处理当前格。
  copy/cut 同时把子式作为一条 inline-object 片段放进 editor kill ring：文档里 `C-y`
  能粘出公式，公式 paste 在 view 剪贴板为空时回落读环。公式里 `M-w`/`C-w`/`C-y`
  也映射到结构 copy/cut/paste（有选区按选区，没有按当前格），与文档的 copy/cut/yank
  键一致。环里只有普通文本时，paste 用同一套增量输入引擎（scratch state）解析（复制 `a+b` 进公式
  得到 `(+ a b)`），不另写 TeX 解析器
- `formula-complete-symbol` — `C-c C-\`，按当前键入前缀补全符号名，重复按循环
- 同一叶内的字符范围（锚点与焦点同 path、offset 不同）copy/cut/paste：
  复制得到子串，剪切删掉子串，粘贴按焦点字符偏移插入；跨叶仍是结构选区。
- 普通方向键在公式里按版面位置走：左右换项，上下换分子/分母、底/指数、矩阵行；
  到边退出公式。焦点在 `(TEXT "...")`、符号或数字叶里时，左右在**叶内部**按字符走
  （符号/数字只在中间位置按字符，到两端就换子式，单字母变量不会多花一次按键）；
  在分式分母上按 Right 先回到分式本身，再按 Right 才退出公式；
  键入/退格也只改这一格（连续插入/退格合并成一条 undo）；点击叶会按像素落点设置
  字符 offset
- 聚焦公式不画整块外框：整块公式铺一层很浅的底色，空公式用更强的 region
  底色；只显示 1px 结构光标和选区底色。空槽本身不再画蓝色小方框。
- 键入两字母前缀时，消息区自动列出最多 6 个符号或模板候选（`C-c C-\`/`C-c C-;` 仍可用）
- 出错恢复：非法键入/结构命令会回滚本次 undo/redo 记录、清掉半途输入状态并提示，
  公式保持原值
- 不可解析的键入串（如 `a..` 里的点串）只留在编辑状态的 pending 串里，文档继续显示
  上一次成功解析的结构；状态行显示「输入中：…」，不会让按键看起来被吞。
  `,`/`;`/`:`/`?` 不是 pending：它们是字面 math-symbol 原子，`a,b`、`1,000`、
  `f(a,b)` 都保留逗号与两侧（D10.2）
- 名字前缀延迟（`sin` 等 `sinh`、`inf` 等 `infty`）在延迟期按普通标识符显示
  （`SIN` / `INT`，不再是截断的 `SI` / `IN`）；按 Enter/Esc、切到另一条公式、Tab、
  方向键或点击离开时，按与空格相同的规则收尾成模板 `(sin (empty))`
- 单个大写字母保留大小写：`X` 解析成 keyword `:X`（大写变量），`x` 仍是普通符号；
  多字母 `XY` 仍是一个标识符
- MI2 增量编辑：运算符只包住正确的左操作数，`a+b^` 再按 `2` 不会把整条公式
  改成另一个结构；空槽里的 `(` 填槽，所以 `a^(b+c)` 是指数里的括号；
  连续键入（包括它长出的运算符/模板）只在第一次真改公式时记一条 undo，
  Backspace 先退当前 token、再退结构，不写 `(TEXT …)`。
- 根/复合格上按 Backspace：没有字符可删时作用到最后一个内容叶（`f(x` 根上退格
  删掉 `x`）；空公式的根格再按 Backspace/Delete 才删除公式对象本身，走 document
  undo，可以撤销恢复。
- 光标紧挨公式**右侧**按普通 Backspace：先进入公式，从最后一个内容叶开始逐格退，
  不再把整个公式对象删掉；`C-Backspace` 仍是整块删除。光标在公式左侧/焦点在
  公式上时按原路径处理。
- 花括号 `{…}` 是透明分组（内部用 `(fence :none …)` 承载，闭合时折回内容，
  不画括号）；`⟨…⟩`/`⌊…⌋`/`⌈…⌉` 直接成 angle/floor/ceil。
- 定界符输入：开发调试期默认 `*FORMULA-AUTO-PAIR-DELIMITERS-P*` 为 NIL，`(`/`)`
  逐键插入独立的 `(LDELIM "(")`/`(LDELIM ")")` 原子，不自动补另一半；把变量设 T
  恢复旧的自动配对：`(`/`[`/`|` 插入配对 FENCE，闭定界符把焦点移到 FENCE 右侧，
  中文输入法的全角 `（）［］｜` 同样折叠后处理，全角 `｛｝` 按 `{}` 分组。
  闭合括号后继续敲 `+`/`-`/`*`/`/`/`^`/`_`（以及单字符 `=`/`<`/`>`）会把
  整条括号当作左操作数接成新结构，不会把 `(+ (empty))` 当成因子塞进括号里
- 直接 `√`/`∛`/`∜`：`√x` → `(sqrt x)`，`∛x` → `(sqrt x 3)`，`∜x` → `(sqrt x 4)`；
  焦点已有非空原子时根号**追加成相邻因子**，不替换左操作数：
  `a√x` → `(list a (sqrt x))`，`2√x` → `(list 2 (sqrt x))`（D10.1）
- 阶乘：`5!` → `(factorial 5)`，`(n+1)!` 也认
- Unicode 定界：`⟨x⟩`、`⌊x⌋`、`⌈x⌉` 直接成 angle/floor/ceil
- 双竖线：`||x||` → `(fence :double-bar x)`
- 大运算符：`sum` 模板 body 里按 `_`/`^` 直接跳到下限/上限槽，上下限之间也能 `_`/`^` 互跳
- 带次数根：`root` → `(sqrt (empty) (empty))`，`rootx` → `(sqrt x (empty))`
- 角括号/范数：`anglex` → `(fence :angle x)`，`normx` → `(fence :double-bar x)`
- 下/上取整：`floorx` → `(fence :floor x)`，`ceilx` → `(fence :ceil x)`
- 小数/科学计数：`3.14`、`1.5e-3`、`2e2x` 直接按浮点数解析
- 一元负号：`-x` → `(- x)`，`-x^2` 按 TeX 优先级取负
- 分组：`{a+b}^2`、`2{a+b}` 只分组不画括号
- 绝对值：`|x|` → `(fence :bar x)`，里面可写完整表达式
- `text`/`upright` 模板：`textabc` → `(text "abc")`，空格可直接进文本
- Unicode 上下标数字：`x²` → `(sup x 2)`，`x₁` → `(sub x 1)`
- Unicode 下标字母：`xₙ`、`xᵢ` → `(sub x n)` / `(sub x i)`
- 装饰：`cancelx`、`boxedx`、`overbracex`、`underbracex`
- 3x3 矩阵：`matrix3`、`pmatrix3`、`bmatrix3`、`vmatrix3`、`cases3`
- 对齐阵列：`array` → 2×2 左对齐阵列，`aligned` → 2×2 右-左两列（等号对齐用）
- 带符号下标：`x₋₁` → `(sub x -1)`，`x₊₂` → `(sub x 2)`
- 带符号上标：`x⁻¹` → `(sup x -1)`，`x⁺²` → `(sup x 2)`
- Unicode 上标字母：`xⁿ`、`xⁱ` → `(sup x n)` / `(sup x i)`
- 度数：`90°`、`x°` 解析成 degree 上标
- 撇号：`x'`、`x′` 解析成 `(sup x prime)`，双撇号叠加
- 词二元运算：`a mod b`、`a div b` 按乘除同级解析
- 相邻排布：`2x`、`2(x+1)`、`a(b+c)` 解析成 `(list ...)`，只做并排排版，
  不插入 `*`。真正的乘法要显式写 `a*b`。
- 空格是**分隔符**，不是乘号，也不产生宽度：`a b` 成 `(list a b)`；空格之后
  再按 `Tab` 才插入有宽度的 `(spacing :space)`。`a + b`、`a in b` 里的空格只是
  语法留白；`a (b)` 也不补 `*`。这是 eikonal 自己的规则，不照搬 TeXmacs 的
  不可见乘法。
- 直接键入：Unicode 数学符号（`α`、`∞`）和关系（`≤`、`≥`、`≠`、`→`、`∈`、`≈`、`⊆` 等）和词关系（`in`、`subset` 等）也
  按符号/关系处理；`∑`/`∏`/`∫`/`∬`/`∭`/`∮` 直接成大运算符模板；`×`/`·`/`÷`
  直接当乘除
- 直接键入：`x^2`、`x_1`、`(a+b)`、`sqrt`/`frac`/`binom`/`abs`/
  `matrix`/`pmatrix`/`bmatrix`/`vmatrix`/`cases`/`sum`/`prod`/`int`/
  `sin`/`cos`/`log` 等函数、`lim`/`max` 等上下限函数、`div`/`mod` 二元函数
  （模板，自动进第一个空槽）、`alpha`/`Gamma`/`pi`（符号表名字）、
  `<=`/`>=`/`!=`/`->`、`...`（省略号）。`\` 是普通字面字符：`\alpha` 写成
  `(TEXT "\\alpha")`，遇到运算符/定界符就收尾（`\alpha+1` 的 `+1` 仍是数学）；
  `/` 是单字符 math-symbol 原子，不展开分数、也不吞后续（`a/(b+c)` 的 `b+c`
  仍是可编辑数学）；结构命令走 Ctrl/Alt。重音模板暂时停用：`hat`/`bar` 等按普通
  标识符输入，`aa` 也不再变成 a-ring。

### 输入规则与保留字（MI3.4）

**优先级**（从高到低）：已有左操作数时的词运算符/关系（`div`/`mod`/`in`…）→
精确模板名 → 更长名字前缀（`sin` 之于 `sinh`、`inf` 之于 `infty`，延迟到边界）→
模板前缀拆分（`sinx` → sin x）→ 数字（含 `2e`/`3.` 的待续）→ 符号表 → 普通
标识符。完整表在 `typed-run.lisp` 的 `classify-formula-token`，测试在
`check-token-classifier`。

**想写字面名字**（例如三个变量 c、o、s）：

1. 空格分隔：`c o s` → `(list c o s)`；空格只是分隔符，不产生宽度。
2. 乘号分隔：`c*o*s` → 显式乘法。
3. TEXT/UPRIGHT：`text` 模板里输入 `cos` → `(text "cos")`；菜单
   `formula-insert-template` / `formula-choose-template` 同样直接生成结构。
4. 关闭自动识别：`(setf eikonal.math:*formula-auto-function-templates-p* nil)`
   后，模板名一律按标识符键入（`cos` → 符号 COS，`sqrt` → 符号 SQRT，
   `sinx` 不再拆分）；显式模板命令、词运算符和数字规则不受影响。默认 T。

**前缀歧义**：`sin` 在边界前按标识符显示，边界时才确认模板；`sinh` 需要多打一个
字符，`sin x`（空格）得到 SIN 模板。表里新增更长名字时要补“前缀 + 更长名字”的
回归（`check-token-classifier` 的 cos/cosh、sin/sinh、inf/infty）。

结构编辑与整式改写：

- `edit-formula-at-point` — 单独加载 math 时占 `C-c C-m`；`.eikon` 里 eikon 包后加载，
  同一键改为插入空公式，本命令只剩 `M-x`
- `edit-formula-expression` — M-x，读表达式重新排版指定公式
- `formula-structure-enter` — `C-c C-e`，进入结构编辑
- `formula-structure-exit` — `C-c C-q`
- `formula-structure-parent` — `C-c C-u`
- `formula-structure-next` / `-previous` — `C-c C-n` / `C-c C-p`
- `formula-structure-first` / `-last` — `C-c C-f` / `C-c C-l`
- `formula-structure-replace` / `-insert` / `-delete` — `C-c C-r` / `C-c C-i` / `C-c C-k`
- `formula-structure-type` — `C-c C-t`
- `formula-fraction` — `M-f`，把选区/当前子式包成分数；焦点默认进分子（上面），空分母是可见空槽
- `formula-table` — `M-t`，插入 2×2 表格（MATRIX 模板）
- `formula-structure-fraction` — `C-c C-/`（会问分母）
- `formula-structure-superscript` / `-subscript` — `C-c C-^` / `C-c C-_`
- `formula-structure-sqrt` — `C-c C-s`

内部命令：`com-formula-focus-at-pointer`（点击公式时由
`inline-object-click` 进入，不占用户键位）。

> 在 `.eikon` 里，`eikon` 包后加载，会把 `C-c C-m/e/i/t/q/l/k` 覆盖成文档命令
> （`C-c C-m` 现在是插入空公式）。公式输入中 eikon 会委托：`C-c C-q` 退出、
> `C-c C-i/t/k/l` 走 math 的 insert/type/delete/last；不在公式里才是文档命令。
> `C-c C-]` 仍是明确的退出键。
>
> **命令表作用域（2026-11-23 起）**：公式键绑在 `formula-editor-table`，它继承
> `document-editor`。焦点在公式里时，`SESSION-COMMAND-TABLE-OVERRIDE` 让焦点解析
> 先返回这张表；退出公式后覆盖消失。除 `C-c C-e`（从文档光标进入结构编辑，
> 必须全局可达）外，Tab/M-f/C-c C-* 不再留在 `global-table`，也不再依赖 eikon
> 的加载顺序覆盖。
>
> **焦点归属（2026-11-23 起）**：公式编辑状态挂在 view state 上，但“是否还在编辑”
> 还要看**文档光标是否仍落在公式节点上**。光标移到正文后，公式不再画结构
> 光标，也不再覆盖命令表；光标回到公式时自动恢复。这样就不会出现正文方块光标和
> 公式内部光标同时存在、公式外 Tab 仍被数学命令截走的情况。
>
> 公式内部的 `path + offset` 同时写进 `document-position` 的 `internal` 向量
> （`#(路径下标+1… 0 偏移)`，见 `formula-internal-coordinate`；这个前缀自由
> 编码与 document 先序一致，旧 `#(深度 路径… 偏移)` 会让 `%INTERNAL<` 把兄弟
> 排到更深的孩子前面）。文档位置是统一
> 坐标：顶层公式用节点下标，块内公式用 `document-node-path`；滚动、选区、跨文本/
> 公式的选择读同一个 caret。`WITH-FORMULA-EDIT` 提交现在是原地 object-edit，不再
> 换节点；`SESSION-EDIT :CARET-AFTER` 仍用于 presentation replace / 显式换节点
> API。公式状态只保留每窗的键入串、结构选区和 undo；结构编辑退出时清掉 internal。

## 设计边界：TeXmacs 与 eikonal 的分工

TeXmacs 的数学输入同时承担**精确语义编辑**：结构、隐式乘法、宏展开都要让公式在
数学上仍然成立。eikonal 的公式首先是 document 里的**可排版对象**，输入层只需要把
用户实际写出的符号组织成可排版、可结构编辑的树，不为了“公式正确”补不可见运算符。

具体后果：

- `ab` 是一个标识符，不是 `a * b`；
- `a b` 是 `(list a b)`，空格只是分隔符，不是乘号，也不留宽度；空格后按
  `Tab` 才插入 `(spacing :space)`；
- 需要乘法时写 `a*b`；空格两侧的 `+`、`in`、`<=` 等只是语法留白；
- `a (b)` 也不补 `*`，而是两个相邻因子；
- 无空格的 `2x`/`2(x+1)` 也只生成 `(list ...)` 并排排布，不再插入 `*`；
  唯一的乘法是用户显式写的 `a*b`。

这条边界是**设计选择**，不是 TeXmacs 兼容性缺口；排版仍然按 tex.web 的盒模型做，
但 AST 不承诺数学语义上的完备性。

## 数据契约

- 对象类名与构造函数不变：`formula` / `make-formula` /
  `make-formula-from-box` / `make-math-formula` / `math-formula` / `math`。
  注意 `make-formula` 收的是 typesetting 的 math-tree，source 存的是结构体；可编辑
  文档里的公式应走 `make-math-formula`（Lisp 表达式 + 盒；`.eikon` 页面只认短名
  `math-formula`，写回也用它），结构编辑/序列化只认后者。`make-math-formula`
  仍是 Lisp 构造器，但不再是页面操作符。
- **逻辑 id**：每个 `formula` 有稳定的 `formula-identity`。结构编辑现在原地改对象，
  id 自然不变；仍会换对象的提交（presentation replace、`formula-replace-in-document`）
  给新对象复制同一个 id。编辑状态按 id 在文档里解析（index 只是就近提示），所以前文
  插入、document undo/redo、别的窗格换对象都不会让状态指错公式；公式删除后状态收敛到
  NIL，不会再对“幽灵公式”键入。XR1 起 id 从
  `eikonal.document:next-document-object-identity` 分配，和标题/图/块的弱表 id 共用
  一个空间；不要再引入第二套从 1 开始的公式计数器（引用索引按 identity 查目标）。
- **CM 字体契约**：`cm-fonts` 第一次调用时构建共享字体向量，之后视为只读；
  `install-cm-metrics` / `install-unicode-glyphs` 只在初始化时使用，运行期不要再
  原地补共享向量（需要自定义字体时传自己的 vector 给 installer）。
- **字形映射契约**：CM 字体槽位先查 `*CM{EX,SY,MI,R}-GLYPH-UNICODE*`；表里没有的
  槽位按符号表的 `(family, slot)` 反查码位（`SYMBOL-SLOT-GLYPH-UNICODE`），所以
  `\prime`、`\dagger`、`\leq` 走真实数学字形，而不是把槽位号当码位画。撇号统一用
  U+2032（数学字体）并按 `*PRIME-SHEAR*` 做水平剪切；斜体上的重音/横线按
  `*ACCENT-ITALIC-SKEW*` 额外右移。两者都是绘制参数，不影响节点数据。
- **版本语义**：ASDF 系统版本（1.0.0）、`eikonal-package.sexp` 的
  `:version`/`:api-version` 与公式值形式的 `:version`（当前 1）是三个独立的东西；
  公式形式版本只描述 `.eikon` 里 math 值的读写兼容，不随包版本自动递增。
- 公式节点的契约在构造器/节点类：每个构造器校验槽位，`typeset-node` 与
  `node->form` 按类分派。`(frac a)`、`(matrix a)` 这类在排版前就报带类型/路径的
  明确错误，不会到排版器才报缺参或静默丢弃；不再有 `+FORM-REGISTRY+`。
- 源码盒标注覆盖分式/二项式/上下标/根号/矩阵/fence/重音/wide/over/under/
  overbrace/underbrace/大运算符/颜色与样式；点击这些子式能进入对应格。
- 公式写进 `.eikon` 时用 `MAKE-LOAD-FORM` 保存**语义节点**（构造器形式，不是
  盒），读回时重新排版；形式带 `:version`（当前 1），未知版本明确报错而不是猜着
  排版。旧 quoted-list 页面不再支持，也没有迁移入口（格式没有历史债务）。
- 只有节点 source 能结构编辑；TeXmacs 原文 / `make-formula` 的 math-tree 只能
  显示，进入结构编辑会明确拒绝。
- 当前页面扩展名是 `.eikon`；旧 `.eik` 已退役（纯文本打开）。
  math 不硬编码后缀，也不负责文件分派。
- `:math-formula` kind 与字段语义不变。
- `formula` face 由本包加载时 `defface`；主题仍可覆盖颜色。
- Markdown `$...$` 通过 `register-inline-resolver :math` 接入；内容按 Lisp 表达式
  读（旧语法走 legacy 导入），不是 TeX 解析器。

## 基本数学命令库与 physics 命令（2026-11-27）

同一个数学命令的信息原先分在五处（符号表、补充表、复合符号、函数/大算符表、
LaTeX 名字表），于是排版查一套、导出查另一套：`(var "cdots")` 排得出却导出成
`\mathit{cdots}`，`(var "uparrow")` 干脆排不出来（`unknown` 名字落到 Unicode 兜底，
拿到 `(family 0, code #x2191)` —— cmr 没有这个码位，宽度为零）。

现在分两层（2026-11-29 起基本命令库有独立的包与系统）：

* **`eikonal.math.base`**（独立系统，`base/`）是基本数学命令库：一半是**基本命令**
  （`SEQ`/`VAR`/`FRAC`/`SUP`/`DELIM`/`OPERATOR`/`UPRIGHT`/`SPACING`/`RELATION`…，
  实现留在核心、由本包重新导出成命令面），一半是「命令目录」——把「一个命令」收成一条记录：
  `FIND-MATH-COMMAND` 给 `MATH-COMMAND`（`:kind` `:symbol`/`:composite`/`:function`/
  `:limit-function`/`:binary-function`/`:big`/`:fence`/`:structure`，加字形与 LaTeX
  写法），`MATH-COMMAND-NAMES`/`MATH-COMMAND-COMPLETION-NAMES` 给补全菜单。
  别名（`to`/`le`/`ge`/`ne`/`Re`/`Im`/`dots`、键盘写法 `<=`/`>=`/`!=`）先归一。
  同名撞车时一元算符赢、大算符改用 `big-` 前缀（`cap` 是 ∩，`big-cap` 才是 ⨆）。
  `symbols-extra.lisp` 把生成表缺的箭头补进来（槽位与 `*FENCES*` 的小号一致）。
* **`eikonal.math.physics`**（独立系统，`physics/`）只建在它上面（命令全部用
  `eikonal.math.base` 的构造器拼），仿 LaTeX physics 包给命令：`qty`/`abs`/`norm`、`dd`/`dv`/`pdv`、`bra`/`ket`/`braket`/`ev`/`mel`、
  `Tr`/`comm`/`acomm`/`order`/`ne`、`grad`/`divergence`/`curl`/`laplacian`。命令是
  普通函数、返回基本节点，所以排版与 LaTeX 导出都不需要新方法；页面存的是展开式，
  用了这些命令的页面不依赖本系统。

顺带修掉的导出 bug：`node->latex` 的 `math-sequence` 现在按「前一段以控制词结尾、
后一段以字母开头就补一个空格」拼接，`\nabla` + `\cdot` + `E` 不再粘成
`\cdotE`（未定义命令）。

**已知缺口**（不猜槽位）：`\neq` 在 Computer Modern 里没有单字形（plain.tex 是
`\not=` 叠印），cmsy 表里也没有槽位，所以 `(var "neq")` 仍画不出来；要写不等于用
`eikonal.math.physics:ne`（导出 `a \neq b`，屏幕字形待补）。`\hbar`、`\mapsto`、
`\models`、`\angle`、`\vdots`、`\ddots` 同理：等
`dev/tools/generate-symbols.py` 吃完整的 `fontmath.ltx`。

## 数学阵列格式（AT1，2026-12-01）

`array-form` 仍是老页面/老代码的构造器，没有格式属性：

```lisp
(eikonal.math:array-form '(:left :center) (row …) (row …))
```

要列线/行线、可调间距、格样式时用 `array*`：

```lisp
(eikonal.math:array* '(:right :center :left)
                     (list (row …) (row …))
                     :rules '(:top :bottom :between-rows :between-columns)
                     :colsep 0.5 :rowsep 0.5 :cell-style :display)
```

- `:rules`：`:none`（默认）/`:rows`/`:columns`/`:all`，或
  `(:top :bottom :header :between-rows :between-columns)` 的列表。竖线在列边界，
  横线是 vlist 里的 rule（`\hline` 语义）；`:header` 是第 0 行下的横线。
- `:colsep` / `:rowsep`：quad 的倍数，`0.5` 就是旧实现的 `quad/2`。
- `:cell-style`：`:display`（默认，继承外层样式，旧页面版式不变）或 `:inline`
  （LaTeX `array` 的 `\textstyle`）。**与 LaTeX 的差异**：LaTeX 的 array 单元格
  默认 textstyle，eikonal 为了不改变已有页面保持 display；要 LaTeX 效果显式写
  `:cell-style :inline`。
- 列跨度：`(grid-cell content :col-span 2)` 让一格横跨两列（合并宽 = 跨过的列宽 +
  列间 gap，有竖线再加规则线）。`grid-cell` 的格内路径多一层（`(1+r c 0)`）。
  行跨度（`:row-span > 1`）当前会明确报错：基于行的网格没法把一个盒放到多行旁边，
  需要真正的二维排布，按 AT1 §6 的降级处理。
- 页面写回：没有属性仍是 `array-form`（旧页面逐字节不变）；有属性写
  `array*`（自描述、可 eval 回同一节点）。

## LaTeX 导出与导入（P7，2026-11-26）

**导出**：`NODE->LATEX` / `FORMULA->LATEX` 把语义节点导出成 LaTeX 数学片段
（不含 `$...$`）：

```lisp
(eikonal.math:node->latex
  (eikonal.math:frac (eikonal.math:var "alpha") (eikonal.math:var "beta")))
;; => "\\frac{\\alpha}{\\beta}"

(eikonal.math:formula->latex (eikonal.math:make-math-formula ...))
```

覆盖全部节点族：原子/希腊名/多字符标识符、infix 与关系、分式/根号/上下标/撇号、
大算符与命名算符、fence/delim/单侧定界符、重音与宽重音、style/color/with、
矩阵/对齐数组、neg/not/boxed/cancel/over/under/brace/factorial、空格与空槽。

**导入**：`LATEX-STRING->NODE` 把 LaTeX 数学片段解析回节点。只覆盖导出器产生的
子集：

```lisp
(eikonal.math:node->form (eikonal.math:latex-string->node "\\frac{a}{b}"))
;; => (EIKONAL.MATH:FRAC (EIKONAL.MATH:VAR "a") (EIKONAL.MATH:VAR "b"))
```

支持：分组 `{}`、上下标 `^`/`_`、撇号、`\frac`/`\sqrt`/`\binom`、常见重音与
`\widehat`/`\widetilde`、`\text`/`\mathrm`/`\mathit`、`\boxed`/`\cancel`/
`\overline`/`\underline`/`\overbrace`/`\underbrace`/`\not`、`\overset`/
`\underset`、`\textcolor`、`\left...\right`（含 `\middle`）、
`matrix/pmatrix/bmatrix/Bmatrix/vmatrix/Vmatrix/array/cases/aligned` 环境、
希腊/符号命令、`\sum`/`\int` 等大算符、`\lim` 等限制算符、`\sin` 等函数、
`\,`/`\:`/`\;`/`\!`/`\quad`/`\qquad`。不认识的命令报错，不静默丢弃。
导入后再导出是**规范化**的（例如 `\to` -> `\rightarrow`，控制词定界符后加空格）。

边界（明确不做假装支持）：

- 导入只覆盖上面的子集，不是完整 TeX；宏、`\newcommand`、对齐细节不展开；
- `(empty)` 导出为 `\square`（需要 amssymb）；`\textcolor` 需要 xcolor，
  `\cancel` 需要 cancel，`\operatorname*` 需要 amsmath；
- 控制词定界符后会补一个空格（`\left\langle x`），避免被读成更长的命令名；
- 多字符标识符导出为 `\mathit{...}`，不等于数学上的乘积；
- `:with` 只认 `:color` / `:style`，其它属性按排版层同一规则报错；
- 未知的重音名报错，不静默丢内容；新增节点类没有方法时会在测试里红。

**MathML 导出**：`NODE->MATHML` / `FORMULA->MATHML` 输出 Presentation MathML
片段（不含 `<math>` 包裹）：原子、分式/根号、上下标、大算符（`∑` 用
`munderover`、`∫` 用 `msubsup`，按 limit 表区分）、定界符、重音、颜色/样式、
矩阵/数组（`mtable`）、`menclose` 包装、空格。XML 文本会转义；未知节点类仍有
“每个类都有方法”的防线。

**MathML 导入**：`MATHML-STRING->NODE` 用自带的最小 XML reader 解析
Presentation MathML 子集：`mrow/mi/mn/mo/mtext/mspace`、`mfrac`（含
`linethickness="0"` → binom）、`msqrt/mroot`、`msup/msub/msubsup`、
`munder/mover/munderover`（大算符与重音按字符识别）、`mtable/mtr/mtd`
（`columnalign` → array）、`mstyle`、`menclose`、`mmultiscripts`、`mfenced`；
实体（`&amp;` 等与数字实体）、注释、自闭合标签都处理。不认识的元素报错。
导出→导入→再导出在覆盖子集上是稳定的。

边界：MathML 导入只覆盖上面的子集，不是完整 MathML；`mstyle mathcolor` 用简单
色名；`mmultiscripts` 的前置脚本用 `<none/>` 占位；不输出 `<math>` 包装。

**编号/标签与 LaTeX 环境**：`MAKE-MATH-FORMULA` 收 `:label` / `:number`（标签
去空白且拒绝花括号/反斜杠；数字编号规范成字符串），页面 `MAKE-LOAD-FORM` 会保留
两者。`FORMULA->LATEX` 收 `:environment`：

```lisp
(eikonal.math:formula->latex formula :environment :equation)
;; 有编号 -> \begin{equation*}...\tag{3}\label{eq:one}\end{equation*}
;; 无编号 -> \begin{equation}...\label{eq:two}\end{equation}
```

无 `:environment` 仍是纯数学片段。

**引用节点**：`(ref "eq:one")` 构造引用；LaTeX 导出为 `\ref{eq:one}`，从
`\ref{...}` 导入成同一节点；MathML 暂用 `<mtext>(ref …)</mtext>` 占位，版面
显示 `(ref label)`。

**自动编号/解析**：`NUMBER-FORMULAS`（纯函数，公式列表）把 display 公式按顺序
编号 1..n、建 label→number 表，并把引用换成编号文本（缺失写 `??`）；
`NUMBER-DOCUMENT-FORMULAS`（或 M-x `formula-number-document`）把它写回当前文档，
顶层与**块内**公式都处理（块重建保属性/注解）；所有替换在**一个** document 命令
事务里，一次 undo 可整体回退。限制：显式 `formula-number` 会被自动编号覆盖。
XR1 起，文档内交叉引用改由 eikonal.eikon 的引用索引统一（identity + 文档图，
编号在排版时派生）；`formula-number-document` 降级为「冻结显式编号」的兼容
命令，不再作为引用来源；公式内 `(ref ...)` v1 仍走本节的替换式编号。

**外部复制/粘贴**：M-x `formula-copy-latex` / `formula-copy-mathml` 把当前公式
导出到剪贴板；`formula-paste-latex` 读剪贴板里的 LaTeX、解析成节点并替换当前公式
（一次 document 事务，`C-_` 可整体撤销；解析失败只报错，不产生半截事务）。

测试：`tests/check-latex-export.lisp`（93 项，含“每个节点类都有方法”）、
`tests/check-latex-import.lisp`（34 项，含规范化往返与未知命令报错）、
`tests/check-mathml-export.lisp`（80 项，含 XML 转义与每类方法防线）、
`tests/check-mathml-import.lisp`（38 项，含实体/注释/自闭合与规范化往返）、
`tests/check-latex-commands.lisp`（11 项：复制进剪贴板、粘贴换节点并一步 undo、
坏 LaTeX 报错）、`tests/check-formula-label.lisp`（10 项：规范化/写回/环境导出）、
`tests/check-formula-reference.lisp`（10 项：引用构造/LaTeX 往返/MathML 占位）、
`tests/check-formula-numbering.lisp`（8 项：自动编号/标签表/引用解析/文档写回）。

## 路线图

历史评估、与 TeXmacs 的差距，以及 P0–P7 建议（写于 2026-10-27，状态已落后于代码；
以本 README 与 `eikonal/documentation/status.md` 为准）：

- [docs/archive/2026-11-math-editing-roadmap.md](docs/archive/2026-11-math-editing-roadmap.md)（已归档）

核心判断：排版/对象/序列化层够用；编辑会话、光标/选区、增量排版、输入层
和 core 文本排版还不够。先做编辑状态归属与公式内光标，再谈更多命令。

当前待办（2026-11-26 清空路线图）：**没有未完成的路线图项**。MI3 已归档、
P5 已收口、P6 由 `eikonal.typesetting` 承担并验收、P7 已收口（LaTeX/MathML 双向、
外部复制/粘贴、编号/标签/引用/自动编号/对齐）；L5 已实现（断点单元、core 接缝、
piece 点击、raster 裁剪/跨片选区/滚动/多窗格），真实窗口验收不再列入路线图，开关
保持默认关闭。

## 许可

本仓代码是 BSD，见 [LICENSE](LICENSE)。`typesetting/` 是从
`eikonal.typesetting` 收编的 MIT 引擎，见
[typesetting/LICENSE](typesetting/LICENSE) 与 [NOTICE](NOTICE)。
