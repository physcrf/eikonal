;;;; footnote.lisp --- DE1.3 行内脚注对象。
;;;;
;;;; 脚注是文档级增量元素：正文里是一个行内对象，注文是它自己的文档子树。
;;;; 注文按普通文档节点保存/读入/导出，但脚注本身不保存编号：编号由文档顺序
;;;; 在排版/导出前派生到运行时槽里（DE2.6 的 :footnote-marker 槽会接这组默认值）。
;;;;
;;;; 目前页面里它是核心操作符 `(footnote (document ...))`；页面依赖收集会把
;;;; 注文里的公式/图片等 provider 一并写进 preamble。注文内不允许再嵌脚注。
(in-package #:eikonal.eikon)

;;; ---------------------------------------------------------------------------
;;; 对象与运行时显示
;;; ---------------------------------------------------------------------------

(defparameter *footnote-marker-scale* 0.65
  "脚注上标相对正文字号的缩放。")

(defparameter *footnote-marker-rise* 0.35
  "脚注上标相对正文基线的抬升（按正文字号的比例）。")

(defclass footnote-object ()
  ((%body :initarg :body :reader footnote-body
          :documentation "脚注正文：一个普通文档（可含段落、列表、行内对象）。")
   (%number :initform nil :accessor footnote-number
            :documentation "运行时派生编号；不保存，排版/导出前由文档顺序重算。"))
  (:documentation
   "A footnote reference with its own content document.  The number is derived
from document order and is never serialized."))

(defun footnote-object-p (object)
  "True when OBJECT is a footnote object."
  (typep object 'footnote-object))

(defun %footnote-body-document (body)
  (etypecase body
    (eikonal.document:document body)
    (list (eikonal.document:make-simple-document :nodes body))))

(defun %footnote-body-contains-footnote-p (body)
  (some (lambda (object)
          (typep object 'footnote-object))
        (eikonal.document:document-objects body)))

(defun make-footnote (&key body)
  "Build a footnote object around BODY (a document or node list).

The body must not contain another footnote: footnotes are intentionally flat."
  (let ((body (%footnote-body-document body)))
    (when (%footnote-body-contains-footnote-p body)
      (error "脚注正文里不能再嵌脚注。"))
    (make-instance 'footnote-object :body body)))

(defun footnote (body-page)
  "Page operator: build a footnote from BODY-PAGE, an eikonal.page:document.

The page form is `(footnote (document ...))`; the inner document is a normal
page body, whose nodes become the footnote body document.  Nested footnotes
are rejected just as in MAKE-FOOTNOTE."
  (unless (typep body-page 'eikonal.page:document)
    (error "footnote 的正文必须是页面文档，得到 ~s。" (type-of body-page)))
  (let* ((nodes (eikon-figure-objects-as-blocks
                 (eikonal.base:document-nodes-from-page-elements
                  (eikonal.page:document-elements body-page))))
         (body (eikonal.document:make-simple-document :nodes nodes)))
    (make-footnote :body body)))

;;; ---------------------------------------------------------------------------
;;; 编号与显示文本
;;; ---------------------------------------------------------------------------

(defun %footnote-marker-render-text (object)
  (if (integerp (footnote-number object))
      (format nil "~d" (footnote-number object))
      "?"))

(defun footnote-marker-text (object)
  "The accessible marker text, e.g. `[1]` before the marker slot exists."
  (format nil "[~a]" (%footnote-marker-render-text object)))

(defun eikon-update-footnotes (document)
  "Assign runtime footnote numbers in document order; return the objects.

This only refreshes the runtime NUMBER slot, not the document tree; saving and
undo never see the numbers."
  (let ((number 0)
        (objects '()))
    (dolist (object (eikonal.document:document-objects
                     document :type 'footnote-object))
      (setf (footnote-number object) (incf number))
      (push object objects))
    (nreverse objects)))

(defmethod eikonal.document:document-prepare-display ((document eikon-document))
  "Refresh derived footnote numbers before layout/export."
  (eikon-update-footnotes document)
  nil)

(defun eikon-endnote-area-document (document footnotes)
  "Build the read-only endnote-area projection for FOOTNOTES.

The result is a fresh document that shares the author body nodes; it is only
painted by the continuous view and never saved or inserted into DOCUMENT."
  (let ((nodes (list (eikonal.document:make-block :rule nil))))
    (dolist (footnote footnotes)
      (push (eikonal.document:make-block
             :footnote-entry
             (cons (eikonal.document:make-text-run
                    (concatenate 'string
                                 (footnote-marker-text footnote) " "))
                   (coerce (eikonal.document:document-nodes
                            (footnote-body footnote))
                           'list)))
            nodes))
    (make-eikon-document
     :nodes (nreverse nodes)
     :style (eikon-document-style document)
     :style-name (eikon-document-style-name document)
     :style-missing-p (eikon-document-style-missing-p document))))

(defmethod eikonal.document:document-display-endnotes ((document eikon-document))
  "The generic continuous view's derived endnote area, or NIL without footnotes."
  (let ((footnotes (eikon-update-footnotes document)))
    (when footnotes
      (eikon-endnote-area-document document footnotes))))

;;; ---------------------------------------------------------------------------
;;; 文档对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:document-object-kind ((object footnote-object))
  (declare (ignore object))
  :footnote)

(defmethod api:document-object-plain-text ((object footnote-object))
  "脚注正文的文字（内容侧）；显示侧用上标编号。"
  (eikonal.document:document-plain-text (footnote-body object)))

(defmethod api:document-object-display-text ((object footnote-object))
  "标号只在引用点显示；正文由注文区/导出呈现。"
  (footnote-marker-text object))

(defmethod api:inline-object-p ((object footnote-object))
  (declare (ignore object))
  t)

(defmethod api:inline-object-metrics ((object footnote-object) stream)
  (let* ((render (%footnote-marker-render-text object))
         (style (eikonal.clim:medium-text-style stream))
         (size (or (ignore-errors (eikonal.clim:text-style-size style)) 10))
         (scale *footnote-marker-scale*))
    (values (or (ignore-errors
                 (* scale (eikonal.clim:stream-string-width stream render)))
                (* scale size (length render) 0.5))
            (* size 0.75)
            (* size 0.25))))

(defmethod api:inline-object-typeset-box ((object footnote-object)
                                          &key stream width document numbering
                                            metrics)
  (declare (ignore stream width document numbering))
  (let* ((render (%footnote-marker-render-text object))
         (scale *footnote-marker-scale*)
         (measured (and metrics
                        (nth-value 0 (eikonal.typesetting:measure-run
                                      metrics nil render)))))
    (eikonal.typesetting:make-hbox
     :width (max 0.0 (* scale (or measured (length render))))
     :height (if metrics
                 (nth-value 1 (eikonal.typesetting:measure-run metrics nil render))
                 10.0)
     :depth (if metrics
                (nth-value 2 (eikonal.typesetting:measure-run metrics nil render))
                2.0))))

(defmethod eikonal.typesetting.clim:inline-object-caret-cover-p ((object footnote-object))
  "脚注标记本身是文字：光标格盖住整个上标数字。"
  (declare (ignore object))
  t)

(defmethod eikonal.typesetting.clim:inline-object-caret-extent ((object footnote-object)
                                                                ascent descent &key style)
  "光标块贴住上标数字，而不是整行高。"
  (let* ((base-size (or (and style
                             (ignore-errors (eikonal.clim:text-style-size style)))
                        (max 6 (round ascent))))
         (small-size (max 6 (round (* base-size *footnote-marker-scale*))))
         (k (/ small-size base-size))
         (rise (* *footnote-marker-rise* base-size)))
    (values rise (* ascent k) (* descent k))))

(defmethod api:draw-inline-object ((object footnote-object) stream x y ascent)
  "Draw the footnote marker as a superscript number at the reference point."
  (declare (ignore ascent))
  (let* ((render (%footnote-marker-render-text object))
         (style (eikonal.clim:medium-text-style stream))
         (size (or (ignore-errors (eikonal.clim:text-style-size style)) 10))
         (small (or (ignore-errors
                     (eikonal.clim:make-text-style
                      (eikonal.clim:text-style-family style)
                      (eikonal.clim:text-style-face style)
                      (max 6 (round (* size *footnote-marker-scale*)))))
                    style)))
    (eikonal.clim:with-drawing-options
        (stream :text-style small
                :ink (or eikonal.typesetting.clim:*inline-object-ink*
                         eikonal.clim:+black+))
      (eikonal.clim:draw-text* stream render x
                               (- y (* *footnote-marker-rise* size))))))

;;; ---------------------------------------------------------------------------
;;; 页面序列化
;;; ---------------------------------------------------------------------------

(defmethod make-load-form ((object footnote-object) &optional environment)
  (declare (ignore environment))
  `(,(find-symbol "FOOTNOTE" "EIKONAL.EIKON")
    ,(eikonal.page:document-form
      (eikonal.base:document-page-elements (footnote-body object)))))

;;; ---------------------------------------------------------------------------
;;; 注册
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  ;; 脚注是核心文档元素：页面操作符归 :core，不把 eikonal.eikon 写进
  ;; :requires；注文里的公式/图片等 provider 仍由 page-form-providers 收集。
  (eikonal.page:define-page-operator 'footnote :provider :core
                                      :documentation "造一个行内脚注对象。")
  (api:register-document-object-kind :footnote
                                     :package "eikonal.eikon"
                                     :capability :inline.object
                                     :documentation "带正文子树的脚注引用。"))
