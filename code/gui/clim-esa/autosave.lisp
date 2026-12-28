;;; 自动保存：把改过的文件缓冲区定期写到缓存目录，崩溃后可恢复。
;;;
;;; 默认 `$XDG_CACHE_HOME/eikonal/autosave/`（`~/.cache/eikonal/autosave/`），
;;; 可用 `EIKONAL_AUTOSAVE_DIR` 覆盖；刻意不写 `~/.eikonal.d/`——那里常是同步盘。
;;;
;;; `:text` 缓冲区存 `BUFFER-TEXT`；`:document` 缓冲区（`.md` 树文档、`.eikon` 页面）
;;; 走 `MODE-SERIALIZE-DOCUMENT`，保住 raw span / 对象。无文件、只读、未修改的缓冲区跳过。
;;; 文件格式是五行头 + 原文（v2 四行、v1 三行仍可读）：
;;;
;;;   ;;; eikonal-autosave v3
;;;   ;;; path: /abs/file
;;;   ;;; format: :document
;;;   ;;; saved-at: 1760000000
;;;   ;;; file-write-time: 1759999999
;;;   <原文>
;;;
;;; 时钟用 CLIM 的 SCHEDULE-EVENT（和 AI 状态栏同一个模式）：在 frame 线程上跑，
;;; 不和编辑争缓冲区，也不额外起线程。启动时只提示条数，恢复是显式命令
;;; `M-x recover-autosave`；原文件保存成功时由 AFTER-SAVE-HOOK 删掉对应快照。
;;;
;;; 审计/离屏 frame 不启用：只有 EIKONAL_RUN=1（run.sh 开窗）才挂定时器，
;;; `*autosave-enabled*` 给测试显式打开用。
(cl:in-package #:eikonal.editor.base)

(defparameter +autosave-interval-seconds+ 30
  "每隔多少秒把改过的文件缓冲区快照一次。")

(defparameter +autosave-max-characters+ 24000000
  "超过这个字符数的缓冲区不自动保存。

2026-11-26（EL1 P2）：从 1600 万提到 2400 万，20MB 的 `.eikon` 页面能拍快照
（5MB 出口之后；20MB 文本仍会有一份同尺寸序列化字符串）。
代价是快照时会有一份同尺寸的序列化字符串（SBCL 下一份 5MB 串约 5–10ms + 5MB 堆），
真正的流式快照（按块写、不再造整串）在 EL1 P2 的「流式保存」里做。")

(defparameter +autosave-directory-name+ "autosave"
  "状态目录下的子目录名。")

(defparameter +autosave-header+ ";;; eikonal-autosave v3"
  "快照文件第一行；读的时候必须一字不差。")

(defparameter +autosave-header-v2+ ";;; eikonal-autosave v2"
  "v2 快照头：有 format 行，没有 file-write-time 行。")

(defparameter +autosave-header-v1+ ";;; eikonal-autosave v1"
  "旧快照头：没有 format 行，按 :text 读。")

(defparameter +autosave-path-prefix+ ";;; path: ")
(defparameter +autosave-format-prefix+ ";;; format: ")
(defparameter +autosave-time-prefix+ ";;; saved-at: ")
(defparameter +autosave-file-time-prefix+ ";;; file-write-time: "
  "快照时缓冲区记的「盘上那份」写盘时间；恢复后第一次保存拿它比外部改动。")

(defvar *autosave-enabled* nil
  "T 时即使没有 EIKONAL_RUN=1 也启用；审计用。")

(defvar *autosave-frames* (make-hash-table :test #'eq)
  "frame -> (:active BOOLEAN :scheduled BOOLEAN)。")

(defvar *autosave-revisions* (make-hash-table :test #'equal)
  "文件路径 -> 上次快照时的 document revision；没变就不重写。")

(defvar *autosave-reported-errors* (make-hash-table :test #'equal)
  "每个路径只报一次写失败，免得每 30 秒刷一条迷你缓冲。")

(defun autosave-active-p ()
  "默认只在开窗（EIKONAL_RUN=1）时启用；EIKONAL_AUTOSAVE=0 无条件关掉。"
  (and (not (equal "0" (uiop:getenv "EIKONAL_AUTOSAVE")))
       (or *autosave-enabled*
           (equal "1" (uiop:getenv "EIKONAL_RUN")))))

(defun autosave-root-directory ()
  "自动保存放哪儿：`EIKONAL_AUTOSAVE_DIR` 优先，否则 `$XDG_CACHE_HOME/eikonal/`，
再否则 `~/.cache/eikonal/`。

**不放 `~/.eikonal.d/`**：那里常被软链到同步盘（本机就是 Nutstore），每 30 秒
改一个草稿会把云同步也带着跑；草稿是缓存，不是要长期保存的状态。"
  (or (let ((env (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
        (and env (plusp (length env))
             (uiop:ensure-directory-pathname env)))
      (let ((cache (uiop:getenv "XDG_CACHE_HOME")))
        (merge-pathnames
         "eikonal/"
         (if (and cache (plusp (length cache)))
             (uiop:ensure-directory-pathname cache)
             (merge-pathnames ".cache/" (user-homedir-pathname)))))))

(defun autosave-directory ()
  "自动保存目录（`<root>/autosave/`）；返回值带尾斜杠。"
  (merge-pathnames
   (make-pathname :directory (list :relative +autosave-directory-name+))
   (autosave-root-directory)))

(defun autosave-path-hash (string)
  "32 位 FNV-1a：跨进程稳定，不能换成 SXHASH（换 image 就可能对不上旧快照）。"
  (eikonal.util:fnv1a-32 string))

(defun autosave-safe-name (path)
  "文件名里可用的短名字；真正的路径在文件头的 PATH 行里。"
  (let ((name (or (pathname-name path) "buffer"))
        (out (make-string-output-stream)))
    (loop for character across name
          for index below 24
          do (write-char (if (or (alphanumericp character)
                                 (member character '(#\- #\_ #\.)))
                             character
                             #\_)
                         out))
    (get-output-stream-string out)))

(defun autosave-file-for-path (path)
  "PATH 对应的快照文件。路径哈希 + 短名字，避免目录分隔符进文件名。"
  (merge-pathnames
   (format nil "~a-~8,'0x.autosave"
           (autosave-safe-name path)
           (autosave-path-hash (namestring path)))
   (autosave-directory)))

(defun autosave-write-snapshot (text format path revision &key write-time)
  "把源文本 TEXT 原子地写成 PATH 的快照；FORMAT 是 :TEXT 或 :DOCUMENT。

WRITE-TIME 是缓冲区记的「盘上那份」写盘时间（BUFFER-FILE-WRITE-TIME）。
恢复 :TEXT 快照时用它当外部改动基准：只记 saved-at 会把「打开文件后、拍快照前」
的外部改动藏掉。不知道就写 0，读回时退回 saved-at。
"
  (let ((file (autosave-file-for-path path)))
    (when (> (length text) +autosave-max-characters+)
      (error "缓冲区太大（~d 字符），不自动保存。" (length text)))
    (ensure-directories-exist file)
    (with-noted-errors () (sb-posix:chmod (namestring (autosave-directory)) #o700))
    (base::call-with-atomic-output-file
     file
     (lambda (out)
       (format out "~a~%~a~a~%~a~a~%~a~d~%~a~a~%"
               +autosave-header+
               +autosave-path-prefix+ (namestring path)
               +autosave-format-prefix+ format
               +autosave-time-prefix+ (get-universal-time)
               +autosave-file-time-prefix+ (or write-time 0))
       (write-string text out))
     :external-format :utf-8 :mode #o600)
    (with-noted-errors () (sb-posix:chmod (namestring file) #o600))
    (setf (gethash (namestring path) *autosave-revisions*) revision)
    file))

(defun autosave-write-buffer (buffer path)
  "把 BUFFER 的源文本原子地写到 PATH 的快照文件；返回快照路径。"
  (autosave-write-snapshot
   (if (eq (or (base:buffer-file-format buffer) :text) :document)
       (base:mode-serialize-document (base:buffer-mode buffer)
                                     (base:document-of-buffer buffer)
                                     :path (buffer-file buffer))
       (base:buffer-text buffer))
   (or (base:buffer-file-format buffer) :text)
   path
   (doc:document-revision buffer)
   :write-time (buffer-file-write-time buffer)))

(defun %autosave-header-value (line prefix file)
  (unless (and line
               (>= (length line) (length prefix))
               (string= prefix line :end2 (length prefix)))
    (error "自动保存文件格式不认识：~a" file))
  (subseq line (length prefix)))

(defun autosave-read-file (file)
  "读一个快照，返回 (:file :path :format :saved-at :write-time :text)。"
  (with-open-file (in file :direction :input :external-format :utf-8)
    (let* ((header (read-line in nil nil))
           (path-line (read-line in nil nil))
           (v3-p (and header (string= header +autosave-header+)))
           (v2-p (and header (string= header +autosave-header-v2+)))
           (v1-p (and header (string= header +autosave-header-v1+)))
           (format-line (and (or v2-p v3-p) (read-line in nil nil)))
           (time-line (read-line in nil nil))
           (file-time-line (and v3-p (read-line in nil nil))))
      (unless (or v3-p v2-p v1-p)
        (error "不是 eikonal 自动保存文件：~a" file))
      (list :file file
            :path (%autosave-header-value path-line +autosave-path-prefix+ file)
            :format (if (or v2-p v3-p)
                        (let ((value (string-trim '(#\Space #\Tab)
                                                  (%autosave-header-value
                                                   format-line +autosave-format-prefix+ file))))
                          (or (find-symbol (string-upcase value) :keyword)
                              (error "自动保存的 format 不认识：~a" value)))
                        :text)
            :saved-at (parse-integer
                       (%autosave-header-value time-line +autosave-time-prefix+ file))
            :write-time (and file-time-line
                             (parse-integer
                              (%autosave-header-value
                               file-time-line +autosave-file-time-prefix+ file)))
            :text (with-output-to-string (out)
                    (loop for character = (read-char in nil nil)
                          while character
                          do (write-char character out)))))))

(defun autosave-files ()
  (with-noted-errors ()
    (sort (directory (merge-pathnames "*.autosave" (autosave-directory)))
          #'string< :key #'namestring)))

(defun autosave-pending-count ()
  "启动提示用：只数目录里的快照，不打开它们（D9）。

首帧以前在 `AUTOSAVE-ENABLE` 里直接调 `AUTOSAVE-ENTRIES`，把每一份快照（可达
24MB）连同正文整份读出来，只为显示「N 个自动保存」。现在只做一次目录列举；
内容由 `M-x recover-autosave` 按需读（损坏快照也在那时才处理）。"
  (length (with-noted-errors () (autosave-files))))

(defun autosave-entries ()
  "当前可恢复的快照，按文件名排序。

**不按原文件的写盘时间丢弃快照**：原文件可能被外部程序改过，而缓冲区里还有更新的
未保存改动；那时快照是唯一一份。快照只在「我们自己的保存成功」时由
AUTOSAVE-FORGET-SAVED-BUFFER 删。"
  (let ((entries '()))
    (dolist (file (autosave-files) (nreverse entries))
      ;; 损坏的快照不该让整条恢复命令失败：失败点上给 `:discard`（删掉这一份），
      ;; 人/agent 选它之后循环继续读下一份。没有恢复项时错误照常往上走。
      (let ((entry (restart-case (autosave-read-file file)
                     (:discard ()
                       :report "删除损坏的自动保存"
                       (with-noted-errors ()
                         (uiop:delete-file-if-exists file))
                       nil))))
        (when entry
          (push entry entries))))))

(defun autosave-buffer (buffer)
  "给一个缓冲区拍快照；不适用的缓冲区返 NIL。"
  (let ((path (with-noted-errors () (buffer-file buffer))))
    (when (and path
               (member (or (base:buffer-file-format buffer) :text)
                       '(:text :document) :test #'eq)
               (not (base:buffer-read-only-p buffer))
               (base:buffer-modified-p buffer)
               (/= (doc:document-revision buffer)
                   (gethash (namestring path) *autosave-revisions* 0)))
      (handler-case
          (progn
            (autosave-write-buffer buffer path)
            (remhash (namestring path) *autosave-reported-errors*)
            t)
        (error (condition)
          (unless (gethash (namestring path) *autosave-reported-errors*)
            (setf (gethash (namestring path) *autosave-reported-errors*) t)
            (with-noted-errors ()
              (base:present-user-error
               :autosave
               :detail (format nil "~a：~a" (namestring path) condition)))
          nil))))))

(defun autosave-session (session)
  "给一个 tree document session 拍快照；不是带文件的可编辑 tree 就返 NIL。"
  (let* ((document (with-noted-errors ()
                        (base:session-document session)))
         ;; 路径问 session 的身份入口（BASE:SESSION-PATHNAME），不再直接
         ;; 读 TREE-DOCUMENT-PATH：快照只给 tree 文档拍，但「这一页是哪个
         ;; 文件」只有一个出处。
         (path (and (base:document-saveable-p document)
                    (not (typep document 'base:buffer))
                    (with-noted-errors ()
                      (base:session-pathname session)))))
    (when (and path
               (not (with-noted-errors ()
                   (base:session-read-only-p session)))
               (base:document-modified-p document)
               (/= (doc:document-revision document)
                   (gethash (namestring path) *autosave-revisions* 0)))
      (handler-case
          (progn
            (autosave-write-snapshot
             (base:mode-serialize-document (base:session-mode session)
                                           document :path path)
             :document path
             (doc:document-revision document))
            (remhash (namestring path) *autosave-reported-errors*)
            t)
        (error (condition)
          (unless (gethash (namestring path) *autosave-reported-errors*)
            (setf (gethash (namestring path) *autosave-reported-errors*) t)
            (with-noted-errors ()
              (base:present-user-error
               :autosave
               :detail (format nil "~a：~a" (namestring path) condition)))
          nil))))))

(defun autosave-tab (tab)
  "给一张标签的 tree/builder 页面拍快照；buffer 标签走 AUTOSAVE-BUFFER。
后台标签没有活 session，也必须能被下一次定时拍下——否则未保存的 tree 页一关显示
就只剩盘上旧内容。只读/无文件/未修改的照 AUTOSAVE-SESSION 的门跳过。"
  (let* ((document (tab-page tab))
         (path (and (not (typep document 'base:buffer))
                    (base:document-saveable-p document)
                    (tab-page-path tab))))
    (when (and path
               (not (tab-read-only-p tab))
               (base:document-modified-p document)
               (/= (doc:document-revision document)
                   (gethash (namestring path) *autosave-revisions* 0)))
      (handler-case
          (progn
            (autosave-write-snapshot
             (base:mode-serialize-document (tab-page-mode tab)
                                           document :path path)
             :document path
             (doc:document-revision document))
            (remhash (namestring path) *autosave-reported-errors*)
            t)
        (error (condition)
          (unless (gethash (namestring path) *autosave-reported-errors*)
            (setf (gethash (namestring path) *autosave-reported-errors*) t)
            (with-noted-errors ()
              (base:present-user-error
               :autosave
               :detail (format nil "~a：~a" (namestring path) condition)))
          nil))))))

(defun autosave-now (frame)
  "给 FRAME 里所有该保存的缓冲区、主 surface 与独立 document-editor 的 tree session
拍一次快照。"
  (let ((count 0)
        (sessions '())
        (tab-documents (make-hash-table :test #'eq)))
    (dolist (buffer (with-noted-errors () (eikonal.clim.esa.frame:buffers frame)) count)
      (when (autosave-buffer buffer)
        (incf count)))
    ;; TB1：后台标签不在任何可见窗格里，仍要有快照。tree/builder 页按标签持有的
    ;; 页面模板落盘；buffer 标签已经在 FRAME:BUFFERS 的 buffer 投影里拍过。
    (when (typep frame 'eikonal)
      (dolist (tab (frame-tabs frame))
        (setf (gethash (tab-page tab) tab-documents) t)
        (when (and (not (typep (tab-page tab) 'base:buffer))
                   (autosave-tab tab))
          (incf count))))
    (if (typep frame 'document-editor)
        (push (with-noted-errors ()
                (document-editor-session frame))
              sessions)
        (push (with-noted-errors ()
                (frame-main-surface-session frame))
              sessions))
    (unless (typep frame 'document-editor)
      (dolist (pane (with-noted-errors ()
                      (frame-main-surface-extra-panes frame)))
        (push (with-noted-errors ()
                (eikonal.editor.surface:document-surface-session pane))
              sessions)))
    ;; 独立 tree frame（open-tree-document-path）是 document-editor，不在
    ;; FRAME:BUFFERS 里；主 frame 的定时器顺带扫一遍，避免这些页面没有快照。
    (dolist (other (with-noted-errors ()
                     (eikonal.clim:frame-manager-frames
                      (eikonal.clim:frame-manager frame))))
      (when (typep other 'document-editor)
        (push (with-noted-errors ()
                (document-editor-session other))
              sessions)))
    (dolist (session (remove-duplicates (remove nil sessions) :test #'eq)
             count)
      ;; 已经在标签表里的页面由上一步拍过；只给不在标签里的临时/独立 session 兜底，
      ;; 避免同一份未保存内容同拍写两次。
      (when (and (not (gethash (base:session-document session) tab-documents))
                 (autosave-session session))
        (incf count)))))

(defun autosave-forget-saved-buffer (buffer path)
  "原文件已经保存：删掉它的快照，并清掉 revision 记录。"
  (declare (ignore buffer))
  (when path
    ;; 快照可能根本没拍过（刚打开就保存）或已被前一次保存删掉；删不存在的
    ;; 快照不是错误，也不该在终端刷「Could not delete the file」。
    (with-noted-errors ()
      (uiop:delete-file-if-exists (autosave-file-for-path path)))
    (remhash (namestring path) *autosave-revisions*)
    (remhash (namestring path) *autosave-reported-errors*)))

(base:add-hook 'base:after-save-hook #'autosave-forget-saved-buffer)

(defun autosave-recovered-sidecar-path (entry)
  "恢复 :document 快照时落的 sidecar 路径（保留原后缀，好让 codec/mode 重新选对）。"
  (let* ((original (pathname (getf entry :path)))
         (type (or (pathname-type original) "txt")))
    (merge-pathnames
     (format nil "~a-~8,'0x-~d.~a"
             (autosave-safe-name original)
             (autosave-path-hash (namestring original))
             (getf entry :saved-at)
             type)
     (merge-pathnames "recovered/" (autosave-directory)))))

(defun autosave-write-recovered-sidecar (entry)
  "把 :document 快照源文本原子地写成 sidecar；返回路径。"
  (let ((sidecar (autosave-recovered-sidecar-path entry)))
    (ensure-directories-exist sidecar)
    (base::call-with-atomic-output-file
     sidecar
     (lambda (out) (write-string (getf entry :text) out))
     :external-format :utf-8 :mode #o600)
    sidecar))

(defun autosave-document-entry (entry)
  "把 :document 快照写成 sidecar，再按正常 tree 打开路径重建并打开。

不直接覆盖原文件：先落到 `autosave/recovered/`，用户确认后再 C-x C-w。这样不在
这里手工拼 session/mode，也不会把损坏的快照写回正文；打开成功才删快照。
"
  (let ((sidecar (autosave-write-recovered-sidecar entry))
        (original (pathname (getf entry :path))))
    (let ((object (open-tree-document-path sidecar)))
      (unless object
        (error "打不开恢复出来的页面：~a" sidecar))
      (with-noted-errors ()
        (uiop:delete-file-if-exists (getf entry :file)))
      (remhash (namestring original) *autosave-revisions*)
      (display-message "恢复为 ~a（原文件未动）" (namestring sidecar))
      object)))

(defun autosave-text-entry-buffer (entry frame)
  "把 :text 快照装成普通文本缓冲区（原行为）。"
  (let* ((path (pathname (getf entry :path)))
         (write-time (getf entry :write-time))
         (known (if (and write-time (plusp write-time))
                    write-time
                    (getf entry :saved-at)))
         (buffer (base:make-text-buffer-from-string "")))
    (setf (eikonal.clim.esa.utils:name buffer)
          (unique-buffer-name
           frame
           (format nil "~a [autosave]"
                   (or (file-namestring path) "buffer")))
          (buffer-filepath buffer) path
          (base:buffer-file-format buffer) :text
          ;; 盘上那份的基准取**快照时缓冲区记的原文件写盘时间**：快照内容来自
          ;; 那次读入/保存，外部改动若发生在打开之后、快照之前，saved-at 比它晚，
          ;; 拿 saved-at 当基准会把这段改动藏掉（旧快照没有 write-time 才退回
          ;; saved-at）。
          (buffer-file-write-time buffer) known
          (buffer-file-saved-p buffer) t)
    (call-with-buffer-read-edits
     buffer
     (lambda ()
       (eikonal.text.editing:insert-items
        (eikonal.text.editing:point buffer) (getf entry :text))))
    buffer))

(defun autosave-restore-drill (&key (characters 24000000))
  "Create a synthetic snapshot of CHARACTERS, time the write and the read, delete it.

This is the crash-only drill (F6) without a frame: it exercises the real
AUTOSAVE-WRITE-SNAPSHOT / AUTOSAVE-READ-FILE path at the 24MB bound, reports
milliseconds, and leaves no snapshot behind.  A quarter's drill can run it from
M-x or headless (dev/probes/check-restore-drill.lisp)."
  (let* ((path (merge-pathnames "eikonal-autosave-drill.txt"
                                (uiop:temporary-directory)))
         (snapshot (autosave-file-for-path path))
         (text (make-string characters :initial-element #\x)))
    (unwind-protect
         (let ((write-start (get-internal-real-time)))
           (autosave-write-snapshot text :text path 0)
           (let* ((write-ms (round (* 1000 (/ (- (get-internal-real-time)
                                                 write-start)
                                              internal-time-units-per-second))))
                  (read-start (get-internal-real-time))
                  (entry (autosave-read-file snapshot))
                  (read-ms (round (* 1000 (/ (- (get-internal-real-time)
                                                read-start)
                                             internal-time-units-per-second)))))
             (list :characters characters
                   :write-ms write-ms
                   :read-ms read-ms
                   :restored-characters (length (getf entry :text))
                   :snapshot (namestring snapshot))))
      ; swallow-ok: autosave restore drill 后删除快照的清理路径
      (ignore-errors (delete-file snapshot))
      (remhash (namestring path) *autosave-revisions*))))

(eikonal.editor.base:define-user-command (autosave-drill
                                          :name "Autosave restore drill"
                                          :command-table global-table
                                          :safety :read
                                          :approval :never
                                          :undo-group nil
                                          :agent-callable :no)
    ()
  "Crash-only drill (F6): write a 24MB synthetic autosave snapshot, read it back
through the real restore path, report write/read milliseconds, delete it."
  (let ((result (autosave-restore-drill)))
    (display-message "自动保存恢复 drill：写 ~dms / 读 ~dms（~d 字符，已删除快照）"
                     (getf result :write-ms)
                     (getf result :read-ms)
                     (getf result :restored-characters))))

(eikonal.editor.base:define-user-command (recover-autosave
                                          :name "Recover autosave"
                                          :command-table global-table)
    ()
  "恢复状态目录里的自动保存：text 装成 [autosave] 缓冲区；页面写 sidecar 后打开。"
  (let* ((frame eikonal.clim:*application-frame*)
         (entries (autosave-entries)))
    (if (null entries)
        (display-message "没有可恢复的自动保存")
        (let ((recovered 0))
          (dolist (entry entries)
            (handler-case
                (if (eq (or (getf entry :format) :text) :document)
                    (progn (autosave-document-entry entry) (incf recovered))
                    (progn (show-buffer (autosave-text-entry-buffer entry frame) frame)
                           (incf recovered)))
              (error (condition)
                (display-message "恢复 ~a 失败：~a"
                                      (getf entry :path) condition))))
          (display-message "恢复了 ~d/~d 个自动保存（[autosave]；页面在独立窗口）"
                                recovered (length entries))))))

;;; ---------------------------------------------------------------------------
;;; 定时器：CLIM 的 SCHEDULE-EVENT，在 frame 线程上跑
;;; ---------------------------------------------------------------------------

(defclass autosave-tick-event (eikonal.clim:timer-event)
  ())

(defun autosave-schedule (frame)
  "给 FRAME 排下一次快照；已经有排队的那一颗就不重复排。"
  (let ((state (gethash frame *autosave-frames*)))
    (when (and state (not (getf state :scheduled)))
      (setf (getf state :scheduled) t)
      (setf (gethash frame *autosave-frames*) state)
      (with-noted-errors ()
       (eikonal.clim.extensions:schedule-event
        (eikonal.clim:frame-top-level-sheet frame)
        (make-instance 'autosave-tick-event
                       :sheet (eikonal.clim:frame-top-level-sheet frame))
        +autosave-interval-seconds+)))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event autosave-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (let ((state (gethash frame *autosave-frames*)))
        (when state
          (setf (getf state :scheduled) nil)
          (setf (gethash frame *autosave-frames*) state)
          (when (getf state :active)
            (autosave-now frame)
            (autosave-schedule frame)))))))

(defun autosave-enable (frame)
  "FRAME 启用：登记、提示待恢复的条数、排第一拍。

由 BUFFER-SWITCH 的 ENABLE-FRAME 钩子统一调用：同一个特殊化上只能有一个
`:after` 方法，各模块各写一个会互相覆盖（这正是聊天面板启动时为 NIL 的原因）。"
  (when (autosave-active-p)
    (let ((state (or (gethash frame *autosave-frames*) '())))
      (setf (getf state :active) t)
      (setf (gethash frame *autosave-frames*) state))
    ;; 启动时只数文件名；不逐份读快照正文（D9）。损坏的快照等
    ;; M-X RECOVER-AUTOSAVE 再处理（那里有 :discard）。
    (let ((pending (autosave-pending-count)))
      (when (plusp pending)
        (with-noted-errors ()
          (display-message "~d 个自动保存；M-x recover-autosave 恢复" pending))))
    (autosave-schedule frame)))

(defmethod eikonal.clim:disable-frame :around ((frame t))
  "关窗前再拍一次，然后停掉 eikonal frame 的定时器。

特化在 T 上是为了同时覆盖 eikonal 与独立 document-editor frame；只对这两类做
快照，其他 frame 原样交给 next method。"
  (when (and (or (typep frame 'eikonal) (typep frame 'document-editor))
             (autosave-active-p))
    (with-noted-errors ()
      (autosave-now frame)))
  (when (typep frame 'eikonal)
    (let ((state (gethash frame *autosave-frames*)))
      (when state
        (setf (getf state :active) nil)
        (setf (gethash frame *autosave-frames*) state))))
  (call-next-method))
