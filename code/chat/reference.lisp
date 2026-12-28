;;;; CHAT-REFERENCE --- 聊天里 `C-,` 引用的显示折叠。
;;;;
;;;; `chat-reference-text`（GUI 的 CHAT-REFERENCE.LISP）把编辑区位置写成
;;;; `@路径 (buffer/document/page) 行:列 [index, offset]` 加 `> 原文`。这里只负责
;;;; **显示投影**：在定位行末放一个一行的 toggle 小块，把后面的引用正文折起来；
;;;; 鼠标点击展开/收起由 GUI 的方法接管。引用正文仍是 document 里的真实文本，
;;;; 模型收到的消息、复制和检索都不丢内容；折叠只是 view-state。
;;;;
;;;; 核心只放数据和节点变换，不认识 CLIM；行内对象的度量/绘制/鼠标在
;;;; code/gui/clim-esa/chat/chat-reference.lisp。
(cl:in-package #:eikonal.chat)

(defclass chat-reference-toggle ()
  ((id :initarg :id :reader chat-reference-toggle-id)
   (line-count :initarg :line-count :initform 1 :reader chat-reference-toggle-line-count))
  (:documentation
   "定位行末的引用折叠小块（一行 chip）。ID 是同一份引用正文的折叠 key；
   LINE-COUNT 是 `> 原文` 的行数，只用于小块上的摘要。"))

(defclass chat-reference-end-marker ()
  ((id :initarg :id :reader chat-reference-end-marker-id))
  (:documentation
   "引用正文结束处的零宽哨兵。折叠适配器用它找隐藏区间的终点；正文和 marker
   之间的 LineBreak / 文本行 / quote 块都属于引用。"))

(defun make-chat-reference-toggle (&key id (line-count 1))
  (make-instance 'chat-reference-toggle :id id :line-count line-count))

(defun make-chat-reference-end-marker (&key id)
  (make-instance 'chat-reference-end-marker :id id))

(defun chat-reference-toggle-p (object)
  (typep object 'chat-reference-toggle))

(defun chat-reference-end-marker-p (object)
  (typep object 'chat-reference-end-marker))

(defun chat-reference-fold-key (id)
  "折叠状态 key。ID 必须对同一份引用稳定（输入框一次、消息里按消息 + 序号）。"
  (list :block-id (list :chat-reference id)))

(defmethod eikonal.document:document-object-kind ((object chat-reference-toggle))
  :chat-reference)

(defmethod eikonal.document:document-object-kind ((object chat-reference-end-marker))
  :chat-reference-end)

(eikonal.document:register-document-object-kind
 :chat-reference :package "eikonal.chat"
 :documentation "Chat reference toggle chip (view-only).")

(eikonal.document:register-document-object-kind
 :chat-reference-end :package "eikonal.chat"
 :documentation "Zero-width end marker for a folded chat reference.")

(defun chat-reference-location-line-p (text)
  "TEXT 是不是 `chat-reference-text` 写出的定位行。"
  (let ((line (string-trim '(#\Space #\Tab) (or text ""))))
    (and (plusp (length line))
         (char= (char line 0) #\@)
         (or (search " (buffer)" line)
             (search " (document)" line)
             (search " (page)" line))
         (let ((open (search " [" line)))
           (and open
                (let ((close (position #\] line :start (1+ open))))
                  (and close
                       (search ", " line :start2 (1+ open) :end2 close))))))))

(defun chat-reference-quote-after (nodes index)
  "从 NODES 的 INDEX（定位行）往后找连续的 quote 块组。

返回 `(values LAST-QUOTE-INDEX QUOTE-COUNT)`；没有 quote 块给 NIL。一个空行
（连续两个 LineBreak）结束这一组，避免把后面用户随手写的 > 引用也算进来。"
  (let ((i (1+ index))
        (length (length nodes))
        (last nil)
        (count 0)
        (breaks 0))
    (loop while (< i length)
          for node = (aref nodes i)
          for kind = (eikonal.document:node-kind node)
          do (cond
               ((eq kind :line-break)
                (incf breaks)
                (when (>= breaks 2)
                  (return))
                (incf i))
               ((and (eq kind :block)
                     (eq (eikonal.document:node-block-kind node) :quote))
                (setf last i count (1+ count) breaks 0)
                (incf i))
               (t (return))))
    (values last count)))

(defun chat-reference-nodes (message nodes &key (role :user))
  "把用户消息节点里的 C-, 引用投影成一行 toggle + 可折叠正文。

NODES 是 `chat-markdown-document-nodes` 的输出。定位行文本保留在节点里，
只在行末追加 toggle；引用里的 LineBreak / quote 块原样保留，由折叠适配器隐藏。
`MESSAGE` 用来生成跨重建稳定的折叠 key。"
  (if (not (eq role :user))
      nodes
      (let* ((vector (coerce nodes 'vector))
             (length (length vector))
             (out '())
             (index 0)
             (reference-index 0))
        (flet ((emit (node)
                 (push node out)))
          (loop while (< index length)
                for node = (aref vector index)
                do (if (and (eq (eikonal.document:node-kind node) :text)
                            (chat-reference-location-line-p
                             (eikonal.document:node-text node)))
                       (multiple-value-bind (last-quote quote-count)
                           (chat-reference-quote-after vector index)
                         (if last-quote
                             (let* ((id (list :chat-reference message reference-index))
                                    (toggle (make-chat-reference-toggle
                                             :id id :line-count quote-count))
                                    (end (make-chat-reference-end-marker :id id)))
                               (emit node)
                               (emit (eikonal.document:make-inline-object toggle))
                               (loop for i from (1+ index) to last-quote
                                     do (emit (aref vector i)))
                               (emit (eikonal.document:make-inline-object end))
                               (setf index (1+ last-quote))
                               (incf reference-index))
                             (progn
                               (emit node)
                               (incf index))))
                       (progn
                         (emit node)
                         (incf index))))
          (nreverse out)))))
