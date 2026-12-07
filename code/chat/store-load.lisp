;;; 聊天存储的读取/迁移（GB1：从 STORE.LISP 拆出）。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 读回来（一个进程只真读一次）
;;; ---------------------------------------------------------------------------

;;; 读、列目录与「当前会话 id」的目录扫描在 WORKSPACE.LISP（CHAT-STORE-READ-FORM /
;;; CHAT-STORE-LIST-SESSION-FILES / CHAT-STORE-WORKSPACE-CURRENT-ID）。

(defun chat-store-record-from-form (data path)
  "从读回来的 DATA 里取版本 2 的会话记录；不是版本 2 就 warning 并返回 NIL。"
  (let ((record (and (listp data)
                     (eql (getf data :version) 2)
                     (getf data :session))))
    (unless record
      (warn "~a 不是版本 2 的会话文件，跳过。" path))
    record))

(defun chat-store-register-record (record index source)
  "Turn one session RECORD into a registered session, or NIL when it is bad.

INDEX/SOURCE are only for the warning.  A version-2 file already sitting in its
own workspace directory is left alone, so start-up does not rewrite every chat.
"
  (handler-case
      (let ((session (chat-session-from-plist record)))
        ;; 扁平文件先读、随后工作区目录又扫一遍时，刚 rename 进去的那个文件会
        ;; 被第二条路径再读一次；同一 (id, 锚点) 已经登记过就跳过，别在清单里
        ;; 出现两条明明是同一条的会话。
        (if (find-if (lambda (existing)
                       (and (string= (chat-session-id existing)
                                     (chat-session-id session))
                            (equal (chat-session-key existing)
                                   (chat-session-key session))))
                     (all-chat-sessions))
            (progn
              (warn "~a 里第 ~d 条会话重复（id ~a），跳过。"
                    source index (chat-session-id session))
              nil)
            (progn
              (register-chat-session session)
              session)))
    (error (condition)
      (warn "~a 里第 ~d 条会话读不动，跳过（锚点 ~s）：~a"
            source index (getf record :anchor) condition)
      nil)))

(defun chat-store-load-session-files (files)
  "读 FILES 里的版本 2 会话文件，返回（恢复条数 会话表）。会话表按文件顺序。"
  (let ((count 0)
        (sessions '()))
    (dolist (path files (values count (nreverse sessions)))
      (let* ((record (chat-store-record-from-form
                      (chat-store-read-form path) path))
             (session (and record
                           (chat-store-register-record record 0 path))))
        (when session
          (incf count)
          (push session sessions))))))

(defun chat-store-load-workspace-directories (workspaces)
  "读每个工作区目录里的会话文件，返回恢复条数。

读完一个工作区再按它的挂载记录把 `:CURRENT` 那条重新登记一次 —— 登记表最前就是「当前
会话」，于是「上次在看哪条」跨进程留得住；记录里没有（或那条已经不在了）就保持「最新的
那条是当前」（文件按创建顺序登记，最后登记的自然最新）。
"
  (let ((count 0))
    (dolist (workspace workspaces count)
      (multiple-value-bind (restored sessions)
          (chat-store-load-session-files (chat-store-list-session-files workspace))
        (incf count restored)
        (let ((current-id (chat-store-workspace-current-id workspace)))
          (when current-id
            (let ((current (find current-id sessions
                                 :key #'chat-session-id :test #'string=)))
              (when current
                (register-chat-session current)))))))))

(defun chat-store-load (&key force)
  "Restore sessions from disk, answering how many were registered.

**Idempotent**: one real read per process (`*CHAT-STORE-LOADED-P*`); FORCE rereads.
Reads `chats/<workspace>/*.lisp` — one version-2 file per session, one directory
per workspace; each workspace's `workspace.sexp` names the session to restore as
current.

Missing/unreadable/unknown versions are treated as \"no sessions\": start-up should
not fail because one file is bad.
"
  (when (or force (not *chat-store-loaded-p*))
    (setf *chat-store-loaded-p* t)
    (let ((*chat-store-loading-p* t))
      (chat-store-load-workspace-directories
       (chat-store-list-workspace-directories (chat-store-directory))))))
