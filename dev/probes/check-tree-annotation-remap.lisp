;;; DP1.2 的调用点回归：跨 run / 表格重建块时要带上注解映射，不能只修映射函数。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-tree-annotation-remap.lisp
;;;
;;; 覆盖：
;;;   1. 代码块里跨 run 的替换：被替换子节点里的注解丢掉，后面的注解按下标平移；
;;;   2. 表格跨格替换：被重写单元格里的注解丢掉，其他单元格的注解原样保留。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defun text (string) (eikonal.document:make-text-run string))
(defun pos (path &optional (offset 0))
  (eikonal.document:make-document-position-path (coerce path 'vector) offset))
(defun path (position)
  (coerce (eikonal.document:document-position-path position) 'list))
(defun annotation-path (annotation)
  (list (path (eikonal.document:annotation-start annotation))
        (path (eikonal.document:annotation-end annotation))))

(defvar *ok* 0 "本次探针通过的场景数。")

(let ((document (eikonal.base:make-tree-document
                 :nodes (list (eikonal.document:make-block
                               :code (list (text "ab") (text "cd") (text "ef")))))))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos #(0 1) 0) (pos #(0 1) 2)
                                     (list :inside t)))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos #(0 2) 0) (pos #(0 2) 2)
                                     (list :after t)))
  ;; 跨 run：把 child 0 的 "b" 到 child 1 的 "d" 换成 "X"。
  (eikonal.base::%tree-block-edit
   document (pos #(0 0) 1) (pos #(0 1) 1) (list (text "X")))
  (let ((annotations (eikonal.document:document-annotations document)))
    (format t "~&annotations=~s~%" (mapcar #'annotation-path annotations))
    (when (and (= 1 (length annotations))
               (equal '((0 3) (0 3)) (annotation-path (first annotations)))
               (equal (list :after t)
                      (eikonal.document:annotation-attributes (first annotations))))
      (incf *ok*))))

;; 表格：table(row(cell "a" cell "b"))；替换第一行第一格到第二格的文字，第二行
;; 的注解必须留下。
(let* ((table (eikonal.document:make-block
               :table
               (list (eikonal.document:make-block
                      :table-row
                      (list (eikonal.document:make-block :table-cell (list (text "a")))
                            (eikonal.document:make-block :table-cell (list (text "b")))))
                     (eikonal.document:make-block
                      :table-row
                      (list (eikonal.document:make-block :table-cell (list (text "c")))
                            (eikonal.document:make-block :table-cell (list (text "d"))))))))
       (document (eikonal.base:make-tree-document :nodes (list table))))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos #(0 0 0 0) 0) (pos #(0 0 0 0) 1)
                                     (list :edited-cell t)))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos #(0 1 0 0) 0) (pos #(0 1 0 0) 1)
                                     (list :other-cell t)))
  (eikonal.base::%tree-table-edit-span
   document (eikonal.document:document-node-at document 0) 0
   (pos #(0 0 0 0) 0) (pos #(0 0 1 0) 1) (list (text "Z")))
  (let ((annotations (eikonal.document:document-annotations document)))
    (format t "~&table annotations=~s~%"
            (mapcar (lambda (a) (list (annotation-path a)
                                      (eikonal.document:annotation-attributes a)))
                    annotations))
    (when (and (= 1 (length annotations))
               (equal (list :other-cell t)
                      (eikonal.document:annotation-attributes (first annotations)))
               (equal '((0 1 0 0) (0 1 0 0))
                      (annotation-path (first annotations))))
      (incf *ok*)))
  (format t "~&@@@ TREE-ANNOTATION-REMAP ~d/2~%" *ok*)
  (uiop:quit (if (= *ok* 2) 0 1)))
