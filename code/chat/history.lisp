;;; 聊天输入框的历史：像 bash/readline 那样按上下键翻。
;;;
;;; 这一层是**语言中立、界面无关**的：它不认识 CLIM，也不认识键盘。历史就是「这条会话里
;;; 已经发出去的用户消息」，从最旧到最新；翻历史的状态（当前在第几条、离开时那行草稿、
;;; 以及可以编辑的工作副本）放在一个 CHAT-HISTORY-CURSOR 上。界面只做两件事：
;;;
;;;   * 按键时把输入框**当前**的文本喂进 CHAT-HISTORY-PREVIOUS / CHAT-HISTORY-NEXT，
;;;     拿回「该显示的新文本」与「有没有变」；
;;;   * 发送成功、换会话时调一次 CHAT-HISTORY-RESET。
;;;
;;; 语义与 bash/readline 一致：
;;;
;;;   * 从正在编辑的那行（下称 draft）按上：先把这行记成 draft，再跳到**最新**那条历史；
;;;   * 再按上：逐条往前，到最旧那条就停住（内容不变、不报错）；
;;;   * 按下：逐条往后，回到最新那条之后再按下就恢复 draft（一个字不改）；
;;;   * 在任何位置翻之前，那一行若被改过，改动写回**工作副本**的那一条 —— 会话里真正的
;;;     用户消息一个字都不动；
;;;   * 历史为空时按上/下什么都不做。
;;;
;;; 「工作副本」是条目的一份副本：翻回去能看见自己改过的样子（这一点与 bash 相同），
;;; 但绝不篡改会话里已经发出去的那条消息。
(cl:in-package #:eikonal.chat)

(defun chat-history-entries (session)
  "SESSION 里已经发出去的用户消息正文，**最旧在前、最新在后**。

只挑 role 为 `:user` 的：助手的回答、思考过程、工具调用与工具结果都不是「用户输入过的
历史」，翻历史不该把它们翻出来。"
  (loop for message in (chat-session-messages session)
        when (eq (chat-message-role message) :user)
          collect (chat-message-text message)))

(defstruct (chat-history-cursor (:constructor %make-chat-history-cursor))
  "翻历史的状态：条目的工作副本、当前在第几条（NIL 表示还在 draft）、以及 draft 文本。

ENTRIES 是**工作副本**（一个 simple-vector）：翻历史时改过的样子只留在这里，绝不写回
会话里那条真正的用户消息。INDEX 为 NIL 表示「还没开始翻、输入框里就是 draft」。

历史为空时 ENTRIES 是空 vector，两个翻页函数据此什么都不做。"
  (entries #() :type simple-vector)
  (index nil)
  (draft ""))

(defun make-chat-history-cursor (&key entries)
  "造一个游标。ENTRIES 是历史条目（字符串的列表，最旧在前）；不给就是空历史。"
  (%make-chat-history-cursor :entries (coerce (or entries '()) 'simple-vector)))

(defun chat-history-reset (cursor entries)
  "把 CURSOR 复位：工作副本换成 ENTRIES，当前条目回 NIL（draft），draft 清空，返回它。

发送成功之后调它（此时会话里已经记下刚发的那条，重取一遍历史就把它带上了），换会话时
也要调它 —— 否则上一条会话的历史会串到这一条上。"
  (setf (chat-history-cursor-entries cursor) (coerce (or entries '()) 'simple-vector)
        (chat-history-cursor-index cursor) nil
        (chat-history-cursor-draft cursor) "")
  cursor)

(defun chat-history-previous (cursor current-text)
  "按「上」：从 CURRENT-TEXT 往前翻一条。

返回两个值：输入框该显示的新文本，以及**有没有变化**。没有变化（历史为空、或已经在
最旧那条）两个值都是 NIL，界面据此什么都不做 —— 输入框保持原样。

翻之前先把 CURRENT-TEXT 记下：在 draft 上就记成新的 draft，在历史里就写回工作副本的
那一条（于是翻回去还看得见改过的样子）。"
  (let ((entries (chat-history-cursor-entries cursor)))
    (when (plusp (length entries))
      (let ((index (chat-history-cursor-index cursor)))
        (if (null index)
            ;; 在 draft 上：先把这行记成 draft（改动就留在这儿），再跳到最新那条。
            (let ((last (1- (length entries))))
              (setf (chat-history-cursor-draft cursor) current-text
                    (chat-history-cursor-index cursor) last)
              (values (aref entries last) t))
            ;; 在历史里：先把这一行改过的样子写回工作副本，再往前一条；最旧那条就停住。
            (progn
              (setf (aref entries index) current-text)
              (if (zerop index)
                  (values nil nil)
                  (let ((previous (1- index)))
                    (setf (chat-history-cursor-index cursor) previous)
                    (values (aref entries previous) t)))))))))

(defun chat-history-next (cursor current-text)
  "按「下」：从 CURRENT-TEXT 往后翻一条；已经过了最新那条就恢复 draft。

返回两个值与 CHAT-HISTORY-PREVIOUS 相同：没变化就给 NIL。已经在 draft 上什么都不做。"
  (let ((entries (chat-history-cursor-entries cursor)))
    (when (plusp (length entries))
      (let ((index (chat-history-cursor-index cursor)))
        (when index
          ;; 同 CHAT-HISTORY-PREVIOUS：先把这一行改过的样子写回工作副本。
          (setf (aref entries index) current-text)
          (if (= index (1- (length entries)))
              ;; 最新那条之后：恢复 draft —— 那是翻历史之前正在写的那行，一个字不改。
              (progn
                (setf (chat-history-cursor-index cursor) nil)
                (values (chat-history-cursor-draft cursor) t))
              (let ((next (1+ index)))
                (setf (chat-history-cursor-index cursor) next)
                (values (aref entries next) t))))))))
