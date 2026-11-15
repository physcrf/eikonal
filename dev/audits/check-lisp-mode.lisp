;;; check-lisp-mode.lisp --- LM1 L0: host Lisp mode is core-shipped.
;;;
;;;   sbcl --non-interactive --load dev/audits/check-lisp-mode.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *lisp-mode-text*
  (format nil "(in-package :cl-user)~%(defun foo (x) (+ x 1))~%"))

(defparameter *lisp-mode-buffer*
  (eikonal.base:make-text-buffer-from-string *lisp-mode-text*)
  "Plain text buffer used by both the package and defun tests.")

(setf (eikonal.base:buffer-mode *lisp-mode-buffer*) eikonal.lisp-mode:lisp-mode)
(eikonal.base:mode-enter eikonal.lisp-mode:lisp-mode *lisp-mode-buffer* nil)

(check "lisp-mode is registered for .lisp / .asd"
       (and (eq (eikonal.base:find-mode-for-pathname #p"foo.lisp")
                eikonal.lisp-mode:lisp-mode)
            (eq (eikonal.base:find-mode-for-pathname #p"foo.asd")
                eikonal.lisp-mode:lisp-mode)))

(check "mode-enter scans in-package"
       (eq (eikonal.base:buffer-package *lisp-mode-buffer*) (find-package :cl-user)))

(check "mode-evaluate returns values and printed text"
       (multiple-value-bind (values printed)
           (eikonal.base:mode-evaluate eikonal.lisp-mode:lisp-mode
                                       "(+ 1 2)" :cl-user)
         (and (equal values '(3))
              (string= printed "3"))))

(check "mode-defun-bounds finds the defun around point"
       (multiple-value-bind (start end)
           (eikonal.base:mode-defun-bounds eikonal.lisp-mode:lisp-mode
                                           *lisp-mode-buffer* 40)
         (and (integerp start) (integerp end) (< start end)
              (search "(defun foo" (subseq *lisp-mode-text* start end)))))

(check "lisp-refresh-font-lock is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-refresh-font-lock)))

(check "format-eval-result includes batch entries"
       (let* ((result (eikonal.editor.base::eval-batch (list '(+ 1 2) '(error "x"))))
              (text (eikonal.editor.base::format-eval-result result)))
         (and (search "batch:" text)
              (search "0:" text)
              (search "1:" text))))

(check "format-eval-result includes the main sections"
       (let* ((result (eikonal.editor.base::eval-string "(+ 1 2)"))
              (text (eikonal.editor.base::format-eval-result result)))
         (and (search "status:" text)
              (search "values:" text)
              (search "duration:" text))))

(check "lisp-show-last-result is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-show-last-result)))

(check "lisp-show-last-error is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-show-last-error)))

(check "lisp-search-repl-history is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-search-repl-history)))

(check "REPL history persists and reloads"
       (let* ((path (merge-pathnames "repl-history-test.sexp"
                                     (merge-pathnames "_eikonal-fasl/"
                                                      (eikonal.editor.base::platform-eikonal-root))))
              (original eikonal.editor.base::*lisp-repl-history*)
              (written '("(+ 1 2)" "(list :x)")))
         (unwind-protect
              (progn
                (setf eikonal.editor.base::*lisp-repl-history* written)
                (eikonal.editor.base::save-lisp-repl-history path)
                (setf eikonal.editor.base::*lisp-repl-history* nil)
                (eikonal.editor.base::load-lisp-repl-history path)
                (equal eikonal.editor.base::*lisp-repl-history* written))
           (setf eikonal.editor.base::*lisp-repl-history* original)
           (ignore-errors (delete-file path)))))

(check "REPL history file carries a version"
       (let* ((path (merge-pathnames "repl-history-version-test.sexp"
                                     (merge-pathnames "_eikonal-fasl/"
                                                      (eikonal.editor.base::platform-eikonal-root))))
              (original eikonal.editor.base::*lisp-repl-history*))
         (unwind-protect
              (progn
                (setf eikonal.editor.base::*lisp-repl-history* '("(a)"))
                (eikonal.editor.base::save-lisp-repl-history path)
                (with-open-file (in path :direction :input :external-format :utf-8)
                  (let ((data (read in nil nil)))
                    (and (= (getf data :version) 1)
                         (equal (getf data :history) '("(a)"))))))
           (setf eikonal.editor.base::*lisp-repl-history* original)
           (ignore-errors (delete-file path)))))

(check "lisp-remove-corrupt-history is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-remove-corrupt-history)))

(check "lisp-history-status is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-history-status)))

(check "corrupt REPL history is moved aside"
       (let* ((path (merge-pathnames "repl-history-corrupt-test.sexp"
                                     (merge-pathnames "_eikonal-fasl/"
                                                      (eikonal.editor.base::platform-eikonal-root))))
              (backup (merge-pathnames
                       (concatenate 'string (file-namestring path) ".corrupt")
                       path))
              (original eikonal.editor.base::*lisp-repl-history*))
         (unwind-protect
              (progn
                (with-open-file (out path :direction :output :if-exists :supersede)
                  (write-string "(:version 1 :history (" out))
                (eikonal.editor.base::load-lisp-repl-history path)
                (and (null eikonal.editor.base::*lisp-repl-history*)
                     (probe-file backup)))
           (setf eikonal.editor.base::*lisp-repl-history* original)
           (ignore-errors (delete-file path))
           (ignore-errors (delete-file backup)))))

(check "lisp-show-repl-history is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-show-repl-history)))

(check "lisp-repl-clear is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-repl-clear)))

(check "buffer REPL commands are registered"
       (and (eq :user (eikonal.editor.base:command-visibility
                       'eikonal.editor.base::lisp-repl-buffer))
            (eq :user (eikonal.editor.base:command-visibility
                       'eikonal.editor.base::lisp-repl-submit))))

(check "lisp-repl-mode is a registered major mode"
       (not (null (eikonal.base:find-mode 'lisp-repl-mode))))

(defun lisp-mode-keystroke-command (table keystroke)
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keys item)
       (declare (ignore menu-name))
       (when (equal keys keystroke)
         (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                          (first (eikonal.clim:command-menu-item-value item))))))
     (eikonal.clim:find-command-table table))
    found))

(check "C-j submits the *Lisp REPL* input"
       (eq 'eikonal.editor.base::lisp-repl-submit
           (lisp-mode-keystroke-command
            'eikonal.editor.base::lisp-repl-table '(#\j :control))))

(check "C-RET submits the *Lisp REPL* input"
       (eq 'eikonal.editor.base::lisp-repl-submit
           (lisp-mode-keystroke-command
            'eikonal.editor.base::lisp-repl-table '(#\Return :control))))

(check "Lisp 符号补全：CAR 前缀有候选"
       (let ((names (eikonal.lisp-mode::lisp-symbol-candidates "CAR")))
         (and (member "CAR" names :test #'string=)
              (equal names (sort (copy-list names) #'string<)))))

(check "lisp-mode 的 completion-functions 带符号源"
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (setf (eikonal.base:buffer-mode buffer)
               (eikonal.base:find-mode 'eikonal.lisp-mode:lisp-mode))
         (member (symbol-function 'eikonal.lisp-mode::completion-lisp-symbols)
                 (eikonal.base:editor-variable buffer 'eikonal.base:completion-functions))))

(check "TAB completes in *Lisp REPL*"
       (eq 'eikonal.editor.base::complete-at-point
           (lisp-mode-keystroke-command
            'eikonal.editor.base::lisp-repl-table '(#\Tab))))

(check "REPL prompt 带包名"
       (string= ";; CL-USER> " (eikonal.editor.base::repl-prompt-string "CL-USER")))

(check "REPL 提交后追加结果与新 prompt"
       (let ((text (eikonal.editor.base::lisp-repl-result-text
                    "abc" ":OK" "CL-USER")))
         (and (search ";; => :OK" text)
              (search ";; CL-USER> " text))))

(check "lisp-insert-repl-history is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-insert-repl-history)))

(check "lisp-run-repl-history is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-run-repl-history)))

(check "lisp-repl-last is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-repl-last)))

(check "lisp-repl is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-repl)))

(check "show/clear Lisp results are registered commands"
       (and (eq :user (eikonal.editor.base:command-visibility
                       'eikonal.editor.base::show-lisp-results))
            (eq :user (eikonal.editor.base:command-visibility
                       'eikonal.editor.base::clear-lisp-results))))

(check "eval-last-sexp is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::eval-last-sexp)))

(check "eval-expression is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::eval-expression)))

(check "eval-buffer wraps reader errors with a position"
       (handler-case
           (progn (eikonal.editor.base::%read-buffer-forms "(foo" :cl-user)
                  nil)
         (eikonal.editor.base::eval-read-error (condition)
           (integerp (eikonal.editor.base::eval-read-error-position condition)))))

(check "reader error decoration replaces the previous one"
       (let ((buffer (eikonal.base:make-text-buffer-from-string
                      "abcdef~%")))
         (eikonal.editor.base::%decorate-reader-error buffer 2)
         (eikonal.editor.base::%decorate-reader-error buffer 4)
         (let ((decorations (remove-if-not
                             (lambda (decoration)
                               (eq (getf (eikonal.base:decoration-attributes
                                          decoration)
                                         :tag)
                                   :lisp-reader-error))
                             (eikonal.base:buffer-decorations buffer))))
           (and (= (length decorations) 1)
                (= (eikonal.base:decoration-start-column (first decorations)) 4)))))

(check "lisp-show-failures is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-show-failures)))

(check "lisp-goto-next-failure is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-goto-next-failure)))

(check "lisp-goto-first-failure is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-goto-first-failure)))

(check "reader returns form positions"
       (multiple-value-bind (forms positions)
           (eikonal.editor.base::%read-buffer-forms
            "  (a) (b)" :cl-user)
         (and (= (length forms) 2)
              (= (length positions) 2)
              (= (car (first positions)) 2)
              (> (cdr (first positions)) (car (first positions))))))

(check "lisp-goto-eval-form is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-goto-eval-form)))

(check "lisp-goto-last-error is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-goto-last-error)))

(check "lisp-eval-buffer is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-eval-buffer)))

(check "lisp-describe-symbol-at-point is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-describe-symbol-at-point)))

(check "lisp-compile-defun is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-compile-defun)))

(check "lisp-load-file is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::lisp-load-file)))

(defvar *lisp-reader-side-effect* nil)

(check "scanning forms does not evaluate reader macros"
       (progn
         (setf *lisp-reader-side-effect* nil)
         ;; 2026-11-16：扫描器改成 reader error 只停、不抛（编辑中的半个 form 是日常
         ;; 状态）。#. 仍由 *READ-EVAL* NIL 挡住；这里断言「不抛、也不执行」。
         (handler-case
             (eikonal.lisp-mode:read-buffer-form
              "#.(setf *lisp-reader-side-effect* t)" 0)
           (error () nil))
         (null *lisp-reader-side-effect*)))

(check "scanner tolerates an incomplete form (no reader error)"
       (handler-case
           (and (eq (eikonal.lisp-mode:buffer-package-from-text
                     "(in-package :eikonal.base) (defun foo (")
                    (find-package :eikonal.base))
                (multiple-value-bind (start end)
                    (eikonal.lisp-mode:read-buffer-form "(defun foo ()" 3)
                  (and (integerp start) (integerp end))))
         (error () nil)))

(check "mode-enter survives an incomplete form"
       (let ((buffer (eikonal.base:make-text-buffer-from-string
                      "(in-package :eikonal.base) (defun foo (")))
         (setf (eikonal.base:buffer-mode buffer) eikonal.lisp-mode:lisp-mode)
         (handler-case
             (progn (eikonal.base:mode-enter eikonal.lisp-mode:lisp-mode buffer nil)
                    (eq (eikonal.base:buffer-package buffer)
                        (find-package :eikonal.base)))
           (error () nil))))

(check "buffer range text handles the document end"
       (let* ((buffer (eikonal.base:make-text-buffer-from-string "abcdef"))
              (start (eikonal.document:make-document-position 0 1))
              (middle (eikonal.document:make-document-position 0 4))
              (end (eikonal.document:make-document-position 0 6)))
         (and (string= (eikonal.editor.base::%buffer-range-text
                        buffer start middle)
                       "bcd")
              (string= (eikonal.editor.base::%buffer-range-text
                        buffer start end)
                       "bcdef"))))

(check "eval-region is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::eval-region)))

(check "eval-defun is a registered user command"
       (eq :user (eikonal.editor.base:command-visibility
                  'eikonal.editor.base::eval-defun)))

(check "mode-enter font-locks comments, strings and keywords"
       (let* ((buffer (eikonal.base:make-text-buffer-from-string
                       (format nil "; comment~%(defun foo () \"str\")~%")))
              (decorations nil))
         (setf (eikonal.base:buffer-mode buffer) eikonal.lisp-mode:lisp-mode)
         (eikonal.base:mode-enter eikonal.lisp-mode:lisp-mode buffer nil)
         (setf decorations (eikonal.base:buffer-decorations buffer))
         (and (>= (length decorations) 2)
              (find :lisp-comment decorations
                    :key (lambda (decoration)
                           (getf (eikonal.base:decoration-attributes decoration)
                                 :face)))
              (find :lisp-string decorations
                    :key (lambda (decoration)
                           (getf (eikonal.base:decoration-attributes decoration)
                                 :face)))
              (find :lisp-keyword decorations
                    :key (lambda (decoration)
                           (getf (eikonal.base:decoration-attributes decoration)
                                 :face))))))

(check "refresh-buffer-package tracks the buffer's in-package"
       (let ((buffer (eikonal.base:make-text-buffer-from-string
                      "(in-package :eikonal.base)~%")))
         (eikonal.lisp-mode:refresh-buffer-package buffer)
         (eq (eikonal.base:buffer-package buffer)
             (find-package :eikonal.base))))

(check "mode-symbol-at-point returns the Lisp token"
       (let* ((text "(let ((foo 1)) foo)")
              (buffer (eikonal.base:make-text-buffer-from-string text)))
         (string= (eikonal.base:mode-symbol-at-point
                   eikonal.lisp-mode:lisp-mode buffer (search "foo" text))
                  "foo")))

(check "incremental font-lock updates after a change"
       (let* ((buffer (eikonal.base:make-text-buffer-from-string "x"))
              (state (make-instance 'eikonal.lisp-mode::lisp-mode-state)))
         (setf (eikonal.base:buffer-mode buffer) eikonal.lisp-mode:lisp-mode)
         (eikonal.base:mode-enter eikonal.lisp-mode:lisp-mode buffer state)
         (eikonal.base:fill-text-buffer-from-stream
          buffer (make-string-input-stream "; new~%(defun f () 1)~%"))
         (find :lisp-comment (eikonal.base:buffer-decorations buffer)
               :key (lambda (decoration)
                      (getf (eikonal.base:decoration-attributes decoration)
                            :face)))))

(check "mode-enter installs the font-lock change listener"
       (let* ((buffer (eikonal.base:make-text-buffer-from-string "; x~%"))
              (state (make-instance 'eikonal.lisp-mode::lisp-mode-state)))
         (setf (eikonal.base:buffer-mode buffer) eikonal.lisp-mode:lisp-mode)
         (eikonal.base:mode-enter eikonal.lisp-mode:lisp-mode buffer state)
         (and (eikonal.lisp-mode::lisp-mode-state-font-lock-listener state) t)))

(check "buffer-package-from-text tracks the last in-package"
       (eq (eikonal.lisp-mode:buffer-package-from-text
            "(in-package :cl-user)~%(in-package :eikonal.base)")
           (find-package :eikonal.base)))

(unless (report-audit :label "Lisp mode check")
  (uiop:quit 1))
(format t "~&@@@ LISP-MODE-OK~%")
