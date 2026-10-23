;;; 聊天消息的 document 投影：一条消息 = 一个 message-node（block 节点）。
;;;
;;; Phase 5 的起点。消息本体还是 CHAT-MESSAGE（角色、正文、种类、耗时……），这里只是给它
;;; 一个节点形状，好让一个会话能作为 document 被 DRAW-DOCUMENT 画出来：
;;;
;;;   子节点 = 角色行（User / Assistant / System）+ 正文按行切开的 text-run + 空行
;;;
;;; 块节点的默认 RENDER-NODE 就是把子节点竖着叠（见 GUI 的 RENDERER.LISP），所以这里
;;; 不需要任何 CLIM 代码。正文暂按纯文本行放；Markdown 的 run 化留给 Phase 5 的下一步。
;;;
;;; 正文里的换行留在行切分里；`node-plain-text` 仍然回答消息原文（不是「角色行 + 正文」），
;;; 这样 document 的纯文本投影还是对话内容本身。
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

(defun message-node-children (message)
  "MESSAGE 的显示行：角色行、正文每一行、末尾空行（消息之间留白）。"
  (append
   (list (eikonal.document:make-text-run (message-node-role-label message)))
   (mapcar #'eikonal.document:make-text-run
           (chat-md-split-lines (chat-message-text message)))
   (list (eikonal.document:make-text-run ""))))

(defun make-message-node (message)
  "把 CHAT-MESSAGE 包成一个 message-node（:BLOCK，块类型 :MESSAGE）。"
  (make-instance 'message-node
                 :message message
                 :block-kind :message
                 :children (message-node-children message)
                 :attributes (list :role (chat-message-role message)
                                   :kind (chat-message-kind message)
                                   :final-p (chat-message-final-p message)
                                   :timestamp (chat-message-timestamp message))))

;;; ---------------------------------------------------------------------------
;;; 会话 -> document
;;; ---------------------------------------------------------------------------

(defun chat-session-document (session)
  "把 SESSION 的消息做成一个 SIMPLE-DOCUMENT：一条消息一个 message-node。

每次调用都从会话现取消息（不缓存），所以 document 窗口按 g 重画时看到的总是最新的
对话；流式回答的中间状态仍在会话的 live-answer 里，还没有落成消息节点。"
  (eikonal.document:make-simple-document
   :nodes (mapcar #'make-message-node (chat-session-messages session))))
