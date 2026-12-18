;;;; symbols-extra.lisp -- 基本符号表的补充（手写，与生成的 SYMBOLS.LISP 并列）。
;;;;
;;;; SYMBOLS.LISP 是生成文件：它只收「LaTeX fontmath.ltx 与 TeXmacs 名字表**都有**」
;;;; 的那些名字。于是 \uparrow、\downarrow、\updownarrow 这类在 cmsy 里明明有字形、
;;;; 却因为 TeXmacs 用 fence 名字（uparrow 也是定界符）而没进符号表的算符，就成了
;;;; 「known 但画不出来」：UNICODE-FALLBACK 给 (family 0, code #x2191)，而 cmr 没有
;;;; 这个码位，宽度为零，屏幕上什么也没有。
;;;;
;;;; 这里补的是**槽位可核对**的那一批：family/code 直接取自 *FENCES* 的「小号」一栏
;;;; （同一个 cmsy 字形，定界符和大小的关系本来就是这样对应的）。没有把握的
;;;; （\hbar、\mapsto、\models、\angle、\vdots、\ddots……）不在这里猜槽位：
;;;; 它们要等 SYMBOLS.LISP 的生成器把 fontmath.ltx 的完整表吃进来，见
;;;; commands.lisp 文件头的「缺口」一段。
(cl:in-package #:eikonal.math)

(defparameter *extra-symbols*
  ;; (name unicode class family code)。\uparrow 一族在 TeX 里是关系符（class 3），
  ;; 间距跟 = < > 一致；这一点照 fontmath.ltx 的分类，不按「箭头」想当然。
  '(("uparrow"     #x2191 :rel 2 34)
    ("downarrow"   #x2193 :rel 2 35)
    ("updownarrow" #x2195 :rel 2 108)
    ("Uparrow"     #x21D1 :rel 2 42)
    ("Downarrow"   #x21D3 :rel 2 43)
    ("Updownarrow" #x21D5 :rel 2 109)
    ;; Plain \|/\Vert/\vert are mathord bars in CM cmsy, not the literal
    ;; letters "vert"; the \| command resolves to the name Vert.
    ("Vert"        #x2016 :ord 2 107)
    ("vert"        #x2223 :ord 2 106)
    ("|"           #x007C :ord 2 106)
    ("lbrace"      #x007B :open 2 102)
    ("rbrace"      #x007D :close 2 103)
    ;; The plain \langle/\rangle are CM cmsy glyphs with Open/Close classes;
    ;; leaving them to the Unicode fallback made them both wider and shallower.
    ("langle"      #x27E8 :open 2 104)
    ("rangle"      #x27E9 :close 2 105))
  "补进 *SYMBOLS* 的算符：(name unicode class family code)。

槽位与 *FENCES* 的「小号」一致：uparrow 2/34、downarrow 2/35、updownarrow 2/108、
Uparrow 2/42、Downarrow 2/43、Updownarrow 2/109。")

(defparameter *extra-name-aliases*
  ;; 与 NOADS.LISP 的 *ASCII-NAME-ALIASES* 同一张表，只是这些名字在核心加载时还
  ;; 没有定义（它们在 SYMBOLS.LISP 之后、NOADS.LISP 之前），所以放这里一起并进去。
  '(("to" . "rightarrow")
    ("le" . "leq")
    ("ge" . "geq")
    ("ne" . "neq")
    ("Re" . "frak-R")
    ("Im" . "frak-I")
    ("dots" . "ldots"))
  "别名 -> 符号表里的正式名字。

`to`/`le`/`ge`/`ne` 是键盘写法，`Re`/`Im` 在 TeX 里就是 frak-R/frak-I 那两个
花体字母，`dots` 是 `ldots` 的常见写法。")

(defun extra-symbol-entry (name)
  "NAME 在补充表里的条目；没有给 NIL。"
  (assoc name *extra-symbols* :test #'string=))
