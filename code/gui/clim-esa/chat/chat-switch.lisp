;;; 在工作区里切换对话（C-x l）：列出这个锚点目录下的全部会话，选一条显示。
;;;
;;; 从 CHAT-COMMANDS.LISP 拆出来（2026-11-12，文件大小 ratchet：那个文件只减不增）。
;;; 面板、输入框与 `SHOW-CHAT-SESSION` 都在 chat-commands / eikonal.chat 里，这里只做
;;; 「列清单 → 选 → 交给 SHOW-CHAT-SESSION」。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 清单里的一行
;;; ---------------------------------------------------------------------------

(defun chat-menu-time-label (universal-time)
  "对话清单里那截时间：`MM-DD HH:MM`（本机墙上时间）。"
  (multiple-value-bind (second minute hour day month)
      (decode-universal-time universal-time)
    (declare (ignore second))
    (format nil "~2,'0d-~2,'0d ~2,'0d:~2,'0d" month day hour minute)))

(defun chat-menu-snippet (text)
  "对话清单里那截正文：第一条非空行，最多 28 个字，多了接 `…`。"
  (let ((line nil))
    (with-input-from-string (in (or text ""))
      (loop for candidate = (read-line in nil nil)
            while (and candidate (null line))
            do (let ((trimmed (string-trim '(#\Space #\Tab #\Return) candidate)))
                 (when (plusp (length trimmed))
                   (setf line trimmed)))))
    (cond ((null line) "（没有正文）")
          ((> (length line) 28)
           (concatenate 'string (subseq line 0 28) "…"))
          (t line))))

(defun chat-session-menu-label (session index current)
  "对话清单里的一行：`编号 时间 首句（条数）`，当前那条带标记。

编号从 1 起、零填充两位。补全按前缀匹配，所以打 `03` 就只命中第三行；时间与首句给人看，
认编号还是认字都行（见 CHAT-SESSION-FROM-MENU）。
"
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (first-user (find-if (lambda (message)
                                (eq (eikonal.chat:chat-message-role message) :user))
                              messages))
         (stamp (and first-user (eikonal.chat:chat-message-timestamp first-user))))
    (format nil "~2,'0d ~@[~a ~]~@[~a~]（~d 条）~:[~;  ← 当前~]"
            (1+ index)
            (and stamp (chat-menu-time-label stamp))
            (and first-user
                 (chat-menu-snippet (eikonal.chat:chat-message-text first-user)))
            (length messages)
            (eq session current))))

(defun chat-session-from-menu (sessions labels line)
  "把迷你缓冲读回来的 LINE 对到 SESSIONS 里的一条：纯数字是编号，
否则按整条标签或唯一前缀。对不上、前缀有歧义时返回 NIL。"
  (let* ((line (string-trim '(#\Space #\Tab) (or line "")))
         (digits (string-left-trim "#" line))
         (index (and (plusp (length digits))
                     (every #'digit-char-p digits)
                     (parse-integer digits))))
    (cond
      ((and index (<= 1 index (length sessions)))
       (nth (1- index) sessions))
      ((zerop (length line))
       nil)
      (t
       (let ((exact (position line labels :test #'string=)))
         (if exact
             (nth exact sessions)
             (let ((matches (remove-if-not
                             (lambda (label)
                               (and (<= (length line) (length label))
                                    (string= line label :end2 (length line))))
                             labels)))
               (when (= (length matches) 1)
                 (nth (position (first matches) labels :test #'string=)
                      sessions)))))))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-chat-switch-minibuffer
                                            :name "Switch chat (minibuffer)"
                                            :command-table global-table) ()
  "在迷你缓冲里列出当前标签页所在**工作区**的全部对话，选一条切过去。

`C-x l` 现在开的是 `*Chats*` 清单（见 CHAT-LIST.LISP）；这一条留作快捷键更少的
替代路（M-x `chat-switch-minibuffer`），一行一个编号，打完回车就切。

一个工作区就是一个目录锚点：C-x n 在这个目录下开新对话时旧的不删，所以同一个目录可以
攒下一整串对话。这条命令是回去的路 —— 清单按创建时间从新到旧排，当前那条带标记。
面板永远跟着当前标签页走，切的是「这个目录的当前会话」，同目录别的标签页也会看到它。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (and (typep frame 'eikonal) (editor-page-buffer frame))))
    (if (null buffer)
        (mini:display-message "没有可用的标签页，切不了对话")
        (let* ((anchor (buffer-anchor buffer))
               (sessions (eikonal.chat:chat-workspace-sessions anchor))
               (current (eikonal.chat:find-chat-session anchor))
               (labels (loop for session in sessions
                             for index from 0
                             collect (chat-session-menu-label session index current))))
          (cond
            ((null sessions)
             (mini:display-message "这个工作区还没有对话"))
            ((null (rest sessions))
             (mini:display-message "这个工作区只有一条对话（C-x n 开新的）"))
            (t
             (multiple-value-bind (line cancelled-p)
                 (read-minibuffer-line
                  (eikonal.clim:frame-standard-input frame)
                  "切换到对话（输入编号或前缀，TAB 补全）："
                  :completions labels)
               (cond
                 (cancelled-p
                  (mini:display-message "取消"))
                 (t
                  (let* ((target (chat-session-from-menu sessions labels line))
                         (label (and target
                                     (nth (position target sessions :test #'eq)
                                          labels))))
                    (cond
                      ((null target)
                       (mini:display-message "没有这条对话"))
                      ((null (eikonal.chat:switch-chat-session target))
                       (mini:display-message "上一回合还在跑，等它答完再切"))
                      (t
                       (show-chat-session frame target)
                       (mini:display-message "切到 ~a" label)))))))))))))

;; C-x l 归 *Chats* 清单（见 CHAT-LIST-COMMANDS.LISP）；这条迷你缓冲版没有键位。
(eikonal.editor.base:define-user-command (chat-switch-minibuffer
                                          :from com-chat-switch-minibuffer
                                          :name "Switch chat (minibuffer)"
                                          :command-table eikonal.editor.base::global-table) ()
  "用户入口：在迷你缓冲里列出当前工作区的全部对话，选一条切过去。")
