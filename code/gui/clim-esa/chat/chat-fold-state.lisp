;;; 聊天面板的**折叠状态适配**：把核心系统 EIKONAL.FOLD 的 FOLD-STATE 包装成面板、
;;; 命令与过程组的 block-fold 适配。
;;;
;;; 状态本身（默认收着、按 key 翻、全展/全收、弱键回收）在 code/fold/state.lisp，不认识
;;; 聊天。消息自己的展开状态在这里；过程组是文档里的 :CHAT-PROCESS-GROUP 块，状态在
;;; 编辑器 session 的 block-fold view state 里（通用协议，不另开一张表）。
;;;
;;; 纯聊天语义的 CHAT-FOLD-ITEM-SUMMARY / CHAT-FOLD-ITEM-INK 仍留在 CHAT.LISP。
(cl:in-package #:eikonal.editor.chat)

(defvar *chat-expanded-messages* (eikonal.fold:make-fold-state)
  "已经展开的略缩消息（消息对象 → T）。状态一开始是空的，也就是**默认全部略缩**。

按消息对象认（EQ），不按位置：会话里追加新消息、面板整段重画都不会让某一段的展开状态
跑到别段身上。思考与长消息**共用这一张状态**（同一套机制，不另开一份）；过程组的
折叠状态在编辑器 session 的 block-fold view state（见文件下方）。")
(defun chat-message-expanded-p (message)
  "这条消息现在是不是展开的。

合并出来的工具行按**原调用消息**记（见 EIKONAL.CHAT:CHAT-MESSAGE-FOLD-KEY）：它每次
刷新都可能换一个对象，直接拿合并行当键，展开状态一次都留不住。"
  (eikonal.fold:fold-expanded-p *chat-expanded-messages*
                                (eikonal.chat:chat-message-fold-key message)))

(defun set-chat-message-expanded (message expanded)
  "把这条消息设成展开 / 略缩，返回它现在是不是展开的。"
  (setf (eikonal.fold:fold-expanded-p *chat-expanded-messages*
                                      (eikonal.chat:chat-message-fold-key message))
        expanded))

(defun toggle-chat-message (message)
  "把这条消息在展开 / 略缩之间翻一下，返回翻完之后的状态。"
  (eikonal.fold:toggle-fold *chat-expanded-messages*
                            (eikonal.chat:chat-message-fold-key message)))

;;; 一个**折叠项**：要么是一条消息（很长的正文，或单独一条过程内容），要么是一串过程内容
;;; （见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS —— 相邻的思考/工具调用/工具结果并成的一个
;;; 消息列表）。过程组的折叠由通用 block-fold 管；这里只留消息自身的状态。

;;; ---------------------------------------------------------------------------
;;; 会话级：哪些消息 / 过程串要折，`C-x t` 翻哪些
;;; ---------------------------------------------------------------------------

(defun foldable-messages (session)
  "SESSION 里所有**要折的消息**，按时间顺序。

判断在语言中立那一层（CHAT-MESSAGE-DEFAULT-FOLD-P）：助手正文（正式回答与中间叙述）/
你的消息 / 模型提问不算，其余一律算。现在**每条过程行各算一个**（面板展开一串之后，
每行都能单独点开，见 CHAT-DRAW-FOLDED-MEMBER），所以 `C-x t` 会把整串里每一条也一起翻。"
  (remove-if-not #'eikonal.chat:chat-message-default-fold-p
                 (eikonal.chat:chat-session-messages session)))

;;; ---------------------------------------------------------------------------
;;; UD3.5：过程组在文档里是 :CHAT-PROCESS-GROUP 可折叠块
;;; ---------------------------------------------------------------------------

(defun chat-process-group-blocks (document)
  "DOCUMENT 顶层的聊天过程组块，按出现顺序。"
  (loop for node across (coerce (doc:document-nodes document) 'vector)
        when (and (eq (doc:node-kind node) :block)
                  (eq (doc:node-block-kind node) :chat-process-group))
          collect node))

(defun chat-process-group-hidden-end (document block index nodes)
  "过程组块隐藏其后带同一 :CHAT-GROUP-ID 的成员节点，直到组结束。"
  (declare (ignore document))
  (let ((group-id (getf (doc:node-attributes block) :chat-group-id)))
    (if (null group-id)
        (1+ index)
        (loop for i from (1+ index) below (length nodes)
              for node = (aref nodes i)
              while (equal (getf (doc:node-attributes node) :chat-group-id)
                           group-id)
              finally (return i)))))

(eikonal.editor.base:register-block-fold-adapter
 :chat-process-group
 :hidden-end #'chat-process-group-hidden-end)

(defun chat-process-group-seen-table (session)
  "SESSION（编辑器 view-state）里「已经初始化过折叠状态的组」表。"
  (let* ((view-state (base:session-view-state session))
         (table (base:view-state-package-state
                 view-state :chat-process-group-seen)))
    (or table
        (setf (base:view-state-package-state
               view-state :chat-process-group-seen)
              (make-hash-table :test #'equal)))))

(defun sync-chat-process-group-folds (chat-session editor-session)
  "把聊天过程组首次出现时的默认折叠状态写进 EDITOR-SESSION 的 block-fold state。

只在组第一次进入某个 view 时写；用户之后的展开/折叠状态不会被刷新覆盖。块折叠
本身走通用 block-fold 协议（adapter 在文件下方注册），这里只是默认策略。"
  (when (and chat-session editor-session)
    (let ((state (eikonal.editor.base:block-fold-state editor-session))
          (seen (chat-process-group-seen-table editor-session)))
      (dolist (item (eikonal.chat:chat-transcript-items
                     (eikonal.chat:chat-session-messages chat-session)
                     :running (eq (eikonal.chat:chat-session-state chat-session)
                                  :running)))
        (when (consp item)
          (let ((key (list :block-id (eikonal.chat:chat-process-group-key item))))
            (unless (gethash key seen)
              (setf (gethash key seen) t)
              ;; 普通 block-fold：状态里记着 = 折着。
              (setf (eikonal.fold:fold-expanded-p state key) t)))))))
  chat-session)

(defun set-chat-process-group-blocks-folded (editor-session document folded)
  "把 DOCUMENT 里的聊天过程组块统一设成折着（FOLDED）或展开。"
  (let ((state (eikonal.editor.base:block-fold-state editor-session)))
    (dolist (block (chat-process-group-blocks document) folded)
      (setf (eikonal.fold:fold-expanded-p
             state (eikonal.editor.base:block-fold-key block))
            folded))))

;;; ---------------------------------------------------------------------------
;;; C-, 引用折叠：聊天投影是摊平的，引用 toggle 是顶层行内对象
;;; ---------------------------------------------------------------------------

(defun chat-reference-seen-table (session)
  "SESSION 的 view-state 里「已经初始化过折叠状态」的引用表。"
  (let* ((view-state (base:session-view-state session))
         (table (base:view-state-package-state
                 view-state :chat-reference-seen)))
    (or table
        (setf (base:view-state-package-state
               view-state :chat-reference-seen)
              (make-hash-table :test #'equal)))))

(defun sync-chat-reference-folds (document editor-session)
  "首次见到 DOCUMENT 里的引用 toggle 时，把它的折叠状态设成折着。

和过程组一样，只初始化一次：用户点开引用后，重建投影不能把它重新折上。
"
  (when (and document editor-session)
    (let ((state (eikonal.editor.base:block-fold-state editor-session))
          (seen (chat-reference-seen-table editor-session)))
      (loop for node across (coerce (doc:document-nodes document) 'vector)
            when (and (eq (doc:node-kind node) :inline-object)
                      (eikonal.chat:chat-reference-toggle-p
                       (doc:node-object node)))
              do (let* ((object (doc:node-object node))
                        (id (eikonal.chat:chat-reference-toggle-id object)))
                   (unless (gethash id seen)
                     (setf (gethash id seen) t)
                     (setf (eikonal.fold:fold-expanded-p
                            state (eikonal.chat:chat-reference-fold-key id))
                           t))))))
  document)

(defun toggle-all-chat-fold-state (chat-session editor-session document)
  "C-x t：消息与过程组一体地「都展开 / 都收起」，返回操作后是否全展开。

过程组的折叠状态在通用 block-fold（编辑 session 的 view-state）里；消息自己的状态
仍在 chat 的 *CHAT-EXPANDED-MESSAGES* 里。"
  (let* ((any-collapsed-message
           (some (lambda (message) (not (chat-message-expanded-p message)))
                 (foldable-messages chat-session)))
         (any-folded-group
           (and editor-session document
                (some (lambda (block)
                        (eikonal.editor.base:block-folded-p editor-session block))
                      (chat-process-group-blocks document))))
         (expand (or any-collapsed-message any-folded-group)))
    (dolist (message (foldable-messages chat-session))
      (set-chat-message-expanded message expand))
    (when (and editor-session document)
      (set-chat-process-group-blocks-folded editor-session document (not expand)))
    expand))
