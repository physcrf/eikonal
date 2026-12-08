;;; check-image-semantics.lisp --- U8 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-semantics.lisp
;;;
;;; U8: structural live changes are refused instead of silently breaking
;;; compiled call sites:
;;;   - DEFGENERIC lambda-list change -> :restart-required (load and compile);
;;;   - DEFCONSTANT with a different literal value -> :restart-required;
;;;   - DECLAIM is whitelisted (:special/:inline/:ftype), others refuse;
;;;   - LISP-LOAD/compile-file accept the workspace (sibling checkouts), the
;;;     same scope LISP-SOURCE has;
;;;   - dead %IMAGE-UNTRACKED-SOURCE-TEXT is gone.
;;;
;;; Exits 0 with `@@@ IMAGE-SEMANTICS-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))
(defparameter *state* (merge-pathnames "_eikonal-fasl/u8-probe-state/" *root*))
(defparameter *work* (merge-pathnames "_eikonal-fasl/u8-probe-work/" *root*))
(ensure-directories-exist *state*)
(ensure-directories-exist *work*)
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defmacro base (name &rest args)
  "Resolve NAME in PLATFORM first, then BASE (GP1 moved the load/eval surface)."
  (let ((symbol (string-upcase (symbol-name name))))
    (if (and (null args) (char= #\* (char symbol 0)))
        `(symbol-value (or (find-symbol ,symbol "EIKONAL.EDITOR.PLATFORM")
                           (find-symbol ,symbol "EIKONAL.EDITOR.BASE")))
        `(funcall (symbol-function
                   (or (find-symbol ,symbol "EIKONAL.EDITOR.PLATFORM")
                       (find-symbol ,symbol "EIKONAL.EDITOR.BASE")))
                  ,@args))))

(defun text-line (text)
  (concatenate 'string text (string #\Newline)))

(defun write-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun expect-restart (thunk)
  "Answer a restart-required reason string, or OTHER: ... for another error."
  (handler-case
      (progn (funcall thunk) nil)
    (eikonal.editor.platform:load-restart-required (condition)
      (princ-to-string condition))
    (error (condition)
      (format nil "OTHER: ~a" condition))))

(defun load-form (path text)
  (base %load-form-into-image text path :package :cl-user))

(defun probe-path (name)
  (merge-pathnames (format nil "~a.lisp" name) *work*))

(unwind-protect
     (progn
       ;; --- DEFGENERIC lambda-list change -------------------------------
       (let* ((path (probe-path "u8-generic"))
              (one (text-line "(defgeneric u8-generic-probe (x))"))
              (two (text-line "(defgeneric u8-generic-probe (x y))")))
         (write-text path one)
         (check "U8 defgeneric first definition loads"
                (handler-case (progn (load-form path one) t) (error () nil)))
         (let ((reason (expect-restart (lambda () (load-form path two)))))
           (check "U8 defgeneric lambda-list change refuses"
                  (and reason (not (search "OTHER:" reason)))
                  (format nil "~s" reason)))
         (check "U8 generic keeps its old lambda list"
                (equal (sb-mop:generic-function-lambda-list
                        (symbol-function 'u8-generic-probe))
                       '(x)))
         (check "U8 lisp-compile defgeneric change refuses"
                (let ((reason (expect-restart
                               (lambda ()
                                 (base platform-lisp-compile
                                       "(defgeneric u8-generic-probe (x y z))")))))
                  (and reason (not (search "OTHER:" reason))))))

       ;; --- DEFCONSTANT different literal -------------------------------
       (let* ((path (probe-path "u8-constant"))
              (one (text-line "(defconstant +u8-probe-constant+ 1)"))
              (two (text-line "(defconstant +u8-probe-constant+ 2)")))
         (write-text path one)
         (handler-case (load-form path one) (error () nil))
         (let ((reason (expect-restart (lambda () (load-form path two)))))
           (check "U8 different defconstant refuses"
                  (and reason (not (search "OTHER:" reason)))
                  (format nil "~s" reason)))
         (check "U8 constant value is still 1"
                (eql 1 (symbol-value '+u8-probe-constant+)))
         (check "U8 same defconstant value still loads"
                (handler-case (progn (load-form path one) t) (error () nil))))

       ;; --- DECLAIM whitelist -------------------------------------------
       (let* ((path (probe-path "u8-declaim"))
              (bad (text-line "(declaim (optimize (speed 3)))"))
              (good (text-line "(declaim (ftype (function (integer) integer) u8-declaim-probe))")))
         (write-text path bad)
         (let ((reason (expect-restart (lambda () (load-form path bad)))))
           (check "U8 non-whitelisted declaim refuses"
                  (and reason (not (search "OTHER:" reason)))
                  (format nil "~s" reason)))
         (write-text path good)
         (check "U8 ftype declaim still loads"
                (handler-case (progn (load-form path good) t) (error () nil))))

       ;; --- workspace scope for load and compile-file -------------------
       (let* ((workspace (base platform-workspace-root))
              (path (merge-pathnames "u8-workspace-probe.lisp" workspace))
              (text (text-line "(defun u8-workspace-probe () :from-workspace)")))
         (check "U8 workspace root is outside the eikonal root"
                (and workspace (not (uiop:subpathp workspace *root*)))
                (format nil "workspace=~a root=~a" workspace *root*))
         (write-text path text)
         (unwind-protect
              (progn
                (check "U8 load-file accepts a workspace file"
                       (handler-case
                           (progn (base %load-file-into-image path :require-repo t) t)
                         (error (condition)
                           (format t "~&load error: ~a~%" condition) nil)))
                (check "U8 workspace definition is live"
                       (and (fboundp 'u8-workspace-probe)
                            (eq :from-workspace (u8-workspace-probe))))
                (check "U8 compile-file accepts a workspace file"
                       (handler-case
                           (progn (base eval-compile-file path) t)
                         (error (condition)
                           (format t "~&compile error: ~a~%" condition) nil))))
           (ignore-errors (delete-file path))))

       ;; --- dead code removed -------------------------------------------
       (check "U8 %IMAGE-UNTRACKED-SOURCE-TEXT is gone"
              (null (fboundp '%image-untracked-source-text))))
  (ignore-errors (uiop:delete-directory-tree *work* :validate t))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(finish "IMAGE-SEMANTICS")
