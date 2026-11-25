;;; 审计：CP2b 结构化文本折叠（heading / list-item）。
;;;
;;; 折叠是 view state：这里验证状态、隐藏范围、layout 跳过、文档字节不变、光标
;;; 自动展开；不开窗。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-block-fold.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defparameter *source*
  "# One
body one
## Two
body two
# Three
- item
  - nested
- sibling
")

(defun make-session ()
  (let* ((document (eikonal.document:document-parse *source* :markdown))
         (session (eikonal.base:make-document-session document :backend :tree)))
    (values document session)))

(defun block-of (document kind &optional (nth 0))
  (nth nth (remove-if-not
            (lambda (node)
              (and (eq (eikonal.document:node-kind node) :block)
                   (eq (eikonal.document:node-block-kind node) kind)))
            (eikonal.document:document-nodes document))))

(defun block-index (document block)
  (eikonal.editor.base::top-level-block-index document block))

(defun hidden-index-set (document session)
  (multiple-value-bind (hidden ranges key)
      (eikonal.editor.base::block-fold-hidden-nodes
       document (eikonal.editor.base::block-fold-state session))
    (declare (ignore ranges))
    (values hidden key)))

(defun node-hidden-p (hidden node)
  (gethash node hidden))

(defun line-count (document &optional session)
  (let ((hidden nil) (key nil))
    (when session
      (multiple-value-setq (hidden key)
        (hidden-index-set document session)))
    (let ((layout (let ((eikonal.typesetting:*typeset-hidden-node-p*
                          (and hidden (lambda (node) (gethash node hidden))))
                         (eikonal.typesetting:*typeset-hidden-key* key))
                    (eikonal.typesetting:typeset-document
                     document (eikonal.typesetting:make-fixed-metrics)
                     :width 400))))
      (length (eikonal.typesetting:layout-lines layout)))))

(defun layout-texts (document &optional (numbered-p t))
  "All text-box strings in DOCUMENT's layout, in reading order."
  (let ((layout (let ((eikonal.typesetting:*typeset-section-numbers-p* numbered-p))
                  (eikonal.typesetting:typeset-document
                   document (eikonal.typesetting:make-fixed-metrics)
                   :width 400))))
    (labels ((texts (box)
               (cond
                 ((eikonal.typesetting:text-box-p box)
                  (list (eikonal.typesetting:text-box-string box)))
                 ((eikonal.typesetting:line-box-p box)
                  (mapcan #'texts (eikonal.typesetting:line-box-boxes box)))
                 ((eikonal.typesetting:hbox-p box)
                  (mapcan #'texts (eikonal.typesetting:hbox-children box)))
                 ((eikonal.typesetting:vbox-p box)
                  (mapcan #'texts (eikonal.typesetting:vbox-children box)))
                 (t nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            append (mapcan #'texts (eikonal.typesetting:line-box-boxes line))))))

(let* ((document (eikonal.document:document-parse *source* :markdown))
       (session (eikonal.base:make-document-session document :backend :tree))
       (one (block-of document :heading 0))
       (two (block-of document :heading 1))
       (three (block-of document :heading 2))
       (body-one (eikonal.document:document-node-at
                  document (1+ (block-index document one))))
       (body-two (eikonal.document:document-node-at
                  document (1+ (block-index document two)))))
  (check "默认全展开（没有隐藏节点）"
         (multiple-value-bind (hidden key) (hidden-index-set document session)
           (and (zerop (hash-table-count hidden)) (string= key ""))))
  (let ((before (eikonal.document:document-serialize document :markdown))
        (before-lines (line-count document)))
    (check "折叠标题 1 后：body one 被隐藏"
           (progn (eikonal.editor.base::block-fold-toggle session one)
                  (multiple-value-bind (hidden key)
                      (hidden-index-set document session)
                    (declare (ignore key))
                    (node-hidden-p hidden body-one))))
    (check "折叠标题 1 后：标题 2 与 body two 也在隐藏区（下一个 <=1 的标题前）"
           (multiple-value-bind (hidden key) (hidden-index-set document session)
             (declare (ignore key))
             (and (node-hidden-p hidden two)
                  (node-hidden-p hidden body-two))))
    (check "折叠标题 1 后：标题 3 仍可见"
           (multiple-value-bind (hidden key) (hidden-index-set document session)
             (declare (ignore key))
             (not (node-hidden-p hidden three))))
    (check "折叠后 layout 行数变少"
           (< (line-count document session) before-lines)
           (format nil "before=~d after=~d"
                   before-lines (line-count document session)))
    (check "折叠不改变文档字节"
           (string= before (eikonal.document:document-serialize document :markdown)))
    (check "折叠状态 key 非空"
           (multiple-value-bind (hidden key) (hidden-index-set document session)
             (declare (ignore hidden))
             (plusp (length key))))
    (eikonal.editor.base::block-fold-toggle session one)
    (check "再切换一次恢复展开"
           (multiple-value-bind (hidden key) (hidden-index-set document session)
             (and (zerop (hash-table-count hidden)) (string= key "")))))

  (check "折叠标题 2 只隐藏 body two"
         (progn (eikonal.editor.base::block-fold-toggle session two)
                (multiple-value-bind (hidden key) (hidden-index-set document session)
                  (declare (ignore key))
                  (and (node-hidden-p hidden body-two)
                       (not (node-hidden-p hidden one))
                       (not (node-hidden-p hidden three))))))
  (eikonal.editor.base::block-fold-toggle session two)

  (let* ((item (block-of document :list-item 0))
         (nested (block-of document :list-item 1))
         (sibling (block-of document :list-item 2)))
    (check "折叠列表项隐藏嵌套项"
           (progn (eikonal.editor.base::block-fold-toggle session item)
                  (multiple-value-bind (hidden key) (hidden-index-set document session)
                    (declare (ignore key))
                    (and (node-hidden-p hidden nested)
                         (not (node-hidden-p hidden sibling))))))
    (eikonal.editor.base::block-fold-toggle session item))

  ;; 光标进隐藏区自动展开。
  (eikonal.editor.base::block-fold-toggle session one)
  (let* ((index (1+ (block-index document one)))
         (position (eikonal.document:make-document-position index 0)))
    (check "光标移进隐藏区自动展开"
           (and (eikonal.editor.base::block-fold-unfold-position session position)
                (not (eikonal.editor.base::block-folded-p session one)))))

  (check "fold-all / unfold-all"
         (progn
           (eikonal.editor.base::block-fold-collapse-all-blocks session)
           (let ((folded (eikonal.editor.base::block-folded-p session one)))
             (eikonal.editor.base::block-fold-expand-all-blocks session)
             (and folded
                  (not (eikonal.editor.base::block-folded-p session one)))))))

;; 章节编号是版面生成的，不写进文档：标题 text-run 仍只有标题本身。
(let* ((document (eikonal.document:document-parse *source* :markdown))
       (texts (layout-texts document)))
  (check "一级标题显示编号 1" (member "1 " texts :test #'string=)
         (format nil "~s" texts))
  (check "二级标题显示编号 1.1" (member "1.1 " texts :test #'string=)
         (format nil "~s" texts))
  (check "下一个一级标题显示编号 2" (member "2 " texts :test #'string=)
         (format nil "~s" texts))
  (check "标题文字仍在编号后面" (and (member "One" texts :test #'string=)
                                      (member "Two" texts :test #'string=))
         (format nil "~s" texts))
  (let ((plain (layout-texts document nil)))
    (check "不启用编号时没有数字前缀"
           (not (member "1 " plain :test #'string=))
           (format nil "~s" plain))))

;; ---------------------------------------------------------------------------
;; 汇总
;; ---------------------------------------------------------------------------

(report-audit :label "block fold 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ BLOCK-FOLD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLOCK-FOLD-FAILED~%") (uiop:quit 1)))
