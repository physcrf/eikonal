;;;; markdown-nodes.lisp — Markdown 块 -> document 节点 + document codec。
;;;;
;;;; 从 eikonal.chat 迁入；解析器在 markdown.lisp。这里只依赖 document/API，
;;;; 不依赖聊天。图片/公式 resolver 和 link maker 由 markdown 包自己的动态变量提供；
;;;; 聊天调用时用 let 绑定它们。
(cl:in-package #:eikonal.markdown)

(defvar *inline-resolver-context* nil
  "Dynamic context for inline resolvers: an INLINE-RESOLVER-CONTEXT or NIL.

Chat binds it while projecting a message, so a relative image path resolves
against the message's directory.  Direct callers get a fresh empty context.")

(defun current-inline-resolver-context ()
  "The active resolver context, or a fresh empty one."
  (or *inline-resolver-context*
      (eikonal.document:make-inline-resolver-context)))

(defun markdown-run-nodes (runs &key bold heading-level)
  "把 Markdown 的 run 表变成节点；图片/公式/链接交给已注册的 resolver。

:bold / :italic / :code 等仍落成节点属性；resolver 只负责把语法 payload 变成对象。
没有 resolver 时退回纯文本/alt/label。"
  (let ((context (current-inline-resolver-context)))
    (mapcar (lambda (run)
              (let* ((image (getf run :image))
                     (math (getf run :math))
                     (link (getf run :link))
                     (plain-link-p
                       (and link
                            (not (or (getf run :bold) (getf run :italic)
                                     (getf run :code) (getf run :strikethrough)
                                     image))))
                     (object
                       (cond
                         (image
                          (eikonal.document:call-inline-resolver
                           :image (list :url image :alt (getf run :text))
                           context))
                         (math
                          (eikonal.document:call-inline-resolver
                           :math math context))
                         (plain-link-p
                          (eikonal.document:call-inline-resolver
                           :link (list :label (getf run :text)
                                       :url link)
                           context)))))
                (cond
                  (object
                   (eikonal.document:make-inline-object
                    object
                    :attributes (when heading-level
                                  (list :heading-level heading-level))))
                  (plain-link-p
                   (eikonal.document:make-text-run
                    (getf run :text)
                    :attributes (append (list :link link)
                                        (when heading-level
                                          (list :heading-level heading-level)))))
                  (t
                   (eikonal.document:make-text-run
                    (getf run :text)
                    :attributes (append (when (or bold (getf run :bold))
                                          '(:bold t))
                                        (when heading-level
                                          (list :heading-level heading-level))
                                        (when (getf run :italic) '(:italic t))
                                        (when (getf run :code) '(:code t))
                                        (when (getf run :strikethrough)
                                          '(:strikethrough t))
                                        (when image
                                          (list :image image))
                                        (when link
                                          (list :link link))))))))
            runs)))

(defun markdown-indent-prefix (block)
  (let ((indent (min (or (getf block :indent) 0) 16)))
    (and (plusp indent)
         (eikonal.document:make-text-run
          (make-string (* 2 indent) :initial-element #\Space)))))

(defun markdown-line-nodes (nodes)
  "一行：NODES 后跟一个 LINE-BREAK。"
  (append nodes (list (eikonal.document:make-line-break))))

(defun markdown-cell-text (cell)
  (with-output-to-string (out)
    (dolist (run cell)
      (write-string (getf run :text) out))))

(defun markdown-string-columns (string)
  "STRING 在等宽网格里占几列：拉丁 1、汉字/全角 2。

表格的列宽与补空格按**显示列**算，不按字符数。否则「名称/中文名」和「foo」
都被当成 3 个字符宽，表头与表体的竖线永远对不齐（旧聊天视图有这条，迁到
document 节点时丢了）。"
  (loop for character across string
        sum (if (> (char-code character) 127) 2 1)))

(defun markdown-table-row-nodes (cells &key bold aligns widths)
  "A table row: each CELL's runs, padded to its column width and separated by a bar."
  (loop for cell in cells
        for index from 0
        for first = t then nil
        append (append
                (unless first
                  (list (eikonal.document:make-text-run " │ ")))
                (let* ((width (or (nth index widths) 0))
                       (padding (max 0 (- width (markdown-string-columns (markdown-cell-text cell)))))
                       (align (or (nth index aligns) :left))
                       (left (case align
                               (:right padding)
                               (:center (floor padding 2))
                               (t 0)))
                       (right (- padding left)))
                  (append (when (plusp left)
                            (list (eikonal.document:make-text-run
                                   (make-string left :initial-element #\Space))))
                          (markdown-run-nodes cell :bold bold)
                          (when (plusp right)
                            (list (eikonal.document:make-text-run
                                   (make-string right :initial-element #\Space)))))))))

(defun markdown-stamp-nodes (nodes attributes)
  "给 NODES 里每个非换行节点加 ATTRIBUTES（数据提示，不是样式）。"
  (mapcar (lambda (node)
            (if (eq (eikonal.document:node-kind node) :line-break)
                node
                (eikonal.document:node-with-attributes
                 node
                 (append attributes (eikonal.document:node-attributes node)))))
          nodes))

(defun markdown-block-nodes (block)
  "一个 Markdown 块 -> 若干节点（行内节点 + LINE-BREAK）。"
  (case (getf block :kind)
    (:blank
     ;; 前一块已经用 LINE-BREAK 收了尾；这里再来一个就是空行。
     (list (eikonal.document:make-line-break)))
    (:rule
     (markdown-line-nodes (list (eikonal.document:make-text-run "────────"))))
    (:code
     (markdown-line-nodes
      (list (eikonal.document:make-text-run
             (getf block :text)
             :attributes (append (list :code t :code-block t)
                                 (when (getf block :code-first)
                                   (list :code-first t))
                                 (when (getf block :language)
                                   (list :code-language
                                         (getf block :language))))))))
    (:link-definition nil)
    (:indented-code
     (loop for line in (getf block :text)
           for first = t then nil
           append (markdown-line-nodes
                   (list (eikonal.document:make-text-run
                          line :attributes
                          (append (list :code t :code-block t)
                                  (when first (list :code-first t))))))))
    (:math-block
     (let* ((expression (getf block :text))
            (object (eikonal.document:call-inline-resolver
                     :math expression (current-inline-resolver-context))))
       (markdown-line-nodes
        (if object
            (list (eikonal.document:make-inline-object object))
            (list (eikonal.document:make-text-run
                   expression :attributes '(:code t)))))))
    (:html
     (loop for line in (getf block :text)
           append (markdown-line-nodes
                   (list (eikonal.document:make-text-run line)))))
    (:heading
     (markdown-line-nodes (markdown-run-nodes (getf block :runs)
                                              :bold t
                                              :heading-level (getf block :level))))
    (:task
     (markdown-line-nodes
      (append (remove nil (list (markdown-indent-prefix block)
                                (eikonal.document:make-text-run
                                 (if (getf block :checked) "☑ " "☐ "))))
              (markdown-run-nodes (getf block :runs)))))
    (:bullet
     (markdown-line-nodes
      (append (remove nil (list (markdown-indent-prefix block)
                                (eikonal.document:make-text-run "• ")))
              (markdown-run-nodes (getf block :runs)))))
    (:numbered
     (markdown-line-nodes
      (append (remove nil (list (markdown-indent-prefix block)
                                (eikonal.document:make-text-run
                                 (format nil "~a " (getf block :marker)))))
              (markdown-run-nodes (getf block :runs)))))
    (:quote
     (markdown-line-nodes
      (append (list (eikonal.document:make-text-run "> "))
              (markdown-run-nodes (getf block :runs)))))
    (:table
     (let* ((header (getf block :header-runs))
            (rows (getf block :row-runs))
            (all-rows (cons header rows))
            (widths (loop for index below (length header)
                          collect (loop for row in all-rows
                                        maximize (markdown-string-columns
                                                  (markdown-cell-text
                                                   (nth index row))))))
            (aligns (getf block :aligns)))
       ;; 最后一行要打 `:table-last`：聊天排版据此在表格下沿留一档（外框自己有
       ;; PADDING，不留白下一段文字会压进框里）。只有表头时表头就是最后一行。
       (let ((last-row (car (last rows))))
         (append
          (markdown-line-nodes
           (markdown-stamp-nodes
            (markdown-table-row-nodes header :bold t
                                      :aligns aligns :widths widths)
            (if (null rows)
                '(:table-row t :table-header t :table-last t)
                '(:table-row t :table-header t))))
          (loop for cells in rows
                append (markdown-line-nodes
                        (markdown-stamp-nodes
                         (markdown-table-row-nodes cells
                                                   :aligns aligns
                                                   :widths widths)
                         (if (eq cells last-row)
                             '(:table-row t :table-last t)
                             '(:table-row t)))))))))
    (t
     (markdown-line-nodes (markdown-run-nodes (getf block :runs))))))


;;; ---------------------------------------------------------------------------
;;; Markdown document codec
;;; ---------------------------------------------------------------------------

(defclass markdown-document (eikonal.document:simple-document)
  ((blocks :initarg :blocks :accessor markdown-document-blocks)
   (source :initarg :source :reader markdown-document-source))
  (:documentation
   "A SIMPLE-DOCUMENT parsed from Markdown, keeping the blocks and original
source for exact serialization.  The nodes are the flattened block nodes."))

(defun make-markdown-document (text)
  (let* ((blocks (markdown-blocks text))
         (nodes (loop for block in blocks
                      append (markdown-block-nodes block))))
    (make-instance 'markdown-document
                   :nodes (coerce nodes 'vector)
                   :blocks blocks
                   :source text)))

(defun mark-markdown-block-edited (block)
  "Mark BLOCK edited so serialization ignores its original :SOURCE."
  (list* :edited t block))

(defun markdown-document-mark-block-edited (document index)
  "Mark block INDEX in DOCUMENT as edited, in place."
  (let* ((blocks (markdown-document-blocks document))
         (block (nth index blocks)))
    (when block
      (setf (markdown-document-blocks document)
            (substitute (mark-markdown-block-edited block) block blocks
                        :test #'eq)))
    document))

(defmethod eikonal.document:document-parse ((source string)
                                            (mode (eql :markdown)))
  (make-markdown-document source))

(defmethod eikonal.document:document-serialize ((document markdown-document)
                                                (mode (eql :markdown)))
  (markdown-serialize-blocks (markdown-document-blocks document)))

(defmethod eikonal.document:document-serialize ((document markdown-document)
                                                (mode (eql :markdown-canonical)))
  (markdown-serialize-blocks (markdown-document-blocks document)
                            :prefer-source nil))

