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

(defun %image-meta-text-path ()
  "Line-oriented metadata for DEV/CORE-STATUS.SH (no SBCL restore needed)."
  (merge-pathnames "eikonal.core.meta.txt"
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
  "Just the hex digest: SHA256SUM appends two spaces and the file name (-)."
  (let ((line (string-trim '(#\Space #\Tab #\Newline #\Return)
                           (uiop:run-program (list "sha256sum")
                                             :input (make-string-input-stream text)
                                             :output :string
                                             :ignore-error-status t))))
    (first (uiop:split-string line :separator '(#\Space #\Tab)))))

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
  "Hash of the **working-tree contents** of tracked .lisp/.asd files.

Not HEAD+diff: a commit that only moves the same bytes from worktree into HEAD
must not invalidate the core.  GIT HASH-OBJECT hashes file contents, so the same
tree gives the same hash before and after committing.

It is deliberately not every file: the core only covers source, and this stays
fast enough to call from IMAGE-STATUS.
"
  ;; 只算 tracked：未跟踪的探针/日志不是 core 的输入，改了它们不该让 core 失效。
  (let* ((paths (%image-git '("ls-files" "--" "*.lisp" "*.asd")))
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

;;; U5: core freshness is about the **inputs** the core was dumped from, not
;;; the whole git-tracked tree.  EIKONAL components (and their .asd) are hashed
;;; by content; eikonal.clim stays run.sh's separate mtime check (the core also
;;; contains its fasls, but that checkout is not this repository's source).

(defvar *image-core-inputs-cache* nil
  "(:source-hash FULL :inputs-hash CORE) for the last computed core-input hash.

The full tracked source hash is a superset of the core inputs, so an unchanged
full hash means the cached core-input hash is still valid.")
 
(defun %image-core-input-paths ()
  "Eikonal-owned .lisp/.asd files that MAKE-CORE dumps, as namestrings."
  (let ((root (%image-root))
        (paths '()))
    (let ((system (ignore-errors (asdf:find-system "eikonal.editor" nil))))
      (when system
        (let ((asd (ignore-errors (asdf:system-source-file system))))
          (when (and asd (probe-file asd))
            (push (namestring (probe-file asd)) paths)))
        (dolist (component (ignore-errors (asdf:required-components system)))
          (let ((path (ignore-errors (asdf:component-pathname component))))
            (when (and path
                       (member (pathname-type path) '("lisp" "asd") :test #'string-equal)
                       (probe-file path)
                       (uiop:subpathp path root))
              (push (namestring (probe-file path)) paths))))))
    (sort (remove-duplicates paths :test #'equal) #'string<)))

(defun %image-core-inputs-hash (&optional source-hash)
  "FNV-1a-64 hex over the core's eikonal inputs (path + content hash each)."
  (let ((cached *image-core-inputs-cache*))
    (if (and source-hash
             cached
             (equal source-hash (getf cached :source-hash)))
        (getf cached :inputs-hash)
        (let ((hash
                (eikonal.util:fnv1a-64-hex
                 (with-output-to-string (out)
                   (dolist (path (%image-core-input-paths))
                     (format out "~a ~a~%"
                             path (%platform-file-content-hash path)))))))
          (when source-hash
            (setf *image-core-inputs-cache*
                  (list :source-hash source-hash :inputs-hash hash)))
          hash))))

(defun write-core-metadata ()
  "Write the metadata plist read by IMAGE-STATUS; called before save-lisp-and-die."
  (let* ((source-hash (%image-source-hash))
         (plist (list :format 1
                      :built-at (get-universal-time)
                      :git-head (%image-git '("rev-parse" "HEAD"))
                      :core-built-dirty
                      (plusp (length (%image-git '("status" "--porcelain"))))
                      :source-hash source-hash
                      :core-inputs-hash (%image-core-inputs-hash source-hash)
                      :systems '("eikonal.editor"))))
    (with-open-file (out (%image-meta-path) :direction :output
                                            :if-exists :supersede
                                            :external-format :utf-8)
      (let ((*print-circle* t) (*print-readably* t))
        (write plist :stream out)
        (terpri out)))
    ;; U7a: the shell precheck reads this sidecar instead of restoring the
    ;; core just to ask IMAGE-STATUS.  The plist above stays the Lisp-side truth.
    (with-open-file (out (%image-meta-text-path) :direction :output
                                                  :if-exists :supersede
                                                  :external-format :utf-8)
      (format out "format 1~%source-hash ~a~%core-inputs-hash ~a~%~
core-built-dirty ~a~%built-at ~a~%git-head ~a~%"
              (getf plist :source-hash)
              (getf plist :core-inputs-hash)
              (if (getf plist :core-built-dirty) 1 0)
              (getf plist :built-at)
              (getf plist :git-head)))
    plist))

(defun read-core-metadata ()
  (when (probe-file (%image-meta-path))
    (with-open-file (in (%image-meta-path) :direction :input
                                                :external-format :utf-8)
      (let ((*read-eval* nil))
        (read in nil nil)))))

(defun image-status ()
  "Compare the dumped core with the current source tree and describe this image.

U5 splits three questions that used to share one word:
  :CORE-STALE-P      — should the core be rebuilt?  The core's inputs (eikonal
                       .lisp/.asd content) differ, or the core/meta is missing;
  :IMAGE-DRIFT       — has this live image evaluated/loaded/replayed/reverted?
  :FILES-STALE       — loaded source files whose content changed since the load.

:STALE keeps the old meaning (core vs source) for the boot precheck, but now
also says stale when the core file itself is missing.  The full tracked source
hash is information; the core freshness uses :CORE-INPUTS-HASH.  :CORE-BUILT-DIRTY
replaces the old :DIRTY and never affects freshness."
  (let* ((core (%image-core-path))
         (meta (read-core-metadata))
         (head (%image-git '("rev-parse" "HEAD")))
         (source-hash (%image-source-hash))
         (identity (image-identity))
         (current-inputs (%image-core-inputs-hash source-hash))
         (meta-inputs (or (getf meta :core-inputs-hash)
                          (getf meta :source-hash))))
    ;; Cache for cheap eval-result identities; unchanged by an eval.
    (platform-note-image-source-hash source-hash)
    (let* ((core-exists (not (null (probe-file core))))
           (stale (or (not core-exists)
                      (null meta)
                      (not (equal meta-inputs current-inputs))))
           (reason (cond ((not core-exists) "core 不存在")
                         ((null meta) "core 没有元数据")
                         ((not (equal meta-inputs current-inputs))
                          "core 的输入内容哈希与工作树不同")
                         (t nil))))
      (list :core (namestring core)
            :core-exists core-exists
            :core-exists-p core-exists
            :core-stale-p stale
            :core-stale-reason reason
            :meta-path (namestring (%image-meta-path))
            :built-at (getf meta :built-at)
            :core-head (getf meta :git-head)
            :core-built-dirty (getf meta :core-built-dirty)
            ;; Deprecated alias one cycle.
            :core-dirty (getf meta :core-built-dirty)
            :core-source-hash (getf meta :source-hash)
            :core-inputs-hash (getf meta :core-inputs-hash)
            :current-core-inputs-hash current-inputs
            :current-head head
            :current-source-hash source-hash
            :source-hash source-hash
            ;; HEAD 只作为信息保留：同一份源码在提交前后内容哈希相同，
            ;; 不应因为 commit 就让核心失效。
            :stale stale
            :files-stale (platform-image-stale-files)
            :boot-mode (getf identity :boot-mode)
            :image-id (getf identity :image-id)
            :root (getf identity :root)
            :profile (getf identity :profile)
            :load-generation (getf identity :load-generation)
            :mutation-generation (getf identity :mutation-generation)
            :image-drift (getf identity :drift)
            :suspect (getf identity :suspect)
            :recipe-truncated-p (getf identity :recipe-truncated-p)
            :loaded (getf identity :loaded)
            ;; Deprecated one cycle.
            :generation (getf identity :load-generation)
            :loaded-systems (getf identity :loaded-systems)
            :loaded-files (getf identity :loaded-files)))))

(defun image-status-plist ()
  "IMAGE-STATUS as a plist; the wire shape agent tools consume."
  (image-status))
