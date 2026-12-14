;;; 审计：文档级自动编号与引用解析（P7）。
;;;
;;;   sbcl --non-interactive --load check-formula-numbering.lisp
;;;
;;; 纯逻辑 + 一次真实 document session 的写回；块内公式不在本片。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(defun node-text (formula)
  (eikonal.math::node->latex (eikonal.math:formula-node formula)))

;;; 纯逻辑：display 编号、inline 不编号、引用换文本。
(let* ((f1 (eikonal.math:make-math-formula
            (eikonal.math:var "a") :label "eq:one"))
       (f2 (eikonal.math:make-math-formula (eikonal.math:var "b")))
       (f3 (eikonal.math:make-math-formula
            (eikonal.math:seq (eikonal.math:ref "eq:one"))
            :style :inline))
       (f4 (eikonal.math:make-math-formula
            (eikonal.math:seq (eikonal.math:ref "eq:missing"))
            :style :inline)))
  (multiple-value-bind (numbered labels)
      (eikonal.math:number-formulas (list f1 f2 f3 f4))
    (check "display 公式按顺序编号"
           (and (string= "1" (eikonal.math:formula-number (first numbered)))
                (string= "2" (eikonal.math:formula-number (second numbered))))
           (mapcar #'eikonal.math:formula-number numbered))
    (check "inline 公式不编号"
           (null (eikonal.math:formula-number (third numbered)))
           (eikonal.math:formula-number (third numbered)))
    (check "label 表只收 display"
           (and (= 1 (hash-table-count labels))
                (string= "1" (gethash "eq:one" labels)))
           (hash-table-count labels))
    (check "引用 eq:one 变成编号 1"
           (search "\\text{1}" (node-text (third numbered)))
           (node-text (third numbered)))
    (check "缺失引用变成 ??"
           (search "\\text{??}" (node-text (fourth numbered)))
           (node-text (fourth numbered)))))

;;; 文档写回：三条公式一个命令。
(eikonal.editor.api:define-mode formula-number-test-mode
    (:description "Formula number test" :lighter "FNT")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-number-test-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(let* ((a (eikonal.math:make-math-formula
           (eikonal.math:var "a") :label "eq:a"))
       (b (eikonal.math:make-math-formula (eikonal.math:var "b")))
       (c (eikonal.math:make-math-formula
           (eikonal.math:seq (eikonal.math:ref "eq:a"))
           :style :inline))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.editor.api:make-inline-object a)
                               (eikonal.editor.api:make-inline-object b)
                               (eikonal.editor.api:make-inline-object c))))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode
                                 "formula-number-test-mode")
                 :backend :tree)))
  (multiple-value-bind (count labels)
      (eikonal.math:number-document-formulas :session session)
    (check "命令统计 3 条公式 / 1 个标签"
           (and (= 3 count) (= 1 (hash-table-count labels)))
           (list count (hash-table-count labels))))
  (let* ((na (eikonal.document:node-object (eikonal.document:document-node-at document 0)))
         (nb (eikonal.document:node-object (eikonal.document:document-node-at document 1)))
         (nc (eikonal.document:node-object (eikonal.document:document-node-at document 2))))
    (check "文档里的 display 公式得到 1 / 2"
           (and (string= "1" (eikonal.math:formula-number na))
                (string= "2" (eikonal.math:formula-number nb)))
           (list (eikonal.math:formula-number na)
                 (eikonal.math:formula-number nb)))
    (check "文档里的引用公式变成编号 1"
           (search "\\text{1}" (node-text nc))
           (node-text nc))
    ;; 所有替换在一个命令事务里：一次 undo 回到编号前的三个对象。
    (check "一次 undo 回退整个编号命令"
           (progn
             (eikonal.editor.api:session-undo session)
             (and (eq a (eikonal.document:node-object
                         (eikonal.document:document-node-at document 0)))
                  (eq b (eikonal.document:node-object
                         (eikonal.document:document-node-at document 1)))
                  (eq c (eikonal.document:node-object
                         (eikonal.document:document-node-at document 2)))))
           (mapcar (lambda (index)
                     (eikonal.document:node-object
                      (eikonal.document:document-node-at document index)))
                   '(0 1 2)))))

;;; 块内公式：块重建走 document-swap-node，块属性与注解保留。
(let* ((a (eikonal.math:make-math-formula
           (eikonal.math:var "a") :label "eq:block"))
       (b (eikonal.math:make-math-formula (eikonal.math:var "b")))
       (c (eikonal.math:make-math-formula
           (eikonal.math:seq (eikonal.math:ref "eq:block"))
           :style :inline))
       (block (eikonal.document:make-block
               :quote
               (list (eikonal.document:make-text-run "see ")
                     (eikonal.editor.api:make-inline-object a)
                     (eikonal.document:make-text-run " end"))
               :attributes '(:indent 2)))
       (document (eikonal.document:make-simple-document
                  :nodes (list block
                               (eikonal.editor.api:make-inline-object b)
                               (eikonal.editor.api:make-inline-object c))))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode
                                 "formula-number-test-mode")
                 :backend :tree))
       ;; D3（eikonal）：document 原语只接受根级位置；块内位置归会话层。这里
       ;; 只验「换块时根级注解不丢」，所以注解覆盖整块 [0, 1)，不再用 #(0 0)。
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position-path #(0) 0)
                    (eikonal.document:make-document-position-path #(1) 0)
                    '(:presentation :probe))))
  (eikonal.document:document-add-annotation document annotation)
  (multiple-value-bind (count labels)
      (eikonal.math:number-document-formulas :session session)
    (check "块内公式也参与编号（3 条 / 1 标签）"
           (and (= 3 count) (= 1 (hash-table-count labels)))
           (list count (hash-table-count labels))))
  (let* ((new-block (eikonal.document:document-node-at document 0))
         (block-formula (eikonal.document:node-object
                         (second (eikonal.document:node-children new-block))))
         (top-formula (eikonal.document:node-object
                       (eikonal.document:document-node-at document 1)))
         (ref-formula (eikonal.document:node-object
                       (eikonal.document:document-node-at document 2))))
    (check "块内 display 公式编号 1"
           (string= "1" (eikonal.math:formula-number block-formula))
           (eikonal.math:formula-number block-formula))
    (check "块后的顶层公式编号 2"
           (string= "2" (eikonal.math:formula-number top-formula))
           (eikonal.math:formula-number top-formula))
    (check "块内公式的 label 可被引用"
           (search "\\text{1}" (node-text ref-formula))
           (node-text ref-formula))
    (check "块属性保留"
           (equal '(:indent 2) (eikonal.document:node-attributes new-block))
           (eikonal.document:node-attributes new-block))
    (check "块换时根级注解保留"
           (and (= 1 (length (eikonal.document:document-annotations document)))
                (equal '(:presentation :probe)
                       (eikonal.document:annotation-attributes
                        (first (eikonal.document:document-annotations document)))))
           (eikonal.document:document-annotations document))))

(report-audit :label "公式自动编号")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-NUMBERING-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-NUMBERING-FAILED~%") (uiop:quit 1)))
