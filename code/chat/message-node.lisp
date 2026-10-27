;;; 聊天消息的 document 投影：一条消息 = 一个 message-node（block 节点）。
;;;
;;; Phase 5 的起点。消息本体还是 CHAT-MESSAGE（角色、正文、种类、耗时……），这里只是给它
;;; 一个节点形状，好让一个会话能作为 document 被 DRAW-DOCUMENT 画出来：
;;;
;;;   子节点 = 角色行（User / Assistant / System + 种类/streaming 标记）+
;;;            Markdown 各块（text-run / line-break，粗体/斜体/代码落成节点属性）+
;;;            末尾空行
;;;
;;; 块节点的默认 RENDER-NODE 按行排子节点（见 GUI 的 RENDERER.LISP），所以这里不需要
;;; 任何 CLIM 代码。`node-plain-text` 仍然回答消息原文（不是「角色行 + 正文」），这样
;;; document 的纯文本投影还是对话内容本身。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; message-node
;;; ---------------------------------------------------------------------------

(defclass message-node (eikonal.document:block)
  ((%message :initarg :message :reader message-node-message))
  (:documentation
   "一条聊天消息作为块节点：MESSAGE 是原来的 CHAT-MESSAGE，子节点是它的显示行。"))

(defmethod eikonal.document:node-plain-text ((node message-node))
  (chat-message-text (message-node-message node)))

(defmethod print-object ((node message-node) stream)
  (print-unreadable-object (node stream :type t)
    (format stream "~a ~a" (chat-message-role (message-node-message node))
            (let ((text (chat-message-text (message-node-message node))))
              (if (> (length text) 24)
                  (concatenate 'string (subseq text 0 24) "…")
                  text)))))

(defun message-node-role-label (message)
  "消息的角色行：`User` / `Assistant` / `System`。"
  (string-capitalize (string (chat-message-role message))))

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

(defun link-node-maker ()
  "The function CHAT uses to turn a Markdown link run into a node, or NIL.

Priority: *LINK-NODE-MAKER*, then EIKONAL.LINK:MAKE-LINK-NODE looked up at
runtime (the link package may have been loaded after chat), then nothing."
  (or *link-node-maker*
      (let* ((package (find-package "EIKONAL.LINK"))
             (symbol (and package (find-symbol "MAKE-LINK-NODE" package))))
        (and symbol (fboundp symbol) symbol))))

(defun make-chat-link-node (label url &key heading-level)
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
                             (and *markdown-image-resolver*
                                  (funcall *markdown-image-resolver*
                                           (getf run :image)
                                           (getf run :text))))
                            ((getf run :math)
                             (and *markdown-math-resolver*
                                  (funcall *markdown-math-resolver*
                                           (getf run :math)))))))
              (cond
                (object
                 (eikonal.document:make-inline-object object))
                ((and (getf run :link)
                      (not (or (getf run :bold) (getf run :italic)
                               (getf run :code) (getf run :strikethrough)
                               (getf run :image))))
                 (make-chat-link-node (getf run :text) (getf run :link)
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
      (list (eikonal.document:make-text-run (getf block :text)
                                            :attributes '(:code t)))))
    (:link-definition nil)
    (:indented-code
     (loop for line in (getf block :text)
           append (markdown-line-nodes
                   (list (eikonal.document:make-text-run
                          line :attributes '(:code t))))))
    (:math-block
     (let* ((expression (getf block :text))
            (object (and *markdown-math-resolver*
                         (funcall *markdown-math-resolver* expression))))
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
         (markdown-table-row-nodes header :bold t
                                   :aligns aligns :widths widths))
        (loop for cells in rows
              append (markdown-line-nodes
                      (markdown-table-row-nodes cells
                                                :aligns aligns
                                                :widths widths))))))
    (t
     (markdown-line-nodes (markdown-run-nodes (getf block :runs))))))

(defun message-node-header-label (message &key live)
  "角色行：角色名 + 非正文种类 / 工具名 / 耗时 + live 的 streaming 标记。"
  (let* ((role (message-node-role-label message))
         (kind (chat-message-kind message))
         (tool (and (member kind '(:tool-call :tool-result))
                    (chat-message-tool-name message)))
         (duration (chat-message-duration message))
         (tags (append (unless (eq kind :text)
                         (list (string-capitalize (string kind))))
                       (when tool (list tool))
                       (when duration (list (format nil "~,1fs" duration)))
                       (when live (list "streaming")))))
    (if tags
        (format nil "~a (~{~a~^, ~})" role tags)
        role)))

(defun message-node-time-label (message)
  "本地时间的 HH:MM；消息没有时间戳（旧会话/手工构造）就是 NIL。"
  (let ((stamp (chat-message-timestamp message)))
    (when stamp
      (multiple-value-bind (second minute hour) (decode-universal-time stamp)
        (declare (ignore second))
        (format nil "~2,'0d:~2,'0d" hour minute)))))

(defvar *message-expanded-p* (lambda (message) (declare (ignore message)) t)
  "Function from CHAT-MESSAGE to whether its body is expanded in the document
projection.  The default expands everything; the chat panel binds the real fold
state (`CHAT-MESSAGE-EXPANDED-P`).")

(defun message-node-expanded-p (message)
  (funcall *message-expanded-p* message))

(defun message-node-children (message &key live)
  "MESSAGE 的显示行：角色行、Markdown 各块（行内 run 化）、末尾空行（消息之间留白）。

LIVE 为真时角色行带 streaming 标记——这是会话里正在流式生成、还没落成消息的那一段，
只在 document 投影里出现。"
  (append
   (list (eikonal.document:make-text-run
          (message-node-header-label message :live live)
          :attributes '(:bold t)))
   ;; 时间单独一段，不加粗；:TIME 属性让审计/别的消费者能把它们和正文分开。
   (let ((time (and (not live) (message-node-time-label message))))
     (when time
       (list (eikonal.document:make-text-run
              (format nil "  ~a" time)
              :attributes '(:time t)))))
   (list (eikonal.document:make-line-break))
   (if (and (not live)
            (chat-message-default-fold-p message)
            (not (message-node-expanded-p message)))
       (list (eikonal.document:make-text-run
              "…（已折叠，Tab 展开）"
              :attributes '(:italic t))
             (eikonal.document:make-line-break)
             (eikonal.document:make-line-break))
       (append (loop for block in (chat-message-markdown-blocks message)
                     append (markdown-block-nodes block))
               ;; 消息之间空一行；下一个 message-node 从这一行的下一行开始。
               (list (eikonal.document:make-line-break))))))

(defun make-message-node (message &key live)
  "把 CHAT-MESSAGE 包成一个 message-node（:BLOCK，块类型 :MESSAGE）。

LIVE 为真表示这是会话里正在流式生成的回答（还没落成消息），属性里记 :LIVE T，
角色行末尾带 streaming 标记。"
  (make-instance 'message-node
                 :message message
                 :block-kind :message
                 :children (message-node-children message :live live)
                 :attributes (list :role (chat-message-role message)
                                   :kind (chat-message-kind message)
                                   :final-p (chat-message-final-p message)
                                   :timestamp (chat-message-timestamp message)
                                   :live live)))

;;; ---------------------------------------------------------------------------
;;; 会话 -> document
;;; ---------------------------------------------------------------------------

(defun live-message-node (text kind)
  (make-message-node
   (make-chat-message :assistant text :kind kind
                      :final-p (eq kind :text))
   :live t))

(defun chat-session-markdown (session)
  "Serialize SESSION's messages as Markdown (headers + each message's blocks)."
  (with-output-to-string (out)
    (dolist (message (chat-session-messages session))
      (format out "## ~a~%~%" (message-node-header-label message))
      (let ((blocks (chat-message-markdown-blocks message)))
        (when blocks
          (write-string (chat-md-serialize-blocks blocks) out)
          (terpri out)))
      (terpri out))))

;;; ---------------------------------------------------------------------------
;;; Markdown document codec (pilot)
;;; ---------------------------------------------------------------------------

(defclass markdown-document (eikonal.document:simple-document)
  ((blocks :initarg :blocks :accessor markdown-document-blocks)
   (source :initarg :source :reader markdown-document-source))
  (:documentation
   "A SIMPLE-DOCUMENT parsed from Markdown, keeping the blocks and original
source for exact serialization.  The nodes are the flattened block nodes."))

(defun make-markdown-document (text)
  (let* ((blocks (chat-markdown-blocks text))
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
  (chat-md-serialize-blocks (markdown-document-blocks document)))

(defmethod eikonal.document:document-serialize ((document markdown-document)
                                                (mode (eql :markdown-canonical)))
  (chat-md-serialize-blocks (markdown-document-blocks document)
                            :prefer-source nil))

(defun chat-session-document (session)
  "把 SESSION 的消息做成一个 SIMPLE-DOCUMENT：一条消息一个 message-node。

每次调用都从会话现取消息（不缓存），所以 document 窗口按 g 重画时看到的总是最新的
对话。会话正在流式生成时，live-reasoning / live-answer 各追加一条带 :LIVE T 的
message-node（思考在前、回答在后）；它们不写进会话的消息序列，那一步落成消息后自己
就消失了。"
  (let* ((messages (mapcar #'make-message-node (chat-session-messages session)))
         (reasoning (chat-session-live-reasoning session))
         (answer (chat-session-live-answer session))
         (live-nodes
           (append (when (and reasoning (plusp (length reasoning)))
                     (list (live-message-node reasoning :reasoning)))
                   (when (and answer (plusp (length answer)))
                     (list (live-message-node answer :text))))))
    (eikonal.document:make-simple-document :nodes (append messages live-nodes))))
