;;; check-lisp-form-diagnostics.lisp --- raw Lisp form preflight diagnostics.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-lisp-form-diagnostics.lisp
;;;
;;; lisp-eval / eval-batch / lisp-load compile used to hand unbalanced strings
;;; to the reader.  They now use the same PAREDIT-UNBALANCED scanner as buffer
;;; edits, before any side effect: line/column, open count and the next fix.
(cl:in-package #:cl-user)

(defvar *state* (merge-pathnames
                 (format nil "eikonal-lisp-form-diag-~d-~d/"
                         (get-universal-time) (random 1000000))
                 (uiop:temporary-directory)))
(defvar *old-env* (mapcar (lambda (name)
                            (cons name (uiop:getenv name)))
                          '("EIKONAL_STATE_DIR" "EIKONAL_AGENT_RUNTIME_WRITE"
                            "EIKONAL_AGENT_TRUST" "EIKONAL_AUTOSAVE")))
(ensure-directories-exist (merge-pathnames "dummy" *state*))
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_AGENT_TRUST") "trusted"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun cleanup ()
  (ignore-errors (uiop:delete-directory-tree *state* :validate t))
  (dolist (entry *old-env*)
    (if (cdr entry)
        (setf (uiop:getenv (car entry)) (cdr entry))
        (sb-posix:unsetenv (car entry)))))

(defun unbalanced (thunk)
  (handler-case
      (progn (funcall thunk) nil)
    (eikonal.lisp-mode:paredit-unbalanced (condition) condition)
    (error (condition) condition)))

(unwind-protect
     (progn
       (when (boundp 'cl-user::*paren-eval-ran*)
         (makunbound 'cl-user::*paren-eval-ran*))
       (when (boundp 'cl-user::*paren-batch-ran*)
         (makunbound 'cl-user::*paren-batch-ran*))
       ;; single lisp-eval: unbalanced form must not evaluate its prefix.
       (let ((condition
               (unbalanced
                (lambda ()
                  (eikonal.editor.platform:%platform-lisp-eval
                   "(progn (setf cl-user::*paren-eval-ran* t) (+ 1 2"
                   nil :approval :none :package "CL-USER" :timeout 30))))
             (text nil))
         (setf text (and condition (princ-to-string condition)))
         (check "lisp-eval 不平衡在求值前被拒"
                (and (typep condition 'eikonal.lisp-mode:paredit-unbalanced)
                     (eq :eval (eikonal.lisp-mode:paredit-unbalanced-operation condition))
                     (not (boundp 'cl-user::*paren-eval-ran*)))
                (format nil "~s" condition))
         (check "单 form 错误带行列、未闭合数量与修复提示"
                (and (search "没有闭合" text)
                     (search "未闭合" text)
                     (search "可追加" text)
                     (search "这次求值没有执行" text))
                text))
       ;; batch: one unbalanced form rejects the whole batch before form 0 runs.
       (let ((condition
               (unbalanced
                (lambda ()
                  (eikonal.editor.platform:platform-lisp-eval-batch
                   (vector "(setf cl-user::*paren-batch-ran* t)"
                           "(+ 1 2")
                   :package "CL-USER" :approval :none :timeout 30)))))
         (check "batch 不平衡整批不求值"
                (and (typep condition 'eikonal.lisp-mode:paredit-unbalanced)
                     (eq :eval (eikonal.lisp-mode:paredit-unbalanced-operation condition))
                     (not (boundp 'cl-user::*paren-batch-ran*))
                     (search "batch 第 2 个 form"
                             (and condition (princ-to-string condition))))
                (format nil "~s" condition)))
       ;; compile: the defun must not reach the reader/compiler.
       (let ((condition
               (unbalanced
                (lambda ()
                  (eikonal.editor.platform:platform-lisp-compile
                   "(defun cl-user::paren-compile-target ()")))))
         (check "lisp-load compile 不平衡在读取前被拒"
                (and (typep condition 'eikonal.lisp-mode:paredit-unbalanced)
                     (eq :compile (eikonal.lisp-mode:paredit-unbalanced-operation condition))
                     (not (fboundp 'cl-user::paren-compile-target))
                     (search "这次编译没有执行"
                             (and condition (princ-to-string condition))))
                (format nil "~s" condition)))
       ;; lisp-source replace-form reads one form before applying; unbalanced
       ;; new-text gets the same scanner diagnostic before the reader/txn.
       (let ((condition
               (unbalanced
                (lambda ()
                  (eikonal.editor.platform::%source-read-one-form
                   "(defun cl-user::paren-source-target ()" "CL-USER")))))
         (check "lisp-source 新 form 不平衡在读入前被拒"
                (and (typep condition 'eikonal.lisp-mode:paredit-unbalanced)
                     (eq :source (eikonal.lisp-mode:paredit-unbalanced-operation condition))
                     (search "这次源码修改没有执行"
                             (and condition (princ-to-string condition))))
                (format nil "~s" condition)))
       ;; Balanced forms still work through the same path.
       (let ((row (eikonal.editor.platform:%platform-lisp-eval
                   "(+ 40 2)" nil :approval :none :package "CL-USER"
                   :timeout 30)))
         (check "平衡 form 仍可求值"
                (and (eq (getf row :status) :ok)
                     (equal (getf row :printed) "42"))
                (format nil "status=~s printed=~s"
                        (getf row :status) (getf row :printed)))))
  (cleanup))

(format t "~&@@@ Lisp form 诊断：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
