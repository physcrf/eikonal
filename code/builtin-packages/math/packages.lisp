;;; 包 EIKONAL.MATH：公式对象与行内对象方法。编辑器侧符号来自 EIKONAL.API；
;;; TYPESETTING 提供 TeX 盒。
(cl:defpackage #:eikonal.math
  (:use
   #:common-lisp)

  (:local-nicknames
   ;; 对象插件的公共面：eikonal.api 已导出 inline-object / decoration /
   ;; document 对象辅助；不再引用 eikonal.editor.base 或 eikonal.base 内部符号。
   (#:api #:eikonal.api)
   (#:tex #:eikonal.typesetting))

  (:export
   ;; A formula as an inline object.
   #:formula
   #:make-formula
   #:make-formula-from-box
   #:formula-box
   #:formula-scale
   #:formula-scale-for-stream
   #:formula-ink
   #:formula-size
   #:formula-expression
   #:formula-style
   #:formula-editor-active-p
   #:formula-editor-path
   #:formula-path-value
   #:formula-path-valid-p
   #:formula-path-string
   #:formula-path-replace
   #:formula-path-insert
   #:formula-path-delete
   #:formula-child-count
   #:formula-child
   #:formula-editor-current
   #:formula-editor-focus
   #:formula-editor-deactivate
   #:formula-editor-focus-parent
   #:formula-editor-focus-child
   #:formula-editor-focus-first
   #:formula-editor-focus-last
   #:formula-editor-focus-next
   #:formula-editor-focus-previous
   #:formula-editor-replace
   #:formula-editor-wrap
   #:formula-editor-type
   #:formula-empty-slot
   #:formula-editor-insert
   #:formula-editor-delete
   #:retypeset-formula
   #:formula-at-point
   #:formula-caret-position
   #:formula-path-at-position
   #:formula-source-box
   #:formula-box-width
   #:formula-box-height
   #:formula-box-depth
   #:draw-tex-box
   ;; 对象 API：公式直接从 Lisp 表达式建，不经过任何标记文本
   #:make-math-formula
   #:math
   #:math-formula-box
   ;; 公式的 built-in 构造形式（都是 quoting 的 Lisp 数据，不是 LaTeX 命令）：
   ;;   (text "if") (upright "d") (operator "argmax" x)
   ;;   (operator-limits "argmax" lower upper body) (fence :paren x)
   ;;   (spacing :thin) (above top x) (below bottom x)
   #:empty
   #:text
   #:upright
   #:operator
   #:operator-limits
   #:fence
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
   ;; 引擎那套 CM 字体（补过度量、加过 Unicode 退化），外面量字形要用
   #:cm-fonts
   ;; 往后解析器如果回来（读某个外部格式），它的入口也在这里导出。
   ))

