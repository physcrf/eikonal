;;; 审计：跨多个 inline object 的混合选区复制（P4 多父选区）。
;;;
;;;   sbcl --non-interactive --load check-multi-object-copy.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun formula-with (a b)
  (eikonal.math:make-math-formula
   (eikonal.math:seq (eikonal.math:text a) (eikonal.math:text b))
   :style :inline))

(defun internal-position (index path offset)
  (eikonal.document:make-document-position
   index 0 (eikonal.math::formula-internal-coordinate path offset)))

(let* ((f1 (formula-with "aa" "bb"))
       (f2 (formula-with "cc" "dd"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-inline-object f1)
                               (eikonal.document:make-text-run "-")
                               (eikonal.document:make-inline-object f2))))
       (start (internal-position 0 '(0) 1))
       (end (internal-position 2 '(0) 1))
       (fragment (eikonal.editor.base::document-copy-fragment-for-range
                  document
                  (eikonal.document:make-document-range start end)))
       (nodes (eikonal.document:document-fragment-nodes fragment)))
  (check "跨两个公式的复制保留中间文本"
         (equal '("a" "-" "c")
                (mapcar #'eikonal.document:node-text nodes))
         (mapcar #'eikonal.document:node-text nodes))
  (check "结果都是文本节点"
         (every (lambda (node) (eq (eikonal.document:node-kind node) :text)) nodes)
         (mapcar #'eikonal.document:node-kind nodes)))

;;; 起点在公式、终点在普通文本：仍按两个端点裁剪。
(let* ((f1 (formula-with "aa" "bb"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-inline-object f1)
                               (eikonal.document:make-text-run "tail"))))
       (fragment (eikonal.editor.base::document-copy-fragment-for-range
                  document
                  (eikonal.document:make-document-range
                   (internal-position 0 '(1) 0)
                   (eikonal.document:make-document-position 1 2)))))
  (check "公式 + 普通文本的混合复制"
         (equal '("bb" "ta")
                (mapcar #'eikonal.document:node-text
                        (eikonal.document:document-fragment-nodes fragment)))
         (mapcar #'eikonal.document:node-text
                 (eikonal.document:document-fragment-nodes fragment))))

(report-audit :label "多对象混合复制")
(unless (eq :ok (report-audit :label "多对象混合复制"))
  (uiop:quit 1))
(format t "~&@@@ MULTI-OBJECT-COPY-OK~%")
(finish-output)
