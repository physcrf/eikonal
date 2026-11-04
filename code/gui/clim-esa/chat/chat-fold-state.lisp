;;; 聊天面板的**折叠状态适配**：把核心系统 EIKONAL.FOLD 的 FOLD-STATE 包装成面板、命令
;;; 与旧审计已经在用的那些名字。
;;;
;;; 状态本身（默认收着、按 key 翻、全展/全收、弱键回收）在 code/fold/state.lisp，不认识
;;; 聊天；这一层只决定「哪个状态对象管消息、哪个管过程串」。两个状态对象分开是必须的：
;;; 过程串的键一直是它的第一条消息（串往后长时第一条稳定），而串展开之后**那一条自己**
;;; 也是一行、也能单独点开（见 CHAT-DRAW-FOLDED-MEMBER）——两件事要是共用一格状态，
;;; 点整串与点第一行就成了同一个开关。
;;;
;;; 所有旧函数名保持不变，所以 CHAT.LISP、CHAT-COMMANDS.LISP 与现有审计的调用点都不用改。
;;; 纯聊天语义的 CHAT-FOLD-ITEM-SUMMARY / CHAT-FOLD-ITEM-INK 仍留在 CHAT.LISP。
(cl:in-package #:eikonal.editor.base)

(defvar *chat-expanded-messages* (eikonal.fold:make-fold-state)
  "已经展开的略缩消息（消息对象 → T）。状态一开始是空的，也就是**默认全部略缩**。

按消息对象认（EQ），不按位置：会话里追加新消息、面板整段重画都不会让某一段的展开状态
跑到别段身上。思考与长消息**共用这一张状态**（同一套机制，不另开一份）；过程串自己的
展开状态另有一个（见 *CHAT-EXPANDED-GROUPS*）。")

(defvar *chat-expanded-groups* (eikonal.fold:make-fold-state)
  "已经展开的**过程串**（键 = 那一串的第一条消息 → T）。与 *CHAT-EXPANDED-MESSAGES* 分开记。

分开是必须的：串的键一直是它的第一条消息（串往后长时第一条稳定），而串展开之后**那一条
自己**也是一行、也能单独点开（见 CHAT-DRAW-FOLDED-MEMBER）——两件事要是共用一格状态，
点整串与点第一行就成了同一个开关。")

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

(defun chat-group-expanded-p (key)
  "这一串过程内容（KEY 是它的第一条消息）现在是不是展开的。"
  (eikonal.fold:fold-expanded-p *chat-expanded-groups* key))

(defun set-chat-group-expanded (key expanded)
  "把这一串过程内容设成展开 / 略缩，返回它现在是不是展开的。"
  (setf (eikonal.fold:fold-expanded-p *chat-expanded-groups* key) expanded))

(defun toggle-chat-group (key)
  "把这一串过程内容在展开 / 略缩之间翻一下，返回翻完之后的状态。"
  (eikonal.fold:toggle-fold *chat-expanded-groups* key))

;;; 一个**折叠项**：要么是一条消息（很长的正文，或单独一条过程内容），要么是一串过程内容
;;; （见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS —— 相邻的思考/工具调用/工具结果并成的一个
;;; 消息列表）。状态分两格记：**整串**一格（键是它的第一条消息，串是往后长的，第一条
;;; 稳定）、**每条成员消息**各一格（键就是它自己）。所以点开整串、再点开里面第一条，是
;;; 两个独立的开关。下面这几个是面板画框、命中与 `C-x t` 共用的那套。

(defun chat-fold-item-expanded-p (item)
  "这一项现在是不是展开的：过程串看串自己的状态，单条消息看它自己的。"
  (if (consp item)
      (chat-group-expanded-p (first item))
      (chat-message-expanded-p item)))

(defun toggle-chat-fold-item (item)
  "把这一项在展开 / 略缩之间翻一下，返回翻完之后的状态。"
  (if (consp item)
      (toggle-chat-group (first item))
      (toggle-chat-message item)))

;;; ---------------------------------------------------------------------------
;;; 思考框的旧名字：只为不弄坏旧脚本，语义与消息折叠完全一致
;;; ---------------------------------------------------------------------------

(defun chat-reasoning-expanded-p (message)
  "这条思考现在是不是展开的（CHAT-MESSAGE-EXPANDED-P 的旧名字，审计用）。"
  (chat-message-expanded-p message))

(defun set-chat-reasoning-expanded (message expanded)
  "把这条思考设成展开 / 略缩（旧名字，审计用）。"
  (set-chat-message-expanded message expanded))

(defun toggle-chat-reasoning (message)
  "把这条思考在展开 / 略缩之间翻一下（旧名字，审计用）。"
  (toggle-chat-message message))

(defun chat-reasoning-summary (text)
  "思考正文的略缩说法：「N 行 / M 字」（旧名字，审计用）。"
  (eikonal.chat:chat-text-fold-summary text))

(defun reasoning-messages (session)
  "SESSION 里所有思考消息，按时间顺序（旧名字，审计用）。"
  (remove-if-not (lambda (message) (eq (eikonal.chat:chat-message-kind message) :reasoning))
                 (eikonal.chat:chat-session-messages session)))

(defun set-all-chat-reasoning-expanded (session expanded)
  "把 SESSION 里每一条思考都设成展开 / 略缩（旧名字，审计用）。"
  (dolist (message (reasoning-messages session))
    (set-chat-message-expanded message expanded))
  (and expanded t))

(defun toggle-all-chat-reasoning (session)
  "思考的「全部展开 / 全部收起」（旧名字，审计用）。"
  (set-all-chat-reasoning-expanded
   session
   (some (lambda (message) (not (chat-reasoning-expanded-p message)))
         (reasoning-messages session))))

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

(defun foldable-groups (session)
  "SESSION 里所有**过程串**的键（串的第一条消息），按时间顺序。

串自己的展开状态在 *CHAT-EXPANDED-GROUPS* 上（见 CHAT-GROUP-EXPANDED-P），与成员各自的
状态分开；`C-x t` 也要翻整串，所以单列这一批。"
  (let ((keys '()))
    (dolist (item (eikonal.chat:chat-transcript-items (eikonal.chat:chat-session-messages session)))
      (when (consp item) (push (first item) keys)))
    (nreverse keys)))

(defun set-all-chat-message-expanded (session expanded)
  "把 SESSION 里每条要折的消息、以及每个过程串都设成展开 / 略缩，返回 EXPANDED。"
  (dolist (message (foldable-messages session))
    (set-chat-message-expanded message expanded))
  (dolist (key (foldable-groups session))
    (set-chat-group-expanded key expanded))
  (and expanded t))

(defun toggle-all-chat-message-expanded (session)
  "全部展开 / 全部收起：**只要还有收着的就全展开**，否则全收起。

收着的既可能是某条过程行，也可能是某个过程串（串收着时里面的行根本看不见），所以两批
都要看。这样一下是「都给我看」、再一下是「都收起来」，不会翻出一堆半开半合的状态。"
  (set-all-chat-message-expanded
   session
   (or (some (lambda (message) (not (chat-message-expanded-p message)))
             (foldable-messages session))
       (some (lambda (key) (not (chat-group-expanded-p key)))
             (foldable-groups session)))))
