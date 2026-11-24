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

(defun chat-store-register-record (record index source &key dirty)
  "Turn one session RECORD into a registered session, or NIL when it is bad.

INDEX/SOURCE are only for the warning.  DIRTY says the file is not where a save
would put it (old single-file layout, or a misfiled session): the next save must
write it into its workspace directory.  A version-2 file already sitting in its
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
              (when dirty
                (setf (gethash session *chat-store-dirty-sessions*) t))
              session)))
    (error (condition)
      (warn "~a 里第 ~d 条会话读不动，跳过（锚点 ~s）：~a"
            source index (getf record :anchor) condition)
      nil)))

(defun chat-store-load-session-files (files &key dirty)
  "读 FILES 里的版本 2 会话文件，返回（恢复条数 会话表）。会话表按文件顺序。"
  (let ((count 0)
        (sessions '()))
    (dolist (path files (values count (nreverse sessions)))
      (let* ((record (chat-store-record-from-form
                      (chat-store-read-form path) path))
             (session (and record
                           (chat-store-register-record record 0 path :dirty dirty))))
        (when session
          (incf count)
          (push session sessions))))))

(defun chat-store-relocate-session-file (session source)
  "把 SOURCE 里的会话文件挪进 SESSION 自己的工作区目录（旧的扁平布局迁移）。

同一块盘上 rename 是原子的、内容一个字节都不用重写；rename 不成就从内存再写一份再删
旧文件。两步都失败就把旧文件留着 —— 下次读到重复的一条，总比丢掉对话好。
"
  (let ((target (chat-session-pathname session)))
    (handler-case
        (progn
          (ensure-directories-exist target)
          (uiop:rename-file-overwriting-target source target)
          t)
      (error (condition)
        (warn "会话文件 ~a 挪不到 ~a：~a" source target condition)
        (when (chat-store-write-session session)
          ;; 删旧文件失败要出声：留着它下次会被当成第二条同 id 的会话读回来。
          (handler-case (delete-file source)
            (error (condition)
              (warn "旧会话文件 ~a 删不掉（新位置已经写了一份）：~a"
                    source condition)))
          t)))))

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

(defun chat-store-load-flat-session-files (files)
  "读分层之前那一版 `chats/<id>.lisp`，读一条就把它挪进对应工作区目录。"
  (let ((count 0))
    (dolist (path files count)
      (let* ((record (chat-store-record-from-form
                      (chat-store-read-form path) path))
             (session (and record (chat-store-register-record record 0 path))))
        (when session
          (incf count)
          (chat-store-relocate-session-file session path))))))

(defun chat-store-load-legacy-file ()
  "读版本 1 的单文件 `chats.lisp`；恢复出来的会话标脏，下次保存按工作区写开。"
  (let ((data (chat-store-read-form (chat-store-pathname))))
    (unless (and (listp data) (eql (getf data :version) 1))
      (warn "会话文件版本不认识（~s），整份忽略：~a"
            (and (listp data) (getf data :version)) (chat-store-pathname))
      (return-from chat-store-load-legacy-file nil))
    (let ((count 0))
      (loop for record in (getf data :sessions)
            for index from 0
            do (when (chat-store-register-record
                      record index (chat-store-pathname) :dirty t)
                 (incf count)))
      count)))

(defun chat-store-load (&key force)
  "Restore sessions from disk, answering how many were registered.

**Idempotent**: one real read per process (`*CHAT-STORE-LOADED-P*`); FORCE rereads.
Preference order:

  1. `chats/<workspace>/*.lisp` — one version-2 file per session, one directory per
     workspace (the current layout); each workspace's `workspace.sexp` names the
     session to restore as current;
  2. `chats/<id>.lisp` — the flat per-session layout used before workspaces existed:
     each file is read and then moved into its own workspace directory;
  3. `chats.lisp` version 1 (the oldest single file) — restored sessions are marked
     dirty, so the next save writes them as per-workspace files.

Missing/unreadable/unknown versions are treated as \"no sessions\": start-up should
not fail because one file is bad.
"
  (when (or force (not *chat-store-loaded-p*))
    (setf *chat-store-loaded-p* t)
    (let* ((*chat-store-loading-p* t)
           (directory (chat-store-directory))
           (workspaces (chat-store-list-workspace-directories directory))
           (flat-files (chat-store-list-session-files directory)))
      (cond
        ((or workspaces flat-files)
         ;; 扁平文件先读：它们比分层之后写下的老，先登记才让「最新那条是当前」排得对。
         (let ((count (+ (if flat-files
                             (chat-store-load-flat-session-files flat-files)
                             0)
                         (if workspaces
                             (chat-store-load-workspace-directories workspaces)
                             0))))
           ;; 新布局存在但一条都没恢复（空/坏文件）时，别把旧单文件里的有效会话
           ;; 一起丢掉；只有真的恢复出会话才不降级。
           (if (plusp count)
               count
               (if (probe-file (chat-store-pathname))
                   (chat-store-load-legacy-file)
                   0))))
        ((probe-file (chat-store-pathname))
         (chat-store-load-legacy-file))
        (t nil)))))
