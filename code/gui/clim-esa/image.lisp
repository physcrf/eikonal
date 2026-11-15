;;; IMAGE.LISP --- core metadata and image-status (RP1 A3).
;;;
;;; The dumped core is a cache, not the truth.  MAKE-CORE writes a metadata
;;; plist next to the core; IMAGE-STATUS compares that hash with the current
;;; worktree so an agent can tell whether the image it is about to evaluate in
;;; matches the source tree.
(cl:in-package #:eikonal.editor.base)

(defun %image-root ()
  (or (base:with-optional-value (platform-eikonal-root))
      (error "Cannot locate the eikonal checkout.")))

(defun %image-core-path ()
  (merge-pathnames "eikonal.core"
                   (merge-pathnames "_eikonal-fasl/" (%image-root))))

(defun %image-meta-path ()
  (merge-pathnames "eikonal.core.meta"
                   (merge-pathnames "_eikonal-fasl/" (%image-root))))

(defun %image-git (args &key (input nil))
  (handler-case
      (string-trim '(#\Space #\Tab #\Newline #\Return)
                   (uiop:run-program (cons "git" args)
                                     :directory (%image-root)
                                     :input input
                                     :output :string
                                     :error-output :string
                                     :ignore-error-status t))
    (error () "")))

(defun %image-sha256 (text)
  (string-trim '(#\Space #\Tab #\Newline #\Return)
               (uiop:run-program (list "sha256sum")
                                 :input (make-string-input-stream text)
                                 :output :string
                                 :ignore-error-status t)))

(defun %image-untracked-source-text ()
  "未跟踪的 .lisp/.asd 文件内容（带路径），给 core 新鲜度哈希用。

旧实现只把未跟踪文件的**名字**算进去：新建一个未跟踪的 `.lisp` 后改内容，默认
`--core` 仍认为 core 是新的。这里只读源码后缀，不把日志/图片等大文件拖进来。
"
  (with-output-to-string (out)
    (dolist (name (uiop:split-string
                   (%image-git '("ls-files" "--others" "--exclude-standard"))
                   :separator '(#\Newline)))
      (when (plusp (length name))
        (let ((path (merge-pathnames name (%image-root))))
          (when (and (probe-file path)
                     (member (pathname-type path) '("lisp" "asd")
                             :test #'string-equal))
            (format out "~%~a~%" name)
            (handler-case
                (write-string (uiop:read-file-string path :external-format :utf-8)
                              out)
              (error () nil))))))))

(defun %image-source-hash ()
  "Stable-ish hash of HEAD + tracked diff + untracked source contents.

It is deliberately not a byte hash of every file: the core only covers the
editor tree, and this stays fast enough to call from IMAGE-STATUS.
"
  (let ((head (%image-git '("rev-parse" "HEAD")))
        (diff (%image-git '("diff" "HEAD")))
        (untracked (%image-untracked-source-text)))
    (%image-sha256 (format nil "~a~%~a~%~a" head diff untracked))))

(defun write-core-metadata ()
  "Write the metadata plist read by IMAGE-STATUS; called before save-lisp-and-die."
  (let ((plist (list :format 1
                     :built-at (get-universal-time)
                     :git-head (%image-git '("rev-parse" "HEAD"))
                     :dirty (plusp (length (%image-git '("status" "--porcelain"))))
                     :source-hash (%image-source-hash)
                     :systems '("eikonal.editor"))))
    (with-open-file (out (%image-meta-path) :direction :output
                                            :if-exists :supersede
                                            :external-format :utf-8)
      (let ((*print-circle* t) (*print-readably* t))
        (write plist :stream out)
        (terpri out)))
    plist))

(defun read-core-metadata ()
  (when (probe-file (%image-meta-path))
    (with-open-file (in (%image-meta-path) :direction :input
                                                :external-format :utf-8)
      (let ((*read-eval* nil))
        (read in nil nil)))))

(defun image-status ()
  "Compare the dumped core with the current source tree.

Answers a plist: core path, metadata, current git head/source hash, stale flag
and the live image generation.  STALE is conservative: missing metadata or a
hash mismatch means the core must be rebuilt."
  (let* ((core (%image-core-path))
         (meta (read-core-metadata))
         (head (%image-git '("rev-parse" "HEAD")))
         (source-hash (%image-source-hash))
         (generation (base:with-optional-value (platform-image-generation))))
    (list :core (namestring core)
          :core-exists (not (null (probe-file core)))
          :meta-path (namestring (%image-meta-path))
          :built-at (getf meta :built-at)
          :core-head (getf meta :git-head)
          :core-dirty (getf meta :dirty)
          :core-source-hash (getf meta :source-hash)
          :current-head head
          :current-source-hash source-hash
          :stale (or (null meta)
                     (not (equal (getf meta :git-head) head))
                     (not (equal (getf meta :source-hash) source-hash)))
          :generation (getf generation :generation))))

(defun image-status-plist ()
  "IMAGE-STATUS as a plist; the wire shape agent tools consume."
  (image-status))
