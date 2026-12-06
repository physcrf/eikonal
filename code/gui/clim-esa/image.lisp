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
  "Hash of the **working-tree contents** of tracked/untracked .lisp/.asd files.

Not HEAD+diff: a commit that only moves the same bytes from worktree into HEAD
must not invalidate the core.  GIT HASH-OBJECT hashes file contents, so the same
tree gives the same hash before and after committing.

It is deliberately not every file: the core only covers source, and this stays
fast enough to call from IMAGE-STATUS.
"
  (let* ((paths (%image-git '("ls-files" "-co" "--exclude-standard"
                              "--" "*.lisp" "*.asd")))
         (hashes
           (if (zerop (length paths))
               ""
               (handler-case
                   (string-trim
                    '(#\Space #\Tab #\Newline #\Return)
                    (uiop:run-program '("git" "hash-object" "--stdin-paths")
                                      :directory (%image-root)
                                      :input (make-string-input-stream paths)
                                      :output :string
                                      :error-output :string
                                      :ignore-error-status t))
                 (error () "")))))
    (%image-sha256 hashes)))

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
          ;; HEAD 只作为信息保留：同一份源码在提交前后内容哈希相同，
          ;; 不应因为 commit 就让核心失效。
          :stale (or (null meta)
                     (not (equal (getf meta :source-hash) source-hash)))
          :generation (getf generation :generation))))

(defun image-status-plist ()
  "IMAGE-STATUS as a plist; the wire shape agent tools consume."
  (image-status))
