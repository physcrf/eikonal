;;; 审计：引用文字分派与行内盒（XR1 X2）。
;;;
;;;   sbcl --non-interactive --load check-cross-reference-render.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun heading (text level label)
  (eikonal.document:make-block
   :heading (list (eikonal.document:make-text-run text))
   :attributes (list :level level :label label)))

(defun formula (expression label)
  (eikonal.math:make-math-formula expression :label label))

(defun inline-object (object)
  (eikonal.document:make-inline-object object))

(defparameter *document*
  (eikonal.document:make-simple-document
   :nodes (list (heading "Chapter" 1 "ch/one")
                 (inline-object (formula (eikonal.math:seq (eikonal.math:var "a") #\= 1)
                                  "eq/one"))
                 (inline-object (eikonal.eikon:cross-reference "eq/one"))
                 (inline-object (eikonal.eikon:cross-reference "ch/one")))))

(defparameter *index* (eikonal.eikon:cross-reference-index *document*))
(defparameter *cross-reference* (eikonal.document:node-object
                           (eikonal.document:document-node-at *document* 2)))

(eikonal.eikon:relink-cross-references *document*)

(check "公式引用文字是 式 (1)"
       (equal (eikonal.eikon:cross-reference-display-text
               *cross-reference* :document *document*)
              "式 (1)"))
(check "章节引用文字是原始节号"
       (equal (eikonal.eikon:cross-reference-display-text
               (eikonal.eikon:cross-reference "ch/one")
               :document *document*)
              "1")
       (format nil "~s" (eikonal.eikon:cross-reference-display-text
                         (eikonal.eikon:cross-reference "ch/one")
                         :document *document*)))
(check "悬空引用不抛错且显示 label"
       (let ((object (eikonal.eikon:cross-reference "missing/one")))
         (equal (eikonal.eikon:cross-reference-display-text
                 object :document *document*)
                "⟦未定义: missing/one⟧")))

;;; 行内盒：用 CLIM metrics 量文字，宽度为正、高度/深度非零。
(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 500 :height 200)
  (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
         (box (eikonal.editor.api:inline-object-typeset-box
               *cross-reference* :stream stream :document *document* :metrics metrics)))
    (check "引用对象返回行内盒" (not (null box)))
    (check "引用盒宽为正" (plusp (eikonal.typesetting:box-width box))
           (format nil "~a" (eikonal.typesetting:box-width box)))
    (check "引用盒高/深非零"
           (plusp (+ (eikonal.typesetting:box-height box)
                     (eikonal.typesetting:box-depth box))))
    (check "排版时缓存解析文字"
           (equal (eikonal.eikon:cross-reference-display-text *cross-reference*) "式 (1)"))))

;;; typeset-document 把 document 放进 context，引用盒进入版面。
(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 500 :height 200)
  (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
         (layout (eikonal.typesetting:typeset-document
                  *document* metrics :width 500))
         (object-boxes '()))
    (loop for line across (eikonal.typesetting:layout-lines layout)
          do (loop for box in (coerce (eikonal.typesetting:line-box-boxes line) 'list)
                   when (typep box 'eikonal.editor.api:typeset-object-box)
                     do (push box object-boxes)))
    (check "版面里有两个引用对象盒"
           (= (count-if (lambda (box)
                          (typep (eikonal.editor.base:typeset-object-box-object box)
                                 'eikonal.eikon:cross-reference))
                        object-boxes)
              2)
           (format nil "~d 个对象盒" (length object-boxes)))
    (check "引用对象盒宽度为正"
           (every (lambda (box)
                    (plusp (eikonal.typesetting:box-width box)))
                  object-boxes))))

;;; 删除目标后文字悬空；索引重建后恢复。
(let ((document (eikonal.document:make-simple-document
                 :nodes (list (inline-object (formula (eikonal.math:seq 1) "eq/x"))
                              (inline-object (eikonal.eikon:cross-reference "eq/x")))))
      (cross-reference nil))
  (eikonal.eikon:relink-cross-references document)
  (setf cross-reference (eikonal.document:node-object
                   (eikonal.document:document-node-at document 1)))
  (eikonal.document:document-delete
   document
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:make-document-position 1 0)))
  (check "删除目标后引用文字悬空"
         (equal (eikonal.eikon:cross-reference-display-text
                 cross-reference :document document)
                "⟦未定义: eq/x⟧"))
  (eikonal.document:document-undo document)
  (check "undo 恢复目标后引用文字复活"
         (equal (eikonal.eikon:cross-reference-display-text
                 cross-reference :document document)
                "式 (1)")))

(report-audit :label "引用渲染检查")
