;;;; 占位符对象的「插入文档」与 CLIM 构造器的页面操作符登记。
;;;;
;;;; EX1.1 之后，pattern / box-object / placeholder 的度量与绘制在
;;;; `eikonal.typesetting.clim`；这里只留依赖 eikonal.base / eikonal.page 的 GUI 部分。
(cl:in-package #:eikonal.editor.base)

(defmethod insert-document-object (buffer cursor
                                   (object doc:placeholder-object))
  "Put a PLACEHOLDER-OBJECT into BUFFER as one inline-object node; it stays data."
  (base:insert-nodes-at-cursor
   buffer cursor
   (list (doc:make-inline-object object)))
  :object)

;;; ---------------------------------------------------------------------------
;;; CLIM constructors as core page operators
;;; ---------------------------------------------------------------------------
;;;
;;; CLIM objects embedded in a document (a formula's :INK, a rich-text
;;; :TEXT-STYLE) have MAKE-LOAD-FORM methods that return CLIM constructors.
;;; They are part of the editor runtime, not a page provider a header can load,
;;; so the whitelist registers them as :CORE here (EF1 §3.3/§3.6).

(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'eikonal.clim.internals::make-named-color
                                     :provider :core
                                     :documentation "CLIM 的命名颜色。")
  (eikonal.page:define-page-operator 'eikonal.clim:make-text-style
                                     :provider :core
                                     :documentation "CLIM 的文本样式。"))
