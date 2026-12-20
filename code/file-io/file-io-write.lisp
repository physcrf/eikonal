;;; 写：页面形式写流、纯文本写流与原子替换文件。
;;; 页面形式见 FILE-IO-PAGE.LISP。
(cl:in-package #:eikonal.file-io)

;;; ---------------------------------------------------------------------------
;;; 流
;;; ---------------------------------------------------------------------------

(defparameter +document-read-only-header+ ";;; eikonal-read-only: t"
  "RETIRED standalone header line (PF1 前的老格式）；写端不再产它。
保留常量只为还有代码引用这个名字；新页面把 read-only 写进 `(preamble … :read-only t)`。")

(defun write-document-to-stream (buffer stream)
  "把 BUFFER 的正文写成一个 v1 页面（`.eikon`）：`(preamble …)` + `(document …)`。

导言的 `:requires` 由 ELEMENTS 推导（`COLLECT-PAGE-PROVIDERS`）；遇到未登记的
操作符在写盘时就报错，写入端不产生自己读不回来的页面。

PF1.4 起正文在页面命名空间里打印：登记过的操作符写短名（`math`），
非操作符的构造器仍写全名。

**只用于没有页面字段的缓冲区**：导言只写 `:version` / `:requires`，不写
`:fields`、`(definitions …)` 或 `(pagedata …)` 之外的页面元数据 —— 缓冲区没有
页头字段这个概念。带 `:title` / `:style` / definitions 的 `.eikon` 页面请走
`eikonal.eikon:eikon-document-save`（RF1.5）。"
  (let* ((elements (document-of-buffer buffer))
         (requires (eikonal.page:collect-page-providers elements))
         (*package* (eikonal.page:make-page-namespace requires))
         (payload-table (make-hash-table :test #'equal))
         (payloads '())
         (payload-counter 0)
         ;; 页面里的字符串要写成普通 "…"（readably 会印成 #A(...)）。
         (*print-readably* nil)
         (*print-pretty* t)
         (*print-case* :downcase)
         (*print-circle* t))
    (labels ((collect-payload (format bytes)
               (let* ((key (cons format (coerce bytes 'list)))
                      (entry (gethash key payload-table)))
                 (if entry
                     (list 'eikonal.page:data-ref (first entry))
                     (let ((entry (list (intern (format nil "PAYLOAD-~d"
                                                       (incf payload-counter))
                                                *package*)
                                        format bytes)))
                       (setf (gethash key payload-table) entry)
                       (push entry payloads)
                       (list 'eikonal.page:data-ref (first entry)))))))
      (let ((eikonal.page:*page-payload-collector* #'collect-payload))
        (eikonal.page:write-page-preamble
         stream :requires requires :read-only-p (buffer-read-only-p buffer))
        (format stream ";; eikonal 文档（.eikon v1）：一个页面。~%")
        (format stream ";; 载入时只有登记过的构造器会运行；跑不了的形式变成占位对象。~%")
        (eikonal.page:write-page-form (document-form elements) stream)
        (terpri stream)))
    (eikonal.page:write-page-pagedata stream (nreverse payloads))))

(defgeneric write-buffer-to-stream (buffer stream)
  (:documentation
   "把 BUFFER 的正文按**纯文本**写进 STREAM：一行行字符。

行里有不是字符的对象（公式、富文本、图片）就报错 —— 纯文本装不下它们，那种缓冲区该
存成 .eikon（后缀决定，见 DOCUMENT-FILE-P）。"))

(defmethod write-buffer-to-stream ((document doc:document) stream)
  "document 是存储时的纯文本写出；遇到非 text/line-break 节点按同一规则报错。"
  (loop for index below (doc:document-node-count document)
        for node = (doc:document-node-at document index)
        do (case (doc:node-kind node)
             (:text (write-string (doc:node-text node) stream))
             (:line-break (write-char #\Newline stream))
             (t (error "缓冲区里有不是字符的对象（~s），纯文本写不出来。存成 .eikon 吧。"
                       node)))))

;;; ---------------------------------------------------------------------------
;;; 原子写文件
;;; ---------------------------------------------------------------------------
;;;
;;; 保存 = 同目录临时文件 + rename：中途失败（编码错误、MAKE-LOAD-FORM 报错、磁盘满）
;;; 只删临时文件，旧文件一个字节不动。但临时文件是新造的，直接 rename 会**丢掉原文件的
;;; 权限位**（0600 的秘密文件存完变 0644），也会把符号链接替换成普通文件。这两件事都在
;;; 这里一次处理掉：
;;;
;;;   * 目标已存在 → 先解析 truename（PROBE-FILE 跟随符号链接），写**链接指向的那份**；
;;;   * 记下原 mode，临时文件关流之后 chmod 再 rename；
;;;   * owner/ACL/xattr 不处理（改 owner 需要权限；同用户保存时 owner 本来就不变）。

(defun call-with-atomic-output-file (path function &key (external-format :utf-8) mode)
  "Call FUNCTION with an output stream that atomically replaces PATH.

Writes a same-directory temporary file, then renames it over PATH.  When PATH
already exists its permission bits are copied onto the temporary file first, and
an existing symlink is resolved so the linked file (not the link) is replaced.
MODE overrides the permission bits (used by autosave for its 0600 snapshots).
On error the temporary file is deleted and the condition re-signalled; PATH is
untouched.  The failure point offers a `:retry` restart that rewrites from
scratch."
  (let* ((target (or (ignore-errors (probe-file path)) (pathname path))) ; swallow-ok: optional probe
         (directory (uiop:pathname-directory-pathname target))
         (temporary (merge-pathnames
                     (format nil ".~a.save-~d-~d.tmp"
                             (or (pathname-name target) "buffer")
                             (get-universal-time)
                             (random 1000000))
                     directory))
         (target-mode (or mode
                          (ignore-errors ; swallow-ok: best-effort permission copy
                            (logand #o7777
                                    (sb-posix:stat-mode
                                     (sb-posix:stat (namestring target))))))))
    (ensure-directories-exist temporary)
    (restart-case
        (handler-case
            (progn
              (with-open-file (out temporary :direction :output :if-exists :supersede
                                              :if-does-not-exist :create
                                              :external-format external-format)
                ;; 先收窄临时文件权限再写正文：目标 0600 时，临时文件在写入期间不能是
                ;; 0644（旧实现等关流后才 chmod，敏感内容有一段可读窗口）。
                (when target-mode
                  (handler-case (sb-posix:chmod (namestring temporary) target-mode) (error () nil)))
                (funcall function out))
              (when target-mode
                ;; 权限保留失败不能让保存悄悄改掉文件权限（0600 变 0644 是安全问题）。
                (handler-case (sb-posix:chmod (namestring temporary) target-mode)
                  (error (condition)
                    (format *error-output*
                            "~&保存 ~a 时保留权限 ~o 失败（按默认权限落盘）：~a~%"
                            target target-mode condition))))
              (uiop:rename-file-overwriting-target temporary target)
              target)
          (error (condition)
            (ignore-errors (delete-file temporary)) ; swallow-ok: cleanup
            (error condition)))
      (:retry ()
        :report "重试写盘"
        (call-with-atomic-output-file path function
                                      :external-format external-format
                                      :mode mode)))))

;;; ---------------------------------------------------------------------------
;;; 后端无关的保存（UD2）：buffer 一侧的方法
;;; ---------------------------------------------------------------------------
;;;
;;; 这一段原来长在界面层的 WRITE-BUFFER-TO-PATH 里；命令层为了同时保存 tree 与
;;; buffer 写了两支 TYPEP。语义（钩子、原子写、写盘时间、改动归零）与那里一样，
;;; 只是现在由 `DOCUMENT-SAVE` 统一分派。

(defun %write-buffer-document-to-stream (buffer path stream)
  "把 BUFFER 按 PATH 的后缀选定的格式写进 STREAM。编码失败在关流之前抛。"
  (if (eq (file-format-for-path path) :document)
      (write-document-to-stream buffer stream)
      (write-buffer-to-stream buffer stream)))

(defun %check-save-conflict (document path &key force)
  "Signal the right conflict condition before DOCUMENT writes PATH.

A path this buffer never saved but which already exists is SAVE-CONFLICT (a save
as over someone else's file); a path this buffer saved whose disk time moved is
BUFFER-STALE-ERROR (the file changed underneath us)."
  (let ((saved (buffer-file-write-time document))
        (disk (and (probe-file path) (file-write-date path))))
    (when (and (not force) disk)
      (cond ((null saved)
             (error 'eikonal.buffer:save-conflict
                    :path path :buffer document :disk-time disk))
            ((/= disk saved)
             (error 'eikonal.buffer:buffer-stale-error
                    :buffer document :file path :disk-time disk))))))

(defun call-with-save-restarts (document thunk)
  "Run THUNK (a save) with the two recovery restarts a save conflict offers.

`SAVE-ANYWAY' retries the save while ignoring the disk change (the buffer's
changes are kept and overwrite the file).  `RELOAD-FROM-DISK' answers
:RELOAD-FROM-DISK without touching the buffer: re-reading is the command layer's
action, because it owns the view/cursor that must survive the reload.
`:RETRY' reruns the save and `:ABORT' returns NIL without touching the disk;
the command boundary or the interactive restart chooser picks between them.
THUNK takes `&key force`; SAVE-ANYWAY passes `:force t` explicitly instead of
the old `*FORCE-SAVE*` dynamic special."
  (restart-case (funcall thunk :force nil)
    (save-anyway ()
      :report "忽略磁盘变化，仍然写入缓冲区内容"
      (funcall thunk :force t))
    (reload-from-disk ()
      :report "放弃缓冲区改动并从磁盘重新读取"
      :reload-from-disk)
    (:retry ()
      :report "重试保存"
      (funcall thunk :force nil))
    (:abort ()
      :report "放弃保存，保留磁盘版本"
      nil)))

(defmethod document-save ((document buffer) &optional path)
  ;; The restarts have to exist on the production path: a command that just calls
  ;; DOCUMENT-SAVE (no CALL-WITH-SAVE-RESTARTS wrapper) must still be able to
  ;; choose SAVE-ANYWAY / RELOAD-FROM-DISK at the command boundary.
  (call-with-save-restarts
   document
   (lambda (&key force)
     (let ((path (pathname (or path (buffer-filepath document)))))
       (unless path
         (error "这个缓冲区没有保存路径。"))
       (%check-save-conflict document path :force force)
       (run-hook-for-buffer before-save-hook document document path)
       (call-with-atomic-output-file
        path
        (lambda (out) (%write-buffer-document-to-stream document path out)))
       (setf (buffer-filepath document) path
             (buffer-file-write-time document) (file-write-date path)
             (buffer-file-saved-p document) t
             (buffer-file-format document) (file-format-for-path path))
       (note-buffer-saved document)
       (run-hook-for-buffer after-save-hook document document path)
       path))))
