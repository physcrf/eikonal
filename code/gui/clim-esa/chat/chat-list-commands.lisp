;;;; chat-list-commands.lisp --- `*Chats*` 清单的命令与键位。
;;;;
;;;; 清单本身（模式、渲染、行↔会话）在 CHAT-LIST.LISP。这里只做「对当前行做点什么」：
;;;; 打开 / 新建 / 重命名 / 归档 / 删除（软删除）/ 恢复 / 切范围 / 刷新 / 退出，
;;;; 以及 `M-x eikonal.editor.chat:list-chats`（C-x l）这个入口。
;;;;
;;;; 删除是**软删除**（用户 2026-11-15 选的）：会话进 `:TRASH` 文件夹，从正常清单里
;;;; 消失，`u` 随时能恢复；磁盘上的 `.lisp` 一个字节都不动（见
;;;; EIKONAL.CHAT:CHAT-SESSION-SET-FOLDER）。

(cl:in-package #:eikonal.editor.chat)

(defun chats-frame ()
  (let ((frame eikonal.clim:*application-frame*))
    (and (typep frame 'eikonal) frame)))

(defun chats-message (control &rest arguments)
  (apply #'display-message control arguments))

(defun chats-row-session (buffer)
  "当前行的会话；不是对话行就给 NIL 并提示。"
  (or (eikonal.editor.chat:chats-current-session buffer)
      (progn (chats-message "这一行不是对话") nil)))

(defun chats-refresh-panel (frame session &optional (buffer (current-buffer)))
  "让左侧面板显示 SESSION，并让清单记住这条会话的锚点（面板跟着锚点走）。"
  (when (and frame session)
    (when buffer
      (setf (eikonal.editor.chat:chats-list-anchor buffer) (eikonal.chat:chat-session-anchor session)))
    (eikonal.editor.chat:show-chat-session frame session)))

(defun chats-open-current (&optional (buffer (current-buffer)))
  "RET：**直接进光标这条对话** —— 面板换过去，清单窗口随即关闭并销毁。

跑着回合的那条也能切过去看；切不过去时只提示、**不关窗口**，人还留在清单里可以换一条。
"
  (let ((session (chats-row-session buffer))
        (frame (chats-frame)))
    (when (and session frame)
      (handler-case
          (cond
            ((not (eq (eikonal.chat:switch-chat-session session) session))
             (chats-message "切不了这条对话"))
            (t
             ;; 先让面板换过去（此刻清单缓冲区还活着，锚点要写在它身上），再关窗口：
             ;; `CLOSE-TEMPORARY-WINDOW` 会还原布局（聊天列回来）并把这块一次性缓冲区
             ;; 销毁，人就落在刚选中的那条对话上。标题要在销毁前取。
             (let ((title (eikonal.chat:chat-session-display-title session)))
               (chats-refresh-panel frame session buffer)
               (when (null (eikonal.chat:chat-session-messages session))
                 (eikonal.editor.base::set-temporary-window-return-focus buffer :input))
               (close-temporary-window buffer frame)
               (chats-message "切到「~a」" title))))
        ;; 目标自己是归档/废纸篓里的隐藏会话、且正在跑时 SET-FOLDER 会拒绝；
        ;; 这不是程序错误，报在迷你缓冲里，别让它进调试器。
        (error (condition)
          (chats-message "~a" condition))))))

(defun chats-new-session (&optional (buffer (current-buffer)))
  "n：在这个工作区开一条新对话（旧的不删，见 NEW-CHAT-SESSION）。"
  (let ((anchor (eikonal.editor.chat:chats-list-anchor buffer))
        (frame (chats-frame)))
    (let ((session (eikonal.chat:new-chat-session anchor)))
      (cond
        ((null session) (chats-message "开不了新对话"))
        (t
         (chats-refresh-panel frame session buffer)
         ;; 新会话是空的：清单关掉后把焦点交给输入框（否则打开清单前的 :transcript
         ;; 会被 CLOSE-TEMPORARY-WINDOW 还原回来，C-y/M-y 落在只读表上）。
         (eikonal.editor.base::set-temporary-window-return-focus buffer :input)
         (eikonal.editor.chat:chats-render buffer)
         (chats-message "新对话（~a）" (namestring anchor)))))))

(defun chats-rename-current (&optional (buffer (current-buffer)))
  "r：改标题；留空就恢复成「第一条用户消息」那种自动标题。"
  (let ((session (chats-row-session buffer))
        (frame (chats-frame)))
    (when session
      (multiple-value-bind (text cancelled-p)
          (eikonal.editor.chat:read-minibuffer-line* (eikonal.clim:frame-standard-input frame)
                                "对话标题（留空 = 自动）："
                                :initial (or (eikonal.chat:chat-session-title session) ""))
        (unless cancelled-p
          (let ((trimmed (string-trim '(#\Space #\Tab #\Newline) text)))
            (setf (eikonal.chat:chat-session-title session)
                  (if (plusp (length trimmed)) trimmed nil))
            (eikonal.chat:chat-session-touch session)
            (eikonal.chat:chat-store-note-change session)
            (eikonal.editor.chat:chats-render buffer)
            (chats-message "标题：~a" (eikonal.chat:chat-session-display-title session))))))))

(defun chats-bury-session (frame session)
  "把 SESSION 移出正常清单之后，面板该显示谁：同工作区另一条，没有再新建一条空的。"
  (when (and frame (eq (frame-chat-session frame) session))
    (let* ((anchor (eikonal.chat:chat-session-anchor session))
           (next (or (eikonal.chat:find-chat-session anchor)
                     (eikonal.chat:chat-session-for-anchor anchor))))
      (eikonal.editor.chat:show-chat-session frame next))))

(defun chats-move-current (folder verb &optional (buffer (current-buffer)))
  "把当前行移进 FOLDER（:ARCHIVED / :TRASH / :INBOX），VERB 是给提示用的词。"
  (let ((session (chats-row-session buffer))
        (frame (chats-frame)))
    (when session
      ;; 正在跑的会话不能归档/删除；CHAT-SESSION-SET-FOLDER 会拒绝。这里把拒绝
      ;; 报成迷你缓冲消息，别让普通 ERROR 穿过命令循环进调试器。
      (handler-case
          (eikonal.chat:chat-session-set-folder session folder)
        (error (condition)
          (chats-message "~a" condition)
          (return-from chats-move-current nil)))
      (chats-bury-session frame session)
      (eikonal.editor.chat:chats-render buffer)
      (chats-message "~a「~a」" verb (eikonal.chat:chat-session-display-title session)))))

(defun chats-archive-current (&optional (buffer (current-buffer)))
  "a：归档（`A`，回正常清单用 u）。"
  (chats-move-current :archived "已归档" buffer))

(defun chats-restore-current (&optional (buffer (current-buffer)))
  "u：恢复回正常清单（归档 / 废纸篓都适用）。"
  (chats-move-current :inbox "已恢复" buffer))

(defun chats-delete-current (&optional (buffer (current-buffer)))
  "d：软删除（进废纸篓 `D`，可恢复；先问一句）。"
  (let ((session (chats-row-session buffer)))
    (when session
      (multiple-value-bind (text cancelled-p)
          (eikonal.editor.chat:read-minibuffer-line
           (eikonal.clim:frame-standard-input (chats-frame))
           (format nil "删除「~a」？进废纸篓，之后还能恢复（yes/no）："
                   (eikonal.chat:chat-session-display-title session))
           :completions '("yes" "no")
           ;; :INITIAL 会真的把 "no" 插进输入行；用户按提示敲 y 得到 "noy"，
           ;; 删除被当成取消。这里要的是「空回车 = no」的默认值。
           :default "no")
        (cond
          (cancelled-p (chats-message "取消"))
          ((member (string-downcase (string-trim '(#\Space) text))
                   '("yes" "y") :test #'string=)
           (chats-move-current :trash "已删除" buffer))
          (t (chats-message "取消")))))))

(defun chats-cycle-scope (&optional (buffer (current-buffer)))
  "TAB：本工作区 → 全部工作区 → 已归档/废纸篓 → 本工作区。"
  (let* ((scope (eikonal.editor.chat:chats-list-scope buffer))
         (next (case scope
                 (:workspace :all)
                 (:all :archived)
                 (t :workspace))))
    (setf (eikonal.editor.chat:chats-list-scope buffer) next)
    (eikonal.editor.chat:chats-render buffer)
    (chats-message "清单范围：~a"
                   (case next
                     (:workspace "本工作区")
                     (:all "全部工作区")
                     (:archived "已归档 + 废纸篓")))))

(defun chats-refresh-current (&optional (buffer (current-buffer)))
  (eikonal.editor.chat:chats-render buffer)
  (chats-message "对话清单已刷新"))

(defun chats-quit-current (&optional (buffer (current-buffer)))
  "q / Esc：关掉清单这块**临时窗口** —— 还原打开前的布局，再销毁这份缓冲区。

顺序与销毁语义都在 `CLOSE-TEMPORARY-WINDOW` 里；清单只是临时窗口的第一个用户。"
  (close-temporary-window buffer (chats-frame))
  (chats-message "对话清单已关闭"))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(define-internal-command (com-chats-open :name "Chats open" :command-table eikonal.editor.chat:chats-table) ()
  (chats-open-current))

(define-internal-command (com-chats-new :name "Chats new" :command-table eikonal.editor.chat:chats-table) ()
  (chats-new-session))

(define-internal-command (com-chats-rename :name "Chats rename" :command-table eikonal.editor.chat:chats-table) ()
  (chats-rename-current))

(define-internal-command (com-chats-archive :name "Chats archive" :command-table eikonal.editor.chat:chats-table) ()
  (chats-archive-current))

(define-internal-command (com-chats-delete :name "Chats delete" :command-table eikonal.editor.chat:chats-table) ()
  (chats-delete-current))

(define-internal-command (com-chats-restore :name "Chats restore" :command-table eikonal.editor.chat:chats-table) ()
  (chats-restore-current))

(define-internal-command (com-chats-scope :name "Chats scope" :command-table eikonal.editor.chat:chats-table) ()
  (chats-cycle-scope))

(define-internal-command (com-chats-refresh :name "Chats refresh" :command-table eikonal.editor.chat:chats-table) ()
  (chats-refresh-current))

(define-internal-command (com-chats-quit :name "Chats quit" :command-table eikonal.editor.chat:chats-table) ()
  (chats-quit-current))
