;;;; Math package: formulas as inline objects.
;;;;
;;;; A formula is a buffer item that knows its own size and how to draw itself,
;;;; which is all the fundamental view needs (see INLINE-OBJECT.LISP in the core
;;;; and documentation/rich-text.md).  The size and the drawing come from the
;;;; TYPESETTING library, which typesets to TeX boxes; here we walk those boxes
;;;; with CLIM instead of emitting SVG.
;;;;
;;;; MATH-OBJECTS.LISP is the way in: a formula is a Lisp expression
;;;; ((= x (frac (- b) (* 2 a)))), MAKE-MATH-FORMULA typesets it into a FORMULA
;;;; object, and the buffer holds it like a character.  NOADS.LISP is what it is
;;;; built on -- a character or a name to a noad -- and there is no input format
;;;; anywhere: a document is a list of objects.
;;;;
;;;; METRICS.LISP fills in the Computer Modern metrics the engine's own font
;;;; tables are missing (most of cmsy), so that a symbol it has no data for is
;;;; still typeset instead of silently vanishing from the formula.  UNICODE.LISP
;;;; does the same for symbols Computer Modern has no glyph for at all
;;;; (<bbb-R>): the text font has the character, so it is drawn as that
;;;; character with borrowed metrics.
;;;;
;;;; This is a package like any other: the core does not depend on it, and it
;;;; does not depend on the core's application system, only on its base.

(defsystem "eikonal.math"
  :license "BSD"
  ;; 只依赖公共插件 API：inline-object / decoration / document 对象辅助都由
  ;; EIKONAL.API 导出，不再引用 EIKONAL.EDITOR.BASE 或 EIKONAL.BASE 内部符号。
  ;; CLIM 提供绘制与 presentation；TYPESETTING 提供 TeX 盒。
  :depends-on ("eikonal.api"
               "eikonal.clim"
               "eikonal.typesetting")
  :serial t
  :components ((:file "packages")
               (:file "symbols")
               (:file "symbols-unicode")
               (:file "unicode")
               (:file "cm-metrics")
               (:file "metrics")
               (:file "noads")
               (:file "formula")
               (:file "math-objects")
               (:file "structure")))
