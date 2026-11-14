;;; 自动保存：把改过的纯文本文件缓冲区定期写到缓存目录，崩溃后可恢复。
;;;
;;; 默认 `$XDG_CACHE_HOME/eikonal/autosave/`（`~/.cache/eikonal/autosave/`），
;;; 可用 `EIKONAL_AUTOSAVE_DIR` 覆盖；刻意不写 `~/.eikonal.d/`——那里常是同步盘。
;;;
;;; 只做 :TEXT 文件（对象页面 .eikon 的 codec 不在这里复制一套）；无文件、只读、未修改
;;; 的缓冲区跳过。文件格式是三行头 + 原文：
;;;
;;;   ;;; eikonal-autosave v1
;;;   ;;; path: /abs/file
;;;   ;;; saved-at: 1760000000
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

(defparameter +autosave-max-characters+ 2000000
  "超过这个字符数的缓冲区不自动保存：每 30 秒复制一份两百万字的串不划算。")

(defparameter +autosave-directory-name+ "autosave"
  "状态目录下的子目录名。")

(defparameter +autosave-header+ ";;; eikonal-autosave v1"
  "快照文件第一行；读的时候必须一字不差。")

(defparameter +autosave-path-prefix+ ";;; path: ")
(defparameter +autosave-time-prefix+ ";;; saved-at: ")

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
  (let ((hash 2166136261))
    (loop for character across string
          do (setf hash (ldb (byte 32 0)
                             (* (logxor hash (char-code character))
                                16777619))))
    hash))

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

(defun autosave-write-buffer (buffer path)
  "把 BUFFER 的纯文本正文原子地写到 PATH 的快照文件；返回快照路径。"
  (let ((text (base:buffer-text buffer))
        (file (autosave-file-for-path path)))
    (when (> (length text) +autosave-max-characters+)
      (error "缓冲区太大（~d 字符），不自动保存。" (length text)))
    (ensure-directories-exist file)
    (ignore-errors (sb-posix:chmod (namestring (autosave-directory)) #o700))
    (base::call-with-atomic-output-file
     file
     (lambda (out)
       (format out "~a~%~a~a~%~a~d~%"
               +autosave-header+
               +autosave-path-prefix+ (namestring path)
               +autosave-time-prefix+ (get-universal-time))
       (write-string text out))
     :external-format :utf-8)
    (ignore-errors (sb-posix:chmod (namestring file) #o600))
    (setf (gethash (namestring path) *autosave-revisions*)
          (eikonal.document:document-revision buffer))
    file))

(defun %autosave-header-value (line prefix file)
  (unless (and line
               (>= (length line) (length prefix))
               (string= prefix line :end2 (length prefix)))
    (error "自动保存文件格式不认识：~a" file))
  (subseq line (length prefix)))

(defun autosave-read-file (file)
  "读一个快照，返回 (:file :path :saved-at :text)。"
  (with-open-file (in file :direction :input :external-format :utf-8)
    (let ((header (read-line in nil nil))
          (path-line (read-line in nil nil))
          (time-line (read-line in nil nil)))
      (unless (and header (string= header +autosave-header+))
        (error "不是 eikonal 自动保存文件：~a" file))
      (list :file file
            :path (%autosave-header-value path-line +autosave-path-prefix+ file)
            :saved-at (parse-integer
                       (%autosave-header-value time-line +autosave-time-prefix+ file))
            :text (with-output-to-string (out)
                    (loop for character = (read-char in nil nil)
                          while character
                          do (write-char character out)))))))

(defun autosave-files ()
  (ignore-errors
    (sort (directory (merge-pathnames "*.autosave" (autosave-directory)))
          #'string< :key #'namestring)))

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
                       (ignore-errors (delete-file file))
                       nil))))
        (when entry
          (push entry entries))))))

(defun autosave-buffer (buffer)
  "给一个缓冲区拍快照；不适用的缓冲区返 NIL。"
  (let ((path (ignore-errors (buffer-file buffer))))
    (when (and path
               (eq (or (base:buffer-file-format buffer) :text) :text)
               (not (base:buffer-read-only-p buffer))
               (base:buffer-modified-p buffer)
               (/= (eikonal.document:document-revision buffer)
                   (gethash (namestring path) *autosave-revisions* 0)))
      (handler-case
          (progn
            (autosave-write-buffer buffer path)
            (remhash (namestring path) *autosave-reported-errors*)
            t)
        (error (condition)
          (unless (gethash (namestring path) *autosave-reported-errors*)
            (setf (gethash (namestring path) *autosave-reported-errors*) t)
            (ignore-errors
             (mini:display-message "自动保存 ~a 失败：~a"
                                   (namestring path) condition)))
          nil)))))

(defun autosave-now (frame)
  "给 FRAME 里所有该保存的缓冲区拍一次快照；返回拍成功的个数。"
  (let ((count 0))
    (dolist (buffer (ignore-errors (frame:buffers frame)) count)
      (when (autosave-buffer buffer)
        (incf count)))))

(defun autosave-forget-saved-buffer (buffer path)
  "原文件已经保存：删掉它的快照，并清掉 revision 记录。"
  (declare (ignore buffer))
  (when path
    (ignore-errors (delete-file (autosave-file-for-path path)))
    (remhash (namestring path) *autosave-revisions*)
    (remhash (namestring path) *autosave-reported-errors*)))

(base:add-hook 'base:after-save-hook #'autosave-forget-saved-buffer)

(defun autosave-entry-buffer (entry frame)
  "把快照 ENTRY 装成一个新缓冲区：正文是快照内容，文件路径仍是原文件。

名字加 [autosave] 后缀，避免和原缓冲区重名；保存才写回原文件，恢复本身不动盘。
"
  (let* ((path (pathname (getf entry :path)))
         ;; 快照只拍 :text 文件缓冲区；恢复也建 document 存储。
         (buffer (base:make-text-buffer-from-string "")))
    (setf (eikonal.esclados.utils:name buffer)
          (unique-buffer-name
           frame
           (format nil "~a [autosave]"
                   (or (file-namestring path) "buffer")))
          (buffer-filepath buffer) path
          (base:buffer-file-format buffer) :text)
    (eikonal.editor.base::call-with-buffer-read-edits
     buffer
     (lambda ()
       (eikonal.text.editing:insert-items
        (eikonal.text.editing:point buffer) (getf entry :text))))
    buffer))

(eikonal.editor.base:define-user-command (recover-autosave
                                          :name "Recover autosave"
                                          :command-table global-table)
    ()
  "把状态目录里的自动保存全部恢复成 [autosave] 缓冲区；保存才写回原文件。"
  (let* ((frame eikonal.clim:*application-frame*)
         (entries (autosave-entries)))
    (if (null entries)
        (mini:display-message "没有可恢复的自动保存")
        (progn
          (dolist (entry entries)
            (show-buffer (autosave-entry-buffer entry frame) frame))
          (mini:display-message "恢复了 ~d 个自动保存（名字带 [autosave]）"
                                (length entries))))))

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
      (ignore-errors
       (eikonal.clim.extensions:schedule-event
        (eikonal.clim:frame-top-level-sheet frame)
        (make-instance 'autosave-tick-event
                       :sheet (eikonal.clim:frame-top-level-sheet frame))
        +autosave-interval-seconds+)))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event autosave-tick-event))
  (declare (ignore event))
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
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
    ;; 启动时只是数一下；损坏的快照等 M-X RECOVER-AUTOSAVE 再处理（那里有 :discard）。
    (let ((entries (ignore-errors (autosave-entries))))
      (when entries
        (ignore-errors
         (mini:display-message "~d 个自动保存；M-x recover-autosave 恢复"
                               (length entries)))))
    (autosave-schedule frame)))

(defmethod eikonal.clim:disable-frame :after ((frame eikonal))
  (let ((state (gethash frame *autosave-frames*)))
    (when state
      (setf (getf state :active) nil)
      (setf (gethash frame *autosave-frames*) state))))
