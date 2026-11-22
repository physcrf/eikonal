;;; 写：页面形式写流、纯文本写流与原子替换文件。
;;; 页面形式见 FILE-IO-PAGE.LISP。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 流
;;; ---------------------------------------------------------------------------

(defparameter +document-read-only-header+ ";;; eikonal-read-only: t"
  "Optional .eikon header marking the file read-only when opened.")

(defun write-document-to-stream (buffer stream)
  "把 BUFFER 的正文写成一个页面形式（`.eikon`）：一个可运行的形式 + 一行说明。

`*PACKAGE*` 绑在 CL-USER 上，于是构造函数名统统带上包名（`eikonal.math:make-math-formula`）
—— 文件里写的就是真名字，一眼看得出它怎么造出来，读回来也不会落到别的包上。"
  (let ((*package* (find-package '#:cl-user))
        (*print-readably* t)
        (*print-pretty* t)
        (*print-case* :downcase)
        (*print-circle* t))
    (format stream ";;; eikonal-version: ~d~%" +document-format-version+)
    (when (buffer-read-only-p buffer)
      (format stream "~a~%" +document-read-only-header+))
    (format stream ";;; eikonal 文档（.eikon）：一个页面。~%")
    (format stream ";;; 载入它就是跑它 —— (load \"…\") 或 load-document-from-stream ~
                    拿到 (eikonal.base:document …) 那个对象。~%")
    (write (document-form (document-of-buffer buffer)) :stream stream)
    (terpri stream)))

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
untouched."
  (let* ((target (or (ignore-errors (probe-file path)) (pathname path)))
         (directory (uiop:pathname-directory-pathname target))
         (temporary (merge-pathnames
                     (format nil ".~a.save-~d-~d.tmp"
                             (or (pathname-name target) "buffer")
                             (get-universal-time)
                             (random 1000000))
                     directory))
         (target-mode (or mode
                          (ignore-errors
                            (logand #o7777
                                    (sb-posix:stat-mode
                                     (sb-posix:stat (namestring target))))))))
    (ensure-directories-exist temporary)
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
        (ignore-errors (delete-file temporary))
        (error condition)))))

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

(defmethod document-save ((document buffer) &optional path)
  (let ((path (pathname (or path (buffer-filepath document)))))
    (unless path
      (error "这个缓冲区没有保存路径。"))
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
    path))
