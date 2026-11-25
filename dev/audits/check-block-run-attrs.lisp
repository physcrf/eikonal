;;; 审计：块内 run 编辑保留插入节点的属性（status §3.1 已知缺口的第一刀）。
;;;
;;;   sbcl --non-interactive --load check-block-run-attrs.lisp
;;;
;;; 之前 %TREE-BLOCK-EDIT-RUN 把插入内容摊平成一段文字，插入的 text-run 自己的
;;; :attributes（粗体/斜体）和行内对象都丢了。现在 prefix/插入/suffix 分别成 run。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(eikonal.editor.api:define-mode block-run-attrs-mode
    (:description "Block run attrs test" :lighter "BRA")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode block-run-attrs-mode))
  (declare (ignore mode))
  '(:text.edit :block.edit :selection :copy))

(let* ((run (eikonal.document:make-text-run "hello" :attributes '(:bold t)))
       (block (eikonal.document:make-block :heading (list run)
                                           :attributes '(:level 2)))
       (document (eikonal.file-io:make-tree-document
                  :nodes (list block) :path nil :format nil))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode "block-run-attrs-mode")
                 :backend :tree))
       (start (eikonal.document:make-document-position-path #(0 0) 1))
       (end (eikonal.document:make-document-position-path #(0 0) 2))
       (inserted (eikonal.document:make-text-run "XY" :attributes '(:italic t)))
       ;; 块里的 :PRESENTATION 注解：块重建时不能被删除范围连带丢掉。
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position-path #(0 0) 0)
                    (eikonal.document:make-document-position-path #(0 0) 5)
                    '(:presentation :probe :face :bold)))
       (before (eikonal.document:make-annotation
                (eikonal.document:make-document-position-path #(0 0) 0)
                (eikonal.document:make-document-position-path #(0 0) 1)
                '(:presentation :before)))
       (after (eikonal.document:make-annotation
               (eikonal.document:make-document-position-path #(0 0) 3)
               (eikonal.document:make-document-position-path #(0 0) 4)
               '(:presentation :after)))
       (position (progn
                   (eikonal.document:document-add-annotation document annotation)
                   (eikonal.document:document-add-annotation document before)
                   (eikonal.document:document-add-annotation document after)
                   (eikonal.editor.api:session-edit
                  session :replace-text
                    :range (eikonal.document:make-document-range start end)
                    :nodes (list inserted)))))
  (let* ((new-block (eikonal.document:document-node-at document 0))
         (children (eikonal.document:node-children new-block)))
    (check "块属性保留（heading :level 2）"
           (equal '(:level 2) (eikonal.document:node-attributes new-block))
           (eikonal.document:node-attributes new-block))
    (check "插入后是三段 run（prefix / X / suffix）"
           (= 3 (length children))
           (mapcar #'eikonal.document:node-text children))
    (check "prefix 保留原 :bold"
           (equal '(:bold t) (eikonal.document:node-attributes (first children)))
           (eikonal.document:node-attributes (first children)))
    (check "插入的 run 保留 :italic"
           (equal '(:italic t) (eikonal.document:node-attributes (second children)))
           (eikonal.document:node-attributes (second children)))
    (check "文本顺序正确"
           (equal '("h" "XY" "llo")
                  (mapcar #'eikonal.document:node-text children))
           (mapcar #'eikonal.document:node-text children))
    (let ((probe (find :probe (eikonal.document:document-annotations document)
                       :key (lambda (annotation)
                              (getf (eikonal.document:annotation-attributes annotation)
                                    :presentation))
                       :test #'eq)))
      (check "块内 :presentation 注解仍在（没有被删除范围丢掉）"
             (and probe (= 3 (length (eikonal.document:document-annotations document)))
                  (equal '(:presentation :probe :face :bold)
                         (eikonal.document:annotation-attributes probe)))
             (eikonal.document:document-annotations document)))
    (let* ((annotations (eikonal.document:document-annotations document))
           (before* (find :before annotations
                          :key (lambda (a) (getf (eikonal.document:annotation-attributes a)
                                                 :presentation))
                          :test #'eq))
           (after* (find :after annotations
                         :key (lambda (a) (getf (eikonal.document:annotation-attributes a)
                                                :presentation))
                         :test #'eq)))
      (check "编辑前的注解保持 0..1（终点折到插入 run 开头）"
             (and before*
                  (equalp #(0 0) (eikonal.document:document-position-path
                                  (eikonal.document:annotation-start before*)))
                  (equalp #(0 1) (eikonal.document:document-position-path
                                  (eikonal.document:annotation-end before*)))
                  (zerop (eikonal.document:document-position-offset
                          (eikonal.document:annotation-start before*)))
                  (zerop (eikonal.document:document-position-offset
                          (eikonal.document:annotation-end before*))))
             before*)
      (check "编辑后的注解随插入长度平移（suffix 内 3..4 -> 1..2）"
             (and after*
                  (equalp #(0 2) (eikonal.document:document-position-path
                                  (eikonal.document:annotation-start after*)))
                  (equalp #(0 2) (eikonal.document:document-position-path
                                  (eikonal.document:annotation-end after*)))
                  (= 1 (eikonal.document:document-position-offset
                        (eikonal.document:annotation-start after*)))
                  (= 2 (eikonal.document:document-position-offset
                        (eikonal.document:annotation-end after*))))
             after*))
    (check "光标落在插入文本之后"
           (and (= 2 (eikonal.document:document-position-offset position))
                (equalp #(0 1) (eikonal.document:document-position-path position)))
           (list (eikonal.document:document-position-path position)
                 (eikonal.document:document-position-offset position)))))

(report-audit :label "块内 run 属性")
(unless (eq :ok (report-audit :label "块内 run 属性"))
  (uiop:quit 1))
(format t "~&@@@ BLOCK-RUN-ATTRS-OK~%")
(finish-output)
