;;; 包 EIKONAL.MATH：公式对象与行内对象方法。编辑器侧符号来自 EIKONAL.API；
;;; TYPESETTING 提供 TeX 盒。
(cl:defpackage #:eikonal.math
  (:use
   #:common-lisp)
  ;; 页面方言 2026-12-04：`(sin x)` 这类常用算符是 `(app "sin" x)` 的别名，函数名必须
  ;; 落在本包里、登记成页面操作符。这几个是 SBCL 从 CL 导出的数学函数，包本身不用它们
  ;; （CL:SQRT 那处已限定），所以 SHADOW 掉不会改内部行为。
  (:shadow #:sin #:cos #:tan #:sinh #:cosh #:tanh #:log #:exp)

  (:local-nicknames
   ;; 对象插件的公共面：eikonal.api 已导出 inline-object / decoration /
   ;; document 对象辅助；不再引用 eikonal.editor.base 或 eikonal.base 内部符号。
   (#:api #:eikonal.editor.api)
   (#:tex #:eikonal.math.typesetting))

  (:export
   ;; A formula as an inline object.
   #:formula
   #:make-formula
   #:make-formula-from-box
   #:formula-box
   #:formula-scale
   #:formula-ink
   #:formula-size
   #:formula-typeset-box
   #:formula-sub-boxes
   #:formula-expression
   #:formula-style
   ;; K1a：只读节点树、文本位置 -> 子式路径、节点盒。
   ;; K1b：把公式作为节点替换（一次 document 事务，撤销走 document undo）。
   #:formula-node-range-in
   #:formula-replace-in-document
   #:formula-commit-edit
   ;; Per-view structural editor state (P1): focus/typing/undo belong to a
   ;; document view state, never to the formula object.
   #:formula-edit-state
   #:formula-edit-state-formula
   #:formula-edit-state-node-index
   #:formula-edit-state-node-path
   #:formula-edit-state-refresh
   #:formula-edit-state-path
   #:formula-edit-state-offset
   #:formula-edit-state-clipboard
   #:formula-edit-state-anchor
   #:formula-edit-state-extra-selections
   #:formula-edit-state-text-run
   #:formula-edit-state-typing
   #:formula-edit-state-typing-path
   #:formula-edit-state-undo-stack
   #:formula-edit-state-of
   #:ensure-formula-edit-state
   #:current-formula-edit-state
   #:formula-editor-visible-p
   #:formula-editor-active-p
   #:formula-editor-path
   #:formula-path-value
   #:formula-path-valid-p
   #:formula-path-replace
   #:formula-path-insert
   #:formula-path-delete
   #:formula-child-count
   #:formula-child
   #:formula-content-child-count
   #:formula-metadata-argument-p
   #:formula-editor-current
   #:formula-editor-focus
   #:formula-editor-deactivate
   #:formula-editor-focus-parent
   #:formula-editor-focus-child
   #:formula-editor-focus-first
   #:formula-editor-focus-last
   #:formula-editor-focus-previous
   #:formula-editor-replace
   #:formula-editor-wrap
   ;; MI1：部分结构、自动配对、前向删除、选区 wrap。
   #:*formula-auto-pair-delimiters-p*
   #:formula-editor-forward-delete
   #:*formula-auto-function-templates-p*
   #:formula-editor-delete-key
   #:formula-editor-wrap-selection
   #:formula-selection-subexpression-path
   #:formula-fraction
   #:formula-forward-delete
   #:formula-negate
   #:formula-above
   #:formula-below
   #:formula-table
   #:formula-square-root
   #:formula-editor-type
   #:formula-editor-insert
   #:formula-editor-delete
   #:formula-editor-type-character
   #:formula-editor-backspace
   #:formula-editor-recover
   ;; 结构命令本身也导出，好让 eikon 的文档级键在公式里委托回来。
   #:formula-structure-enter
   #:formula-structure-exit
   #:formula-structure-parent
   #:formula-structure-next
   #:formula-structure-previous
   #:formula-structure-first
   #:formula-structure-last
   #:formula-structure-replace
   #:formula-structure-insert
   #:formula-structure-delete
   #:formula-structure-type
   ;; `.eikon` formula commands (content integration; core eikon does not
   ;; reference these symbols).
   #:eikon-insert-formula
   #:eikon-insert-inline-formula
   #:eikon-insert-display-formula
   #:eikon-edit-formula
   #:formula-structure-fraction
   #:formula-structure-superscript
   #:formula-structure-subscript
   #:formula-structure-sqrt
   #:formula-editor-undo
   #:formula-editor-redo
   ;; P4 第一步：TeXmacs 式输入的交互层（空公式/空槽/退出）。
   #:insert-formula
   #:insert-formula-at-caret
   #:formula-next-empty-slot
   #:formula-previous-empty-slot
   #:formula-exit
   #:formula-complete-symbol
   #:formula-editor-complete-symbol
   #:formula-editor-complete-variant
   #:formula-insert-template
   #:formula-editor-insert-template
   #:formula-insert-symbol
   #:formula-choose-symbol
   #:formula-choose-template
   #:formula-editor-insert-symbol
   #:formula-mark-subexpression
   #:formula-editor-mark
   #:formula-editor-select-parent
   #:formula-completion-hint
   #:formula-symbol-candidates
   #:formula-symbol-for-name
   #:formula-editor-add-selection
   #:formula-add-selection
   #:formula-select-parent
   #:formula-editor-clear-mark
   #:formula-selection-paths
   #:formula-selection-values
   #:formula-copy-subexpression
   #:formula-cut-subexpression
   #:formula-paste-subexpression
   #:formula-editor-copy
   #:formula-editor-cut
   #:formula-editor-paste
   #:formula-editor-next-empty-slot
   #:formula-editor-previous-empty-slot
   #:formula-editor-exit
   #:formula-editor-move
   #:activate-structure-formula
   #:deactivate-structure-formula
   #:retypeset-formula
   #:formula-at-point
   #:formula-caret-position
   #:formula-path-at-position
   #:formula-source-box
   #:formula-cell-box
   #:formula-ink-box
   #:formula-cell-index
   #:formula-cell-paths
   #:formula-box-width
   #:formula-box-height
   #:formula-box-depth
   ;; 对象 API：公式直接从 Lisp 表达式建，不经过任何标记文本
   #:make-math-formula
   #:math
   #:math-formula-box
   ;; 公式的 built-in 构造形式（都是 quoting 的 Lisp 数据，不是 LaTeX 命令）：
   ;;   (text "if") (upright "d") (operator "argmax" x)
   ;;   (operator-limits "argmax" lower upper body) (fence :paren x)
   ;;   (spacing :thin) (above top x) (below bottom x)
   #:empty
   #:ref
   #:text
   #:upright
   ;; 页面方言的三个短名（2026-12-04）：op / lim / app
   #:op
   #:lim
   #:app
   #:uprt
   #:spc
   #:application-head-name
   ;; 常用算符别名（页面写 `(sin x)`）：等号右边就是 `(app "sin" x)`。
   #:sin #:cos #:tan #:cot #:sec #:csc
   #:sinh #:cosh #:tanh #:arcsin #:arccos #:arctan
   #:log #:ln #:exp
   #:sgn #:det #:Re #:Im #:dim #:ker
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
   #:hphantom
   #:vphantom
   #:smash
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
   ;; 字母字体变体（黑板体/花体/哥特体/粗体）；命令展开成变体字形。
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
   ;; MC1：公式语义节点、构造器与写回。页面只认这些构造器。
   #:formula-tree
   #:formula-tree-p
   #:math-node
   #:node-arguments
   #:node-head-name
   #:node->form
   #:node->latex
   #:formula->latex
   ;; 文本模式的 LaTeX 转义；导出层（eikonal.eikon）与公式导出共用。
   #:latex-escape
   ;; EX4.2：:ASCII 通道的两个动态变量（导出层绑定，审计读 warning 列表）。
   #:*latex-symbol-style*
   #:*latex-ascii-symbol-warnings*
   #:formula-break-pieces
   #:latex-string->node
   #:node->mathml
   #:formula->mathml
   #:mathml-string->node
   #:node->expression
   #:node-equal
   #:coerce-formula-node
   #:formula-node
   #:formula-label
   #:formula-number
   #:number-formulas
   #:number-document-formulas
   ;; 基本数学命令库已拆到包 EIKONAL.MATH.BASE（BASE/ 目录，独立系统）：
   ;; 名字 -> MATH-COMMAND 的查询表不再从 EIKONAL.MATH 导出。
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
   #:array*
   #:grid-cell
   #:negate
   #:factorial
   #:ldelim
   #:application
   #:pmod
   #:overset
   #:underset
   #:stackrel
   ;; 引擎那套 CM 字体（补过度量、加过 Unicode 退化），外面量字形要用
   #:cm-fonts
   ;; 往后解析器如果回来（读某个外部格式），它的入口也在这里导出。
   ))
