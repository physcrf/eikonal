;;;; 包 EIKONAL.MATH.BASE：基本数学命令库。
;;;;
;;;; 两层内容：
;;;;   1. **基本命令（构造器）**：SEQ / VAR / FRAC / SUP / DELIM / OPERATOR /
;;;;      UPRIGHT / SPACING / RELATION … —— 在 Lisp 里「写一条数学命令」用的函数。
;;;;      实现仍由 EIKONAL.MATH 的节点层提供；本包把它们收成**命令面**，领域包
;;;;      （notation/calculus/quantum/…）只用这一层，不再直接 reach 进核心。
;;;;   2. **命令目录**（COMMANDS.LISP）：名字 -> MATH-COMMAND（种类/字形/LaTeX/
;;;;      说明），供补全、模板、文档与导出查。
;;;;
;;;; 和 EIKONAL.MATH 分开：核心放公式对象、排版与结构编辑；本包放「TeX 本来就有的
;;;; 基本命令」。各领域包（notation/calculus/quantum/units/…）建在本包上，只从
;;;; 本包取命令。
(cl:defpackage #:eikonal.math.base
  (:use #:common-lisp)
  (:import-from #:eikonal.math
                ;; 生成/手写的符号与命令表：投影到本包的目录，不复制数据。
                #:*symbols*
                #:*extra-symbols*
                #:*composite-symbols*
                #:*function-names*
                #:*limit-function-names*
                #:*binary-function-names*
                #:*big-operators*
                #:*fences*
                #:*ascii-name-aliases*
                #:+latex-composite-symbols+
                #:+latex-function-names+
                #:latex-symbol-command
                #:latex-delimiter-name
                ;; 基本命令（节点构造器）：实现留在核心，这里重新导出成命令面。
                #:empty
                #:ref
                #:text
                #:upright
                #:operator
                #:operator-limits
                #:fence
                #:delim
                #:mid
                #:left
                #:right
                #:neg
                #:lsub
                #:lsup
                #:lscripts
                #:lprime
                #:rprime
                #:boxed
                #:cancel
                #:overbrace
                #:underbrace
                #:overline
                #:underline
                #:pmod
                #:wide
                #:wide*
                #:style
                #:color
                #:with
                ;; 字母字体变体
                #:math-alphabet
                #:mathbb
                #:bb
                #:mathcal
                #:cal
                #:mathfrak
                #:frak
                #:mathbf
                #:bf
                #:bm
                #:boldsymbol
                #:spacing
                #:above
                #:below
                #:overset
                #:underset
                #:stackrel
                #:pmatrix
                #:bmatrix
                #:vmatrix
                #:bmatrix*
                #:grid
                #:cases
                #:aligned
                #:seq
                #:var
                #:num
                #:plus
                #:minus
                #:times
                #:divide
                #:frac
                #:binom
                #:radical
                #:big
                #:sub
                #:sup
                #:accent
                #:row
                #:matrix
                #:array-form
                #:negate
                #:factorial
                #:ldelim
                #:application)
  (:export
   ;; 一条命令的记录与取值
   #:math-command
   #:math-command-name
   #:math-command-kind
   #:math-command-glyph
   #:math-command-latex
   #:math-command-doc
   ;; 登记与查询
   #:register-math-command
   #:find-math-command
   #:math-command-p
   #:math-command-names
   #:math-command-completion-names
   #:canonical-command-name
   ;; 基本命令（构造器）的重新导出：写公式与扩展命令都用这一层。
   #:empty
   #:ref
   #:text
   #:upright
   #:operator
   #:operator-limits
   #:fence
   #:delim
   #:mid
   #:left
   #:right
   #:neg
   #:lsub
   #:lsup
   #:lscripts
   #:lprime
   #:rprime
   #:boxed
   #:cancel
   #:overbrace
   #:underbrace
   #:overline
   #:underline
   #:pmod
   #:wide
   #:wide*
   #:style
   #:color
   #:with
   ;; 字母字体变体
   #:math-alphabet
   #:mathbb
   #:bb
   #:mathcal
   #:cal
   #:mathfrak
   #:frak
   #:mathbf
   #:bf
   #:bm
   #:boldsymbol
   #:spacing
   #:above
   #:below
   #:overset
   #:underset
   #:stackrel
   #:pmatrix
   #:bmatrix
   #:vmatrix
   #:bmatrix*
   #:grid
   #:cases
   #:aligned
   #:seq
   #:var
   #:num
   #:plus
   #:minus
   #:times
   #:divide
   #:frac
   #:binom
   #:radical
   #:big
   #:sub
   #:sup
   #:accent
   #:row
   #:matrix
   #:array-form
   #:negate
   #:factorial
   #:ldelim
   #:application))
