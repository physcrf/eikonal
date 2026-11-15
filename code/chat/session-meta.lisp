;;;; session-meta.lisp --- 对话管理用的元数据：标题、最后活动。
;;;;
;;;; 从 SESSION.LISP 拆出（文件大小 ratchet：顶层定义数 29 > 25）。槽本身（TITLE /
;;;; CREATED-AT / LAST-ACTIVE-AT / FOLDER）还在 SESSION.LISP 的类上 —— 这里只放读它们
;;;; 的纯函数：自动标题、排序用的时间、记一次活动。
;;;;
;;;; 加载顺序：SESSION 之后、SESSION-REGISTRY 之前（登记表按 LAST-ACTIVE 排清单）。
(cl:in-package #:eikonal.chat)

(defparameter +chat-session-title-limit+ 48
  "清单里标题最长多少字；超出补省略号。")

(defun chat-session-derived-title (session)
  "没改过标题时的标题：第一条**用户**消息的第一行非空内容，最多 48 字。
没有用户消息（空对话/只有系统消息）给 NIL。"
  (let ((first-user
          (find-if (lambda (message) (eq (chat-message-role message) :user))
                   (chat-session-messages session))))
    (when first-user
      (let ((line nil))
        (with-input-from-string (in (or (chat-message-text first-user) ""))
          (loop for candidate = (read-line in nil nil)
                while (and candidate (null line))
                do (let ((trimmed (string-trim '(#\Space #\Tab #\Return) candidate)))
                     (when (plusp (length trimmed))
                       (setf line trimmed)))))
        (cond ((null line) nil)
              ((> (length line) +chat-session-title-limit+)
               (concatenate 'string (subseq line 0 +chat-session-title-limit+) "…"))
              (t line))))))

(defun chat-session-display-title (session)
  "清单和面板上显示的标题：用户改过就用它，否则用第一条用户消息，空对话给「（空对话）」。"
  (or (chat-session-title session)
      (chat-session-derived-title session)
      "（空对话）"))

(defun chat-session-last-active (session)
  "排序用的「最后动过」时刻：LAST-ACTIVE-AT，没有就退回创建时间。"
  (or (chat-session-last-active-at session)
      (chat-session-created-at session)))

(defun chat-session-touch (session)
  "记一次活动（开回合、收尾、改标题/文件夹都算），返回 SESSION。"
  (setf (chat-session-last-active-at session) (get-universal-time))
  session)
