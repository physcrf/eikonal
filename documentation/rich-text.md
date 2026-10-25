# 富文本框架（decorations / segments / 行内对象）

> 2026-09-20。这份文档只讲**框架**：编辑器为了"一行之内可以有多种样式、可以嵌任意对象"
> 提供了什么接口。具体的东西——某种标记语言的解析、某一种公式的排版、某一类图片的加载
> ——都**不属于框架**，它们是各自扩展的事（§5）。
>
> 2026-10-23 补记：长期目标是 document 模型（[document-model.md](document-model.md)）——
> 节点/片段/注解成为唯一内容真相。本文的 decorations + 行内对象是当前实现，也是迁移期
> 的适配层；接口会保留，但“属性在缓冲区外”的边界会被 annotation 协议收编。

## 0. 一句话

**缓冲区仍然是字符（或任意对象）的序列，属性活在缓冲区旁边（decorations），显示层把
每一行切成 segment、必要时折成多个显示行（row），逐段实测。** 框架不知道什么是 LaTeX，
也不知道什么是 PNG：想把什么东西放进行里，只要它实现三个方法。

```
Cluffer buffer        一行 = item 的向量（item 可以是字符，也可以是任何对象）
   │
   ├── decorations   （属性：:text-style :ink :background-ink …，按 (行,列) 区间挂）
   │
   ▼
行布局             一行 -> segment 序列 -> （超过窗格宽时）display row 序列
   │                 :text   = 连续同属性 item，逐 item 的 x 偏移
   │                 :object = 恰好一个 item，自己报宽度/ascent/descent，自己绘制
   ▼
几何协议           (行,列) <-> 像素：行顶表、段内偏移、二分反查、按显示行定位
   │
   ▼
绘制               逐段画（底色 → 文字；对象调它自己的 draw），光标落在 item 左缘
```

## 1. 为什么不是"把属性塞进 buffer item"

`text.editing` 的命令、Cluffer 的行、`whitespacep`/`insert-item` 都是**按 item** 工作的；
一旦让 item 变成"带属性的字符"，每个编辑命令、每次比较都要认识属性。所以采用 Emacs 的
另一种思路：**属性在缓冲区之外**，由产生它的一方维护。代价是属性不会自动随编辑移动
（框架提供了算术，见 §3，但调用与否由扩展决定）。

## 2. 框架的三块

### 2.1 内容：item + decorations（`code/base/decorations.lisp`）

- item 就是 Cluffer 的行内容；编辑命令按 item 移动/删除，所以一个"行内对象"在光标看来
  就是一个位置；
- decoration = 半开区间 `[start, end)`（行/列）+ 一个 plist；**新的覆盖旧的**；
  框架认识的属性：`:text-style`、`:ink`、`:background-ink`，其余原样携带（链接、拼写
  状态、来源信息……）；
- `decorated-buffer-mixin` 挂在 `standard-buffer` 上；每次增删记录**最小受影响行**，
  显示层据此只重算、重画受影响的部分。

### 2.2 显示：segment / row / line-layout（`view/fundamental/view.lisp`）

| 结构 | 内容 |
|---|---|
| `segment` | 一段同属性文本（`string` + 逐 item 的 x 偏移 `offsets`），或一个行内对象 |
| `row` | 一个显示行：它的 segments（x 相对本行）、宽高、覆盖的 item 区间 |
| `line-layout` | 一行的 rows、未折行的 segments、最宽行宽、总高、缓存键 |

要点：列 → x 是一次数组取值，x → 列是二分；行高取各段最大 ascent/descent；超过窗格宽度
时按显示行折（优先在空白处断，超宽 item 独占一行）；缓存键 = **折行宽度 + item 列表 +
该行 decorations 签名**，所以改一行只重量那一行。

### 2.3 几何协议（`code/gui/clim-esa/base/eikonal.clim.view.lisp`）

```
view-line-top / view-line-height / view-line-width
view-layout-height / view-layout-width
view-line-at-y / view-column-x / view-column-at-x
view-position-at-pixel / view-position-pixels
view-text-style / view-wrap-width
```

默认实现是"一个字符宽 × 一个行高"的网格（所以 CL 视图不用改）；fundamental 视图用实测
布局 + 折行覆盖它们。滚动、光标可见性、指针命令、绘制都走这套协议。

## 3. 扩展点清单（框架的接口面）

| 想做的事 | 用/实现什么 | 在哪 |
|---|---|---|
| 给某段文本换样式/颜色/底色 | `(base:add-decoration buffer 起行 起列 止行 止列 '(:text-style … :ink … :background-ink …))` | `code/base/decorations.lisp` |
| 清掉/查询属性 | `base:clear-decorations`、`base:buffer-decorations`、`base:line-decoration-list`、`base:decoration-attributes-at` | 同上 |
| 让某些行默认用别的样式 | 特化 `clim-base:view-text-style`，或给 `fundamental-view` 设 `text-style-function` | `base/eikonal.clim.view.lisp`、`view/fundamental/view.lisp` |
| 把任意对象放进行里 | `clim-base:inline-object-p` / `-metrics` / `draw-inline-object` | `base/inline-object.lisp` |
| 放一张图片 | 什么都不用做：`clime:pattern` 已经实现了这三个方法 | 同上 |
| 属性跟着编辑走 | `base:adjust-decorations-for-insertion` / `-deletion` / `-string-insertion` / `-region-deletion` / `-line-split` / `-line-join`（单 item、字符串/多行、区域删除与粘贴都接） | `code/base/decorations.lisp` |
| 改了样式让它重新度量 | `eikonal.editor.fundamental-view:invalidate-layout`（可给起始行） | `view/fundamental/view.lisp` |
| 折行到哪里 | `clim-base:view-wrap-width`（编辑器在 `update-view` 里从 pane 视口设；命令线程不读 pane） | `base/eikonal.clim.view.lisp` |
| 新语言的视图 | 写成插件：独立 ASDF 系统 + `eikonal-plugin.sexp`，自带模式与视图类 | `code/extensions/<名字>/` 或 `~/.eikonal.d/plugins/<名字>/` |
| 自己的几何/命中 | 特化上面那组 `view-*` 协议 | `base/eikonal.clim.view.lisp` |

一个最小行内对象（这就是框架要求扩展做的全部）：

```lisp
(defclass my-object () ((width :initarg :width) (height :initarg :height)))

(defmethod clim-base:inline-object-p ((object my-object)) t)
(defmethod clim-base:inline-object-metrics ((object my-object) stream)
  (declare (ignore stream))
  (values (slot-value object 'width) (slot-value object 'height) 0))  ; 基线在底部
(defmethod clim-base:draw-inline-object ((object my-object) stream x y ascent)
  (declare (ignore ascent))
  ;; 自己决定画什么；x 是左缘，y 是基线
  (clim:draw-rectangle* stream x (- y (slot-value object 'height))
                        (+ x (slot-value object 'width)) y
                        :filled t :ink clim:+red+))
```

## 4. 已经接进来的例子（都是例子，不是框架的一部分）

### 4.1 图片

图片就是 CLIM pattern：`clime:pattern` 已经实现三个方法（度量取 `pattern-width/height`，
基线在图片底部），所以"插图"不需要写任何代码。从文件加载 PNG/JPEG 交给 CLIM 的
`eikonal.clim.bitmaps`，产出的 pattern 直接就能插。

### 4.2 数学公式（例子扩展 `eikonal.math`，默认不加载）

**公式是 Lisp 对象，不是标记文本。** `math-objects.lisp` 是入口：

```lisp
(make-math-formula '(= x (frac (+ (- b) (sqrt (- (^ b 2) (list 4 a c))))
                                 (list 2 a))))
(math (= x (frac a b)))                     ; 同一件事的糖
(insert-document buffer                ; 文档也是对象序列
  (list "Gaussian: "
        (math (= (big int (- infty) (+ infty) (^ e (- (^ x 2)))) (sqrt pi)))
        '(:line) "plain text"))
```

表语法：数字（Lisp 的 `1/2` 比例就是分数）、字符串、符号表里的名字或单个字母、
`+ - * / = < > <= >= neq in`、`frac` `binom` `sqrt`（可带根指数）`^` `_` `over`
`under`、`delim`（围栏名）、`big`（名字 + 上下限 + 正文）、`matrix`/`row`、
`(sin x)` 这类函数名，以及**名字当形式用**：`(subset A (cup B C))`。

built-in 的 Lisp 原生构造形式：

```lisp
(text "if")                         ; 直立文本，不把 sin/lim 当函数
(upright "d")                       ; 直立数学字母
(operator "argmax" x)               ; 自定义直立算子
(operator-limits "argmax" l u body) ; 上下限算子
(fence :paren x)                    ; :BRACKET :BRACE :ANGLE :BAR
                                    ; :DOUBLE-BAR :FLOOR :CEIL
(mid :bar)                          ; 围栏内容里的中间定界符
(left :paren x)                     ; 显式左定界符
(right :paren x)                    ; 显式右定界符
(neg x)                             ; 叠印否定斜线
(lsub i x) (lsup 2 x)               ; 左侧上下标
(lscripts i 2 x)                    ; 左侧上下标同时挂
(lprime f) (rprime f)               ; 左右撇号
(eikonal.math:boxed x)              ; 规则框
(eikonal.math:cancel x)             ; 专用斜线取消
(wide hat x)                        ; 宽重音/符号，横向拉伸到内容宽度
(wide bar x)                        ; 横线
(wide* tilde x)                     ; wide 变体拼法
(wide brace x)                      ; => overbrace
(wide underbrace x)                 ; => underbrace
(eikonal.math:overline x)           ; 上横线
(eikonal.math:underline x)          ; 下横线
(eikonal.math:pmod n)               ; (mod n)
(eikonal.math:overbrace x)          ; 上方横花括号
(eikonal.math:underbrace x)         ; 下方横花括号
(style :text x)                     ; 局部 text style（还有 :display/:script）
(color :red x)                      ; 局部颜色
(with (:color :red :style :text) x) ; 属性组合
(not x)                             ; 语义否定；常见关系映射到 neq/notin/...，否则叠印
(spacing :thin)                     ; :MEDIUM :THICK :NEGATIVE-THIN
                                    ; :QUAD :QQUAD
(above top x) (below bottom x)      ; 任意上下叠放
(array (:left :right) (row ...))    ; 按列对齐的网格
```

`grid` / `cases` / `aligned` 是函数：

```lisp
(eikonal.math:grid '(:left :right)
                   '(row a b) '(row c d))
(eikonal.math:cases '(row x (> x 0))
                    '(row (- x) (<= x 0)))
(eikonal.math:aligned '(row (= a b) (+ c d))
                      '(row (= e f) (+ g h)))
```

矩阵变体是函数，不是新基元：

```lisp
(eikonal.math:pmatrix (row a b) (row c d))
(eikonal.math:bmatrix ...)
(eikonal.math:vmatrix ...)
```

`overset` / `underset` / `stackrel` 也是函数，返回 `(above ...)` / `(below ...)`。

公式可以选行内/显示样式：

```lisp
(make-math-formula expr :style :inline)
(make-math-formula expr :style :display)  ; 默认
```

这些不是 LaTeX 命令，而是 Lisp 形式；每个形式另有同名构造函数，返回同样的数据，
方便程序直接拼公式：

```lisp
(make-math-formula
 (eikonal.math:fence :paren
  (list 'frac (eikonal.math:text "d") (eikonal.math:text "x"))))
```

结构编辑（P3 第一步）：光标落在公式上时，`C-c C-e` 进入结构模式，`C-c C-q` 退出。
路径按参数编号（`(frac a b)` 的 `a` 是 `(0)`，`b` 是 `(1)`），`C-c C-n` / `C-c C-p`
在兄弟间移动，`C-c C-u` 到父级，`C-c C-f` / `C-c C-l` 到首/末子式；`C-c C-r` 替换、
`C-c C-i` 插入兄弟、`C-c C-k` 删除；`C-c C-/` 包成分数，`C-c C-^` 包成上标，
`C-c C-_` 包成下标，`C-c C-s` 包成平方根，`C-c C-t` 在当前位置输入内容
（单字母变量、整数或直立文本）。分数/上下标的参数留空时会生成空槽 `(empty)`（有可见宽度/轮廓）并把焦点移到新槽。公式对象会画蓝色焦点框和结构光标：分数分子/分母、上下标、list 参数、fence 内容、根号内容和矩阵单元格
已经通过 `:source` 盒标记拿到实际排版位置。

颜色是对象的属性：`(make-math-formula '(...) :ink clim:+red+)`。

`noads.lisp` 是它下面那一层：一个字符 → 一个 noad（类从 plain.tex 的 `\mathcode`
来，所以 `+` 是 Bin、`<` 是 Rel，原子间距跟着对）；一个名字 → 符号表里的字形
（CM 没有的走第二个字体：CLIM 建家族表时用 `fc-match` 把 FreeSerif 加成可选的
`:free-serif` 家族，扩展只查询有没有它——Fraktur/粗体/花体/AMS 都在那儿）。符号表
（`symbols.lisp`、`symbols-unicode.lisp`）是生成的数据：名字 → 原子类、字体、码位，
来源是 CM 的 TFM、LaTeX 的 `fontmath.ltx` 和 TeXmacs 的符号表——**TeXmacs 是排版
做法的参考，不是文档的格式**。

显示走 CLIM presentation：框架的 `present-inline-object`（`inline-object.lisp`）
先让对象用自己的方法画出来，再就着同一个盒子记一个 presentation（公式的类型是
`math-formula`，带 `define-presentation-method`），所以 `(clim:present formula
'math-formula :stream s)` 能在光标处画它，命令也能指向它。**绘制不能放进
`with-output-as-presentation` 里面**：presentation 记录在把流出图成图像时不会重放，
离屏绘制会变成空白（审计立刻抓到过这一点）。

公式的盒子里每个字形都按 TeX 的度量摆：`draw-char` 把字形的**墨迹盒**（`symbols-unicode.lisp`
里 `*glyph-ink-box*`，用 fontTools 从显示字体的 `glyf` 表量出来）映射到 TeX 的度量盒上
——根号的勾因此和横杠齐平，括号正好填满自己的盒子。

### 4.3 富文本（例子扩展 `eikonal.rich-text`，默认不加载）

**富文本也是 Lisp 对象**：`make-rich-text` 收下文本和属性，返回一个对象；文档就是这
种对象（和字符串、公式混在一起）的序列。

```lisp
(insert-document buffer
  (list "plain: "
        (make-rich-text "bold and red"
                        :text-style (clim:make-text-style :serif :bold 14)
                        :ink clim:+red+)
        " and "
        (math (= x (frac a b)))))
```

落地的方式是框架本来的模型：**字符进缓冲区 + 一段 decoration 恰好盖住它们**，所以文字
仍然逐字可编辑（每个字符还是一个 item），属性走 §2.1 那套。装饰里同时带着那个富文本
对象（`:presentation`），显示层看到它就在同一段上记一个 CLIM presentation——于是这一段
既是可以逐字编辑的文本，又是命令可以指向的一个对象。

框架侧为这件事加了两处：

- `present-text-span`（`inline-object.lisp`）：文本段已经画好了，这里只在同一矩形上记
  presentation；和 `present-inline-object` 一样，**不能**把绘制放进
  `with-output-as-presentation` 里面（离屏出图时不重放 presentation 记录，会画成空白）。
- `insert-document` / `insert-document-object`（`document.lisp`）：文档是对象序列，
  框架知道字符串和 `(:line)`，其余由扩展加方法——公式、富文本、图片各管各的，一份文档
  可以混着来。

一个富文本对象也可以直接当一个 item 放进缓冲区（它是一个 inline object：有自己的度量
和绘制方法），那时它是**不可分**的一段；要逐字编辑就用插入那条路。

**落盘时装饰会合回对象**（2026-10-20）：`document-of-buffer` 会读每一行装饰上的
`:presentation`，用装饰**当前**覆盖的字符造一个新的 `rich-text`（见
`document-decoration-object` / `document-decoration-presentation-p`）。所以「字符 + 装饰」
这一路不再是单向的：存一次 `.eik` 再读回来，样式还在，改属性也会让
`buffer-modified-p` 变脏。字符串里的换行由 `insert-characters` 拆行并移动已有装饰；
富文本跨行时每行一段装饰，保存会写成相邻的几个 run。

## 5. 明确不在框架范围内

框架只保证这条通路：**属性（decorations）+ 任意对象（inline object）+ 几何协议（view-*）**。
以下都不做，留给相应的扩展：

- LaTeX / 任何标记语言的解析器（把文本变成"该显示成什么"）；
- 特定图片格式的加载与解码（PNG/JPEG/SVG……）；
- 某一种字体的字形保真、Computer Modern 字形轮廓、公式里大运算符的尺寸变体；
- 具体语言的语法分析、font-lock、缩进；
- 公式 ↔ 可编辑文本的往返。

这些以后作为**扩展**进入，走的就是 §3 的接口，不需要改框架。

## 6. 框架层面还缺的

属性迁移（单 item、字符串/多行、区域删除与粘贴）已经接线；剩下的是：

1. **装饰失效粒度**：decoration 一变就整屏重画；应该只重画受影响行往下的部分。
2. **折行**：开关/边距（现在只跟视口宽度），以及按"显示行"而不是"缓冲区行"的 `C-n/C-p`。
3. **首次布局遍历所有行**：`bounding-rectangle*` 要总高/最宽，第一次会把每行都量一遍。
4. **CJK / 字体回退**：CLIM 这一栈只有 DejaVu 的硬编码族映射，没有逐字符回退，CJK 仍是
   `.notdef` 方框——这是 CLIM 侧的活，不是框架的。

## 7. 现状与证据

六个 headless 审计（RasterImage 后端 + 真 TTF，不开窗），全部 0 失败：

| 审计 | 断言 | 覆盖 |
|---|---|---|
| `check-rich-text-framework.lisp` | 16 | 框架本身：核心与扩展入口都不依赖具体实现、外部自定义行内对象可用、decorations 公开 API |
| `check-variable-text-layout.lisp` | 8 | 每行实测宽高、列 → x、命中、bounding、invalidate |
| `check-rich-text.lisp` | 11 | 一行多段样式、行内对象、背景色、非字符 item、像素证据 |
| `check-decoration-editing.lisp` | 21 | 属性随插入/删除/切行/并行移动、删除单位判断 |
| `check-formula-inline.lisp` | 10 | 公式作为行内对象：TeX 盒度量、布局/命中、墨迹 |
| `check-soft-wrap.lisp` | 12 | 折行范围/宽度、不切词、caret 跨行、命中按行、逐行墨迹 |

几个具体数字：

```
一行 4 段      (:TEXT 0 1 0 8) (:TEXT 1 3 8 34) (:OBJECT 3 4 42 30) (:TEXT 4 7 72 …)
行高           32.85（40 号加粗那段）vs 默认 14.78
列 → x         a=8, b=25（加粗 advance 17 vs 默认 8）, 对象后 = 72（对象宽 30）
折行           20 字符 / 窗格 100 -> 行范围 ((0 . 12) (12 . 20))，行宽 (96 64)
               "aaaa bbbb cccc dddd" -> "aaaa bbbb cccc " / "dddd"（不切词）
公式 x²        (width ascent descent) = (20.4 17.3 0) 像素；分数有 13.7 的 depth
```

真实 SDL2 窗口里也验过（`dev/repl/check-live-*.lisp`）：富文本（加粗 + 插图）
重绘正常；281 个字符在 1600px 窗口里折成 3 行（wrap 宽度 1588，行宽 1568/1568/1360，
行高 90.8）。`dev/repl/demo-rich-text.lisp` 把它收成一个可复跑的演示窗口：
4 个逻辑行（等宽正文 / 加粗放大 40 号 + 绿色 + 黄底 / 文字 + 行内图片 / 长行软换行），
几何 `(:wrap-width 1588 :line-heights (30 47 46 151) :line3-rows 5 :layout-width 1568)`。

**增量重绘与 repaint 协议的交界**（2026-09-21 修）：每个 pane 都带
`always-repaint-background-mixin`，所以任何 repaint（expose、滚动、显式
`dispatch-repaint`）都会先用它自己的背景色刷一遍，而这发生在 view 画完之后。增量重绘
按「指纹」跳过没变化的行，于是刷完之后没有任何行被重画，窗口会**一直白着**直到缓冲区
恰好发生变化。修法是 `clim:handle-repaint :after` 里 `forget-painted-state` + 立刻
`clim:replay`（`view/fundamental/view.lisp`）。验证：`demo` 铺好内容后显式
`(clim:dispatch-repaint pane clim:+everywhere+)`，前后两张快照逐字节相同
（10 条文本带 → 10 条文本带）；修之前第二张只剩 1 条（整窗白）。

**指纹要覆盖行的位置**（2026-09-23 修）：原来指纹只有「内容 + 装饰 + 光标在哪一列」，
不含这一行画在哪个 y。而行的 y 是上面每一行的行高累加出来的——上面某一行一变高/变矮
（换字号、插入公式、**窗口刚排布完时换行宽度从 nil 变成真实宽度**），下面所有行都挪了位，
可它们自己的内容没变、指纹就没变，于是**一行都不重画**，屏幕上留下旧位置上的像素：
光标块擦不掉的残影、以及新位置被擦成空白的一整行。现在指纹里带上行顶与行高，位置一变
指纹就变，那一行必然重画。

同时 `line-layout-for` 补了一条不变量：某一行按新 key 重新量出来、行高和
`metric-heights` 里存的不一样时，就 `invalidate-layout` 从这一行起把量过的表作废。
否则「擦的框」（来自 `metric-tops`/`metric-heights`）和「画的框」（来自重新量出来的
行布局）会错开——实测到过光标块 28px 而所在行高 40px 的情形，正是这样擦不干净。
`replay-output-record` 里取位置的顺序也跟着改了：先问布局（可能触发作废），再取行顶
行高，这样擦和画用的是同一个框。

**擦的框与画的框：三段式（2026-09-24）**：重放改成三段，每段用的几何都在同一时刻读出——
A 先把所有可见行的布局量完（量一行会作废它下面各行的行顶），并判断哪些行脏了；
B 对每个脏行擦**「这次要画的框 ∪ 上次画的框」的并集**（行会因为上面某行变高/变矮而上下
挪，只擦新框会把旧像素留在屏幕上：旧位置的光标块成为第二个光标、旧文字叠在新文字上）；
C 从**下往上**画脏行，**外加所有被擦除框压到的行**（一个下移的行的擦除框会越界切进它
上面那一行，那一行自己没变却会被切成只剩字形上半截）。所有擦除都发生在任何绘制之前，
所以上移的行不会擦掉刚画好的行。

**擦除框的落点：后端那一半（2026-09-24 修）**：上面这些「擦的框 == 画的框」的努力，曾经
整个被后端的坐标错误抵消掉——`clim/extensions/render/backend/medium.lisp` 的
`medium-clear-area` 把 sheet 坐标**直接**喂给 `clear-image`，而镜像的像素数组按**设备
坐标**索引（同一文件里的 `medium-draw-rectangle*` / `medium-draw-text*` 都做了设备变换，
只有清屏漏了）。文本窗格原点在窗口里的 (12, 29)，于是每个擦除框都落在文字**上方 29 像素**：
擦第 N 行会切掉第 N−1 行的下半截（那一行不在重画集合里，就永久残缺），光标块则只被擦掉
上半、下半留成蓝竖条。修法是套上 `medium-device-transformation` 并按 `x2<x1`/`y2<y1`
规范化矩形。A/B 验证（`dev/repl/probe-clear-area.lisp`，可复跑）：光标停在第 15 行、只在
一行之内右移 5 次，第 14 行（“binomial:”）的暗像素 旧实现 3438 → 2940（差 −498）/ 修复后
3438 → 3429（差 −9）。教训：编辑器这一侧把几何对齐做得再干净，**擦除最终要落到后端的
正确坐标上**才算数。

> 调试通道的坑（不是编辑器的问题）：从 REPL 线程用 `execute-frame-command` 驱动编辑器时，
> redisplay 跑在那个线程上，而 CLIM 的 SDL2 后端在 redisplay 里会读 SDL2 的全局鼠标
> 状态表，那张表同时被 SDL2 事件循环线程写 → SBCL 报 `Unsafe concurrent operations on
> #<HASH-TABLE>`。REPL 里请只改缓冲区 + 用 `clim:distribute-event` 送按键（见
> `dev/repl/check-live-wrap.lisp`）；布局用到的三张表也已改成 `:synchronized t`。

## 8. 相关提交

- `ae0539e` 每行实测的布局（不等宽/不等高）
- `618fab8` 富文本框架：decorations + 行内对象 + segment
- `83cf279`、`4b6e697` 属性随编辑移动（单 item、切行/并行）
- `b42654c` 背景色
- `1603860` 公式扩展（例子）
- `dd0bf26` 软换行
- repaint 之后重画：`forget-painted-state` + `clim:handle-repaint :after`（见 §7）
- 指纹带上行顶/行高与 `line-layout-for` 的作废不变量（见 §7）
- 三段式重放，以及擦除框的落点在后端（`medium-clear-area` 补设备变换，2026-09-24，见 §7）
