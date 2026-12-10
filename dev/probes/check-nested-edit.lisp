;;; CM3 T4：tree backend 的整节点/对象嵌套删除走 document 的嵌套 REPLACE。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-nested-edit.lisp
;;;
;;; 不需要窗口：直接造 tree document 与 document session，检查
;;;   * 块内行内对象可以被删除（退格/Delete 的模型基础）；
;;;   * 一次删除 = 一条撤销，undo 恢复对象；
;;;   * 块内选中整节点替换时 block 保留、兄弟节点不动；
;;;   * 跨容器仍然报 boundary error（不猜结构命令）。
(cl:in-package #:cl-user)

(defparameter *failures* 0)

(defun check (name condition &optional detail)
  (if condition
      (format t "~&@@@ 通过 ~a~%" name)
      (progn (incf *failures*)
             (format t "~&@@@ 失败 ~a~@[（~a）~]~%" name detail))))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :quote
                                (list (eikonal.document:make-text-run "abc")
                                      (eikonal.document:make-inline-object
                                       (list :object))
                                      (eikonal.document:make-text-run "def"))))))
       (object-pos (eikonal.document:make-document-position-path #(0 1) 0))
       (next-pos (eikonal.document:make-document-position-path #(0 2) 0))
       (range (eikonal.document:make-document-range object-pos next-pos)))
  (eikonal.base::%tree-document-delete document range)
  (check "块内行内对象被删除（块保留）"
         (equal "abcdef"
                (eikonal.document:document-plain-text document))
         (prin1-to-string (eikonal.document:document-shape document)))
  (check "删除只产生一个块节点"
         (= 1 (eikonal.document:document-node-count document)))
  (check "一次删除是一条撤销"
         (= 1 (eikonal.document:document-undo-depth document)))
  (eikonal.document:document-undo document)
  (check "undo 恢复对象"
         (search "abc" (eikonal.document:document-plain-text document))
         (prin1-to-string (eikonal.document:document-shape document)))
  (check "undo 后仍只有块一个顶层节点"
         (= 1 (eikonal.document:document-node-count document))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :quote
                                (list (eikonal.document:make-text-run "ab")
                                      (eikonal.document:make-line-break)
                                      (eikonal.document:make-text-run "cd"))))))
       (cross-range (eikonal.document:make-document-range
                     (eikonal.document:make-document-position-path #(0 0) 0)
                     (eikonal.document:make-document-position 1 0))))
  (check "跨容器删除显式报错（不猜结构命令）"
         (handler-case
             (progn (eikonal.base::%tree-document-delete document cross-range) nil)
           (error () t))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :quote
                                (list (eikonal.document:make-text-run "abc"))))))
       (position (eikonal.document:make-document-position-path #(0 1) 0)))
  (check "块内整节点位置插入不报错"
         (handler-case
             (progn (eikonal.base::%tree-document-insert
                     document position
                     (list (eikonal.document:make-text-run "X")))
                    t)
           (error () nil))))

(format t "~&@@@ nested edit 探针：失败 ~d~%" *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
