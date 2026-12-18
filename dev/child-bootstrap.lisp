;;; child-bootstrap.lisp --- lean bootstrap for the :WORKSPACE child image.
;;;
;;; The full DEV/BOOTSTRAP.LISP walks the whole workspace (harness, every package
;;; checkout, dist/), which made a child eval take over a minute.  A child only
;;; needs the editor's own tree plus eikonal.clim; register those directories and
;;; leave the rest alone.
(cl:in-package #:cl-user)

;;; 纯 CL + SB-EXT：调用方可能传了 --no-userinit，此时 UIOP 还没加载。
(unless (member :quicklisp *features*)
  (let* ((override (sb-ext:posix-getenv "EIKONAL_QUICKLISP_HOME"))
         (setup (if (and override (plusp (length override)))
                    (concatenate 'string override "/setup.lisp")
                    (merge-pathnames ".quicklisp/setup.lisp"
                                     (user-homedir-pathname)))))
    (unless (probe-file setup)
      (error "Quicklisp setup 不存在：~a（检查 EIKONAL_QUICKLISP_HOME）" setup))
    (load setup)))

(defparameter *child-root*
  (merge-pathnames "../" (directory-namestring *load-truename*)))
(defparameter *child-workspace*
  (uiop:pathname-parent-directory-pathname *child-root*))
(defparameter *child-fasl*
  (merge-pathnames "_eikonal-fasl/" *child-root*))

(ensure-directories-exist *child-fasl*)
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *child-fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *child-workspace*)
    ,(merge-pathnames "**/*.*" *child-fasl*))
   :inherit-configuration))

(defun child-asd-directories (root)
  "Like DEV/BOOTSTRAP.LISP's ASD-DIRECTORIES, but only under ROOT."
  (let ((result '()))
    (labels ((walk (directory)
               (dolist (sub (uiop:subdirectories directory))
                 (let ((name (car (last (pathname-directory sub)))))
                   (unless (or (member name '("dist" ".git" "_eikonal-fasl"
                                            ".mutation-fasl" ".mutation-worktree")
                                     :test #'string-equal)
                             (uiop:string-prefix-p ".mutation-worktree" name))
                     (when (directory (merge-pathnames "*.asd" sub))
                       (pushnew sub result :test #'equal))
                     (walk sub))))))
      (when (directory (merge-pathnames "*.asd" root))
        (pushnew root result :test #'equal))
      (walk root))
    (nreverse result)))

(let ((directories
        (remove-duplicates
         (append (child-asd-directories *child-root*)
                 (child-asd-directories
                  (merge-pathnames "eikonal.clim/" *child-workspace*)))
         :test #'equal)))
  (asdf:initialize-source-registry
   `(:source-registry
     ,@(mapcar (lambda (directory) `(:directory ,directory)) directories)
     :inherit-configuration)))
