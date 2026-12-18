;;; 标题/列表缩进（GB1：从 DOCUMENT-STRUCTURE-ACTIONS.LISP 拆出）。
(cl:in-package #:eikonal.editor.surface)

(defun change-heading-level (block delta &optional absolute)
  "把 BLOCK 的级别改到 ABSOLUTE，或加上 DELTA；替换进文档并返回新块。"
  (multiple-value-bind (frame pane session) (eikonal.editor.surface:structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (eikonal.editor.surface:top-level-block-index document block)))
      (unless index
        (error "这个标题不在文档顶层；先选父块。"))
      (let* ((old-level (eikonal.editor.surface:heading-level block))
             (new-level (if absolute absolute (+ old-level delta))))
        (when (= old-level (max 1 (min 6 new-level)))
          (display-message "标题已经是 ~d 级。" old-level)
          (return-from change-heading-level block))
        (let ((new-block (eikonal.editor.surface:heading-with-level block new-level)))
          (eikonal.editor.surface:replace-top-level-block document index new-block session)
          (eikonal.editor.surface:refresh-after-structure-edit pane)
          (display-message "标题级别 ~d → ~d。"
                                old-level (eikonal.editor.surface:heading-level new-block))
          new-block)))))

(define-user-command (heading-promote :name "Promote heading"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题"))
  "标题升一级（1 级最小）。"
  (change-heading-level heading -1))

(define-user-command (heading-demote :name "Demote heading"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题"))
  "标题降一级（6 级最大）。"
  (change-heading-level heading 1))

(define-user-command (heading-set-level :name "Set heading level"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题")
     (level 'integer :prompt "标题级别 1–6"))
  "把标题设成指定级别。"
  (change-heading-level heading 0 (max 1 (min 6 level))))

(defun heading-starts-appendix-p (block)
  "Whether BLOCK carries the `:appendix t` start marker."
  (not (null (getf (doc:node-attributes block) :appendix))))

(defun heading-with-appendix (block value)
  "Clone heading BLOCK with the appendix start marker set or removed."
  (let* ((attributes (if value
                         (plist-set-key (doc:node-attributes block)
                                        :appendix t)
                         (plist-without-key (doc:node-attributes block)
                                            :appendix)))
         (attributes (mark-block-attributes-edited attributes)))
    (doc:make-block :heading (doc:node-children block) :attributes attributes)))

(defun toggle-heading-appendix (block)
  "Toggle BLOCK's appendix start marker, replacing it in the document."
  (multiple-value-bind (frame pane session) (structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (top-level-block-index document block)))
      (unless index
        (error "这个标题不在文档顶层；先选父块。"))
      (let* ((new-value (not (heading-starts-appendix-p block)))
             (new-block (heading-with-appendix block new-value)))
        (replace-top-level-block document index new-block session)
        (refresh-after-structure-edit pane)
        (display-message
         (if new-value
             "这个标题现在开始附录（字母编号）。"
             "已取消附录标记。"))
        new-block))))

(define-user-command (heading-toggle-appendix :name "Toggle appendix start"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题"))
  "把这个标题设为附录开头（编号改字母），或取消它。"
  (toggle-heading-appendix heading))

;;; ---------------------------------------------------------------------------
;;; 列表项缩进
;;; ---------------------------------------------------------------------------

(defparameter +list-indent-step+ 2
  "列表缩进一步的列数；与 Markdown 源码里的两格缩进一致。")

(defun list-item-indent-value (item)
  (or (getf (doc:node-attributes item) :indent) 0))

(defun list-item-with-indent (item new-indent)
  "克隆列表项 ITEM，把 :INDENT 设成 NEW-INDENT（非负）。"
  (let* ((new-indent (max 0 new-indent))
         (attributes (eikonal.editor.surface:mark-block-attributes-edited
                      (eikonal.editor.surface:plist-set-key (doc:node-attributes item)
                                     :indent new-indent))))
    (eikonal.editor.surface:block-with-attributes item attributes)))

(defun change-list-item-indent (item delta)
  "把列表项 ITEM 的缩进加 DELTA；替换进文档并返回新块。"
  (multiple-value-bind (frame pane session) (eikonal.editor.surface:structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (eikonal.editor.surface:top-level-block-index document item)))
      (unless index
        (error "这个列表项不在文档顶层；先选父块。"))
      (let* ((old (list-item-indent-value item))
             (new (max 0 (+ old delta)))
             (new-block (list-item-with-indent item new)))
        (eikonal.editor.surface:replace-top-level-block document index new-block session)
        (eikonal.editor.surface:refresh-after-structure-edit pane)
        (display-message "列表缩进 ~d → ~d。" old new)
        new-block))))

(define-user-command (list-indent :name "Indent list item"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((item 'list-item :prompt "单击一个列表项"))
  "列表项缩进一级。"
  (change-list-item-indent item +list-indent-step+))

(define-user-command (list-outdent :name "Outdent list item"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((item 'list-item :prompt "单击一个列表项"))
  "列表项缩出一级（0 最小）。"
  (change-list-item-indent item (- +list-indent-step+)))

;;; ---------------------------------------------------------------------------
;;; 块移动：与相邻顶层块交换，保留中间的空行/换行节点
;;; ---------------------------------------------------------------------------
