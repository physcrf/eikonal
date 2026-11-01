;;;; markdown-nodes.lisp — Markdown 块 -> document 节点 + document codec。
;;;;
;;;; 从 eikonal.chat 迁入；解析器在 markdown.lisp。这里只依赖 document/API，
;;;; 不依赖聊天。图片/公式 resolver 和 link maker 由 markdown 包自己的动态变量提供；
;;;; 聊天调用时用 let 绑定它们。
(cl:in-package #:eikonal.markdown)

(defvar *markdown-math-resolver* nil
  "If non-NIL, called with a `$...$` expression; return an object to render as an
inline object, or NIL to keep the expression as text.")

(defvar *markdown-image-resolver* nil
  "If non-NIL, called with (URL ALT) for Markdown images; return an object to
render as an inline object, or NIL to keep the alt text.")

(defvar *link-node-maker* nil
  "If non-NIL, a function of (LABEL URL) that returns the document node for a
Markdown link, or NIL to fall back.

eikonal.link installs its MAKE-LINK-NODE here when it is loaded (see
INSTALL-CHAT-LINK-NODE-MAKER there).  Without the package a link is a text run
with a :LINK attribute, which is still a link to the renderer -- just not a
link-object.  The package is optional, so chat must never require it.")

(defun external-resolver (package-name symbol-name)
  "A resolver installed by chat/image/math at runtime, or NIL."
  (let* ((package (find-package package-name))
         (symbol (and package (find-symbol symbol-name package))))
    (and symbol (boundp symbol) (symbol-value symbol))))

(defun markdown-local-image-resolver (url alt)
  "把本地文件路径的 `![]()` 变成 eikonal.image 的图片对象；其他情况给 NIL。

只认**存在的本地路径**：http(s)/data: 之类留给装了解析器的上层（聊天）。
eikonal.image 是可选包：没装就返回 NIL，图片仍是 alt 文本。
"
  (let* ((package (find-package "EIKONAL.IMAGE"))
         (maker (and package (find-symbol "MAKE-IMAGE" package))))
    (when (and maker (fboundp maker)
               url (plusp (length url))
               (not (and (>= (length url) 5)
                         (string-equal (subseq url 0 5) "http:")))
               (not (and (>= (length url) 6)
                         (string-equal (subseq url 0 6) "https:")))
               (ignore-errors (probe-file url)))
      ;; I5 第 2 步：本地图片默认**异步解码**（大图不卡排版）；老版本 image 没有
      ;; :ASYNC 关键字时回落到同步构造。
      (or (ignore-errors (funcall maker url :alt alt :async t))
          (ignore-errors (funcall maker url :alt alt))))))

(defun markdown-image-resolver ()
  (or *markdown-image-resolver*
      (external-resolver "EIKONAL.CHAT" "*MARKDOWN-IMAGE-RESOLVER*")
      #'markdown-local-image-resolver))

(defun markdown-math-resolver ()
  (or *markdown-math-resolver*
      (external-resolver "EIKONAL.CHAT" "*MARKDOWN-MATH-RESOLVER*")))

(defun link-node-maker ()
  "The function used to turn a Markdown link run into a node, or NIL.

Priority: our *LINK-NODE-MAKER*, chat's provider, then EIKONAL.LINK:MAKE-LINK-NODE."
  (or *link-node-maker*
      (external-resolver "EIKONAL.CHAT" "*LINK-NODE-MAKER*")
      (let* ((package (find-package "EIKONAL.LINK"))
             (symbol (and package (find-symbol "MAKE-LINK-NODE" package))))
        (and symbol (fboundp symbol) symbol))))

;; Chat/image/math may have installed their resolvers before this package loaded.
(let ((value (external-resolver "EIKONAL.CHAT" "*MARKDOWN-IMAGE-RESOLVER*")))
  (when value (setf *markdown-image-resolver* value)))
(let ((value (external-resolver "EIKONAL.CHAT" "*MARKDOWN-MATH-RESOLVER*")))
  (when value (setf *markdown-math-resolver* value)))
(let ((value (external-resolver "EIKONAL.CHAT" "*LINK-NODE-MAKER*")))
  (when value (setf *link-node-maker* value)))

(defun make-markdown-link-node (label url &key heading-level)
  "LABEL pointing at URL as a document node.

Prefers the registered maker (a link-object node from eikonal.link); without it
the link stays a text run carrying :LINK, so plain chat still shows links."
  (let ((maker (link-node-maker)))
    (or (and maker (funcall maker label url))
        (eikonal.document:make-text-run
         label
         :attributes (append (list :link url)
                             (when heading-level
                               (list :heading-level heading-level)))))))

(defun markdown-run-nodes (runs &key bold heading-level)
  "把 Markdown 的 run 表变成 text-run 节点；:BOLD / :ITALIC / :CODE 落成节点属性。

document 层不认识 CLIM，所以这里只写属性；GUI 的 NODE-TEXT-STYLE 再把它们翻成
CLIM 的 family/face（见 RENDERER.LISP）。"
  (mapcar (lambda (run)
            (let ((image (getf run :image))
                  (math (getf run :math))
                  (object (cond
                            ((getf run :image)
                             (let ((resolver (markdown-image-resolver)))
                               (and resolver
                                    (funcall resolver
                                             (getf run :image)
                                             (getf run :text)))))
                            ((getf run :math)
                             (let ((resolver (markdown-math-resolver)))
                               (and resolver
                                    (funcall resolver (getf run :math))))))))
              (cond
                (object
                 (eikonal.document:make-inline-object object))
                ((and (getf run :link)
                      (not (or (getf run :bold) (getf run :italic)
                               (getf run :code) (getf run :strikethrough)
                               (getf run :image))))
                 (make-markdown-link-node (getf run :text) (getf run :link)
                                      :heading-level heading-level))
                (t
                 (eikonal.document:make-text-run
                  (getf run :text)
                  :attributes (append (when (or bold (getf run :bold)) '(:bold t))
                                      (when heading-level
                                        (list :heading-level heading-level))
                                      (when (getf run :italic) '(:italic t))
                                      (when (getf run :code) '(:code t))
                                      (when (getf run :strikethrough)
                                        '(:strikethrough t))
                                      (when image
                                        (list :image image))
                                      (when (getf run :link)
                                        (list :link (getf run :link)))))))))
          runs))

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

(defun markdown-table-row-nodes (cells &key bold aligns widths)
  "A table row: each CELL's runs, padded to its column width and separated by a bar."
  (loop for cell in cells
        for index from 0
        for first = t then nil
        append (append
                (unless first
                  (list (eikonal.document:make-text-run " │ ")))
                (let* ((width (or (nth index widths) 0))
                       (padding (max 0 (- width (length (markdown-cell-text cell)))))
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
             :attributes (append (list :code t)
                                 (when (getf block :language)
                                   (list :code-language
                                         (getf block :language))))))))
    (:link-definition nil)
    (:indented-code
     (loop for line in (getf block :text)
           append (markdown-line-nodes
                   (list (eikonal.document:make-text-run
                          line :attributes '(:code t))))))
    (:math-block
     (let* ((expression (getf block :text))
            (resolver (markdown-math-resolver))
            (object (and resolver (funcall resolver expression))))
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
                                        maximize (length (markdown-cell-text
                                                          (nth index row))))))
            (aligns (getf block :aligns)))
       (append
        (markdown-line-nodes
         (markdown-stamp-nodes
          (markdown-table-row-nodes header :bold t
                                    :aligns aligns :widths widths)
          '(:table-row t :table-header t)))
        (loop for cells in rows
              append (markdown-line-nodes
                      (markdown-stamp-nodes
                       (markdown-table-row-nodes cells
                                                 :aligns aligns
                                                 :widths widths)
                       '(:table-row t)))))))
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

