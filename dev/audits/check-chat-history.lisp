;;; 审计：聊天输入框的历史（code/chat/history.lisp）—— 按上下键像 bash 那样翻。
;;;
;;;   sbcl --non-interactive --load check-chat-history.lisp
;;;
;;; 这一份只碰语言中立那一层（不开窗、不连模型）：历史取哪些消息、顺序怎样，以及游标的
;;; 边界语义 —— 从 draft 起翻、最旧那条停住、过了最新那条恢复 draft、翻之前改过的那行写
;;; 回工作副本而**会话里真正的用户消息一个字不动**、空历史什么都不做。
;;;
;;; 真窗口里按上下键那一段（命令表绑的键、输入框缓冲区真的被替换、光标落在末尾）在
;;; dev/repl/probe-chat-panel.lisp，无窗审计碰不到。
;;;
;;; **全程把 EIKONAL_STATE_DIR 指到临时目录**：这一份会真的登记会话，绝不往用户真实的
;;; ~/.eikonal.d/（本机是个坚果云同步目录）里写进审计造出来的假会话。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-history-audit/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *anchor* #p"/tmp/eikonal-chat-history-audit/dir/")

(defun new-session-with (user-texts)
  "造一条会话：每个 USER-TEXTS 里的一段记成用户消息，后面跟一条助手消息。

带助手消息是故意的：验历史只挑用户那条。"
  (let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
    (dolist (text user-texts session)
      (eikonal.chat:chat-append-message session :user text)
      (eikonal.chat:chat-append-message session :assistant (format nil "echo: ~a" text)))))

(defun user-texts (session)
  "SESSION 里用户消息的正文，最旧在前（与 CHAT-HISTORY-ENTRIES 独立地数一遍，好对照）。"
  (loop for message in (eikonal.chat:chat-session-messages session)
        when (eq (eikonal.chat:chat-message-role message) :user)
          collect (eikonal.chat:chat-message-text message)))

(defun cursor-for (session)
  "照 SESSION 的历史造一个游标。"
  (eikonal.chat:make-chat-history-cursor
   :entries (eikonal.chat:chat-history-entries session)))

(defmacro with-page ((new changed cursor text) form &body body)
  "跑一次翻页 FORM（CHAT-HISTORY-PREVIOUS/NEXT），把 NEW/CHANGED/TEXT 绑上；TEXT 更新成
「没有变化就保持原样」。"
  `(multiple-value-bind (,new ,changed) ,form
     (declare (ignorable ,new ,changed))
     (setf ,text (or ,new ,text))
     ,@body))

;;; ---------------------------------------------------------------------------
;;; 1. 历史条目：只挑用户消息、最旧在前
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.chat:make-chat-session :anchor *anchor*)))
  (eikonal.chat:chat-append-message session :user "第一个问题")
  (eikonal.chat:chat-append-message session :assistant "回答")
  (eikonal.chat:chat-append-message session :assistant "想一下" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "调用工具" :kind :tool-call)
  (eikonal.chat:chat-append-message session :assistant "工具结果" :kind :tool-result)
  (eikonal.chat:chat-append-message session :assistant "出错了" :kind :error :error-p t)
  (eikonal.chat:chat-append-message session :system "系统说明")
  (eikonal.chat:chat-append-message session :user "第二个问题")
  (check "只挑用户消息（助手/思考/工具/错误/系统都不算）"
         (equal (eikonal.chat:chat-history-entries session)
                '("第一个问题" "第二个问题"))
         (format nil "~s" (eikonal.chat:chat-history-entries session)))
  (check "顺序最旧在前、最新在后"
         (equal (eikonal.chat:chat-history-entries session) (user-texts session))))

(check "没有用户消息时历史为空"
       (null (eikonal.chat:chat-history-entries
              (eikonal.chat:make-chat-session :anchor *anchor*))))

;;; ---------------------------------------------------------------------------
;;; 2. 翻的边界：draft → 最新 → 最旧（停住）→ 逐条回来 → draft
;;; ---------------------------------------------------------------------------

(let* ((session (new-session-with '("第一条" "第二条")))
       (cursor (cursor-for session))
       (text ""))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "从 draft 按上：先把这行记成 draft，再跳到最新那条"
           (and changed (string= new "第二条") (string= (eikonal.chat:chat-history-cursor-draft cursor) ""))
           (format nil "~s draft=~s" new (eikonal.chat:chat-history-cursor-draft cursor))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "再按上：逐条往前，到前一条" (and changed (string= new "第一条"))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "到了最旧那条再按上：没有变化（不报错）" (null changed))
    (check "停住那一手给的文本是 NIL（界面什么都不做）" (null new))
    (check "停在最旧那条：index 是 0" (eql (eikonal.chat:chat-history-cursor-index cursor) 0)))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "按下：逐条往后" (and changed (string= new "第二条"))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "过了最新那条再按下：恢复 draft（这里 draft 是空的）"
           (and changed (string= new "")))
    (check "回到 draft：index 回 NIL" (null (eikonal.chat:chat-history-cursor-index cursor))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "已经在 draft 上再按下：什么都不做" (null changed))))

;;; draft 里写了一半再翻上去、翻回来，内容还在（一个字不改）。
(let* ((session (new-session-with '("甲" "乙")))
       (cursor (cursor-for session))
       (text "写了一半的草稿"))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "在写了一半的 draft 上按上：翻到最新那条" (and changed (string= new "乙")))
    (check "翻上去之后 draft 记着刚才那半句"
           (string= "写了一半的草稿" (eikonal.chat:chat-history-cursor-draft cursor))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "再按回来：draft 一字不改" (and changed (string= new "写了一半的草稿")))
    (check "draft 回来之后 index 是 NIL"
           (null (eikonal.chat:chat-history-cursor-index cursor)))))

;;; ---------------------------------------------------------------------------
;;; 3. 翻之前那一行改过：改动写回工作副本，会话里真正的用户消息不动
;;; ---------------------------------------------------------------------------

(let* ((session (new-session-with '("甲" "乙")))
       (cursor (cursor-for session))
       (text ""))
  ;; 翻到最新那条（乙），把它改一笔，再按上（改 youngest 那条、去 甲）。
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "（准备）翻到乙" (string= new "乙")))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor "乙改过了")
    (check "改过的那条再按上：翻到甲" (and changed (string= new "甲"))))
  ;; 再按下来看：翻回去还看得到改过的样子。
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "翻回去还看得到改过的样子（工作副本）" (and changed (string= new "乙改过了"))
           (format nil "~s" new)))
  (check "会话里那条真正的用户消息一个字没被改"
         (equal (user-texts session) '("甲" "乙"))
         (format nil "~s" (user-texts session)))
  (check "工作副本确实另存了一份（不是会话里那个字符串对象被换了）"
         (equalp (eikonal.chat:chat-history-cursor-entries cursor) #("甲" "乙改过了"))
         (format nil "~s" (eikonal.chat:chat-history-cursor-entries cursor))))

;;; 最旧那条上改了也一样：改动记下来，往下翻再翻回来还看得见。
(let* ((session (new-session-with '("甲" "乙")))
       (cursor (cursor-for session))
       (text ""))
  (dotimes (i 2)
    (with-page (new changed cursor text)
        (eikonal.chat:chat-history-previous cursor text)))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor "甲改过了")
    (check "在最旧那条上按上：停住（没有变化）" (null changed)))
  ;; 输入框里现在显示的是改过的那份（上一步没有「变化」，TEXT 得手动跟上）。
  (setf text "甲改过了")
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "从最旧那条按下：到乙" (and changed (string= new "乙"))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "再翻回最旧那条：改过的样子还在" (and changed (string= new "甲改过了"))
           (format nil "~s" new)))
  (check "最旧那条改了也一样不影响会话" (equal (user-texts session) '("甲" "乙"))))

;;; ---------------------------------------------------------------------------
;;; 4. 空历史、只有一条的边界
;;; ---------------------------------------------------------------------------

(let ((cursor (eikonal.chat:make-chat-history-cursor)))
  (multiple-value-bind (new changed)
      (eikonal.chat:chat-history-previous cursor "草稿")
    (check "空历史按上：没有变化" (and (null new) (null changed))))
  (multiple-value-bind (new changed)
      (eikonal.chat:chat-history-next cursor "草稿")
    (check "空历史按下：没有变化" (and (null new) (null changed))))
  (check "没翻过时 index 就是 NIL（在 draft 上）"
         (null (eikonal.chat:chat-history-cursor-index cursor))))

(let* ((session (new-session-with '("只有一条")))
       (cursor (cursor-for session))
       (text ""))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "只有一条时按上：就是它" (and changed (string= new "只有一条"))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "只有一条时再按上：停住" (null changed)))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "只有一条时按下：回 draft（空）" (and changed (string= new ""))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-next cursor text)
    (check "只有一条时在 draft 上再按下：不变" (null changed))))

;;; ---------------------------------------------------------------------------
;;; 5. 复位：发送成功 / 换会话（发送后重取历史，刚发的能翻到）
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session :anchor *anchor*))
       (cursor (eikonal.chat:make-chat-history-cursor))
       (text ""))
  (eikonal.chat:chat-send session "第一问")
  (eikonal.chat:chat-history-reset cursor (eikonal.chat:chat-history-entries session))
  (check "发送后复位：index 回 NIL、draft 清空"
         (and (null (eikonal.chat:chat-history-cursor-index cursor))
              (string= "" (eikonal.chat:chat-history-cursor-draft cursor))))
  ;; 先翻到历史里（index 不是 NIL），再发一条、再复位：位置也要回 draft。
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "（准备）翻到历史里 index 不是 NIL"
           (eql (eikonal.chat:chat-history-cursor-index cursor) 0)))
  (eikonal.chat:chat-send session "第二问")
  (eikonal.chat:chat-history-reset cursor (eikonal.chat:chat-history-entries session))
  (check "发送后复位：翻到一半的位置也回 draft"
         (null (eikonal.chat:chat-history-cursor-index cursor)))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor "")
    (check "刚发出去的那条立刻是最新一条（历史重取过）"
           (and changed (string= new "第二问")))))

;; 换会话：复位之后翻出来的是新会话的历史，绝不串上一条的。
(let* ((session-a (new-session-with '("A 的问题")))
       (session-b (new-session-with '("B1" "B2")))
       (cursor (cursor-for session-a))
       (text ""))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "（准备）在会话 A 上翻到 A 的问题" (and changed (string= new "A 的问题"))))
  (eikonal.chat:chat-history-reset cursor (eikonal.chat:chat-history-entries session-b))
  (check "换会话复位：index 回 NIL、draft 清空"
         (and (null (eikonal.chat:chat-history-cursor-index cursor))
              (string= "" (eikonal.chat:chat-history-cursor-draft cursor))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor "")
    (check "换会话之后按上：给的是新会话的最新那条（不串）"
           (and changed (string= new "B2"))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "再按上：新会话的前一条" (and changed (string= new "B1"))))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "新会话只有两条：到最旧就停住" (null changed))
    (check "停住时翻不出旧会话的 A 的问题"
           (not (search "A 的问题" (format nil "~s" (eikonal.chat:chat-history-cursor-entries cursor)))))))

;;; ---------------------------------------------------------------------------
;;; 6. 多行条目原样保留（输入框可以写好几行）
;;; ---------------------------------------------------------------------------

(let* ((multiline (format nil "第一行~%第二行"))
       (session (new-session-with (list multiline)))
       (cursor (cursor-for session))
       (text ""))
  (with-page (new changed cursor text)
      (eikonal.chat:chat-history-previous cursor text)
    (check "带换行的历史条目原样翻出来"
           (and changed (string= new multiline))
           (format nil "~s" new))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
