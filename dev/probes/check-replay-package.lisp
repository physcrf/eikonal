;;; check-replay-package.lisp --- U6 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-replay-package.lisp
;;;
;;; U6: replay binds each transcript entry's own package before reading it.
;;;   - A-package and B-package definitions replayed after the session moved to
;;;     CL-USER still land in A and B (not both in CL-USER);
;;;   - an entry whose package disappeared is skipped as :missing-package;
;;;   - :truncated reports dropped entries;
;;;   - a replay failure lands in :diverged and the status is :partial;
;;;   - the child replay protocol carries (:package :form) per entry.
;;;
;;; Exits 0 with `@@@ REPLAY-PACKAGE-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *state* (merge-pathnames "_eikonal-fasl/u6-probe-state/"
                                       (uiop:pathname-parent-directory-pathname
                                        (uiop:pathname-parent-directory-pathname
                                         (uiop:pathname-directory-pathname
                                          *load-truename*)))))
(ensure-directories-exist *state*)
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
  `(funcall (symbol-function (find-symbol ,(string-upcase (symbol-name name))
                                          "EIKONAL.EDITOR.BASE"))
            ,@args))

(defun eval-in (session form package)
  (base eval-session-eval-string session form :caller :agent :source :tool
                                  :package package :timeout 10))

(defun fresh-package (name)
  (let ((package (find-package name)))
    (when package (delete-package package)))
  (make-package name :use '(:cl)))

(defun where-fn (package)
  (let ((symbol (find-symbol "U6-WHERE" package)))
    (and symbol (fboundp symbol) (funcall symbol))))

(unwind-protect
     (progn
       (fresh-package "U6-A")
       (fresh-package "U6-B")
       (fresh-package "U6-GONE")

       ;; --- per-entry package -------------------------------------------
       (let ((session "u6-live"))
         (eval-in session "(defun u6-where () (package-name (symbol-package 'u6-where)))" "U6-A")
         (eval-in session "(defun u6-where () (package-name (symbol-package 'u6-where)))" "U6-B")
         ;; Move the session away; replay must still use each entry's package.
         (eval-in session "(in-package :cl-user)" "U6-B")
         (let ((result (base eval-session-replay session :limit 20
                                                   :continue-on-error t
                                                   :approval :none)))
           (check "U6 replay status :ok"
                  (eq (getf result :status) :ok)
                  (format nil "~s" (getf result :status)))
           (check "U6 replay reports no divergence"
                  (null (getf result :diverged))
                  (format nil "~s" (getf result :diverged)))
           (check "U6 A-package function replays in U6-A"
                  (equal (where-fn "U6-A") "U6-A")
                  (format nil "~s" (where-fn "U6-A")))
           (check "U6 B-package function replays in U6-B"
                  (equal (where-fn "U6-B") "U6-B")
                  (format nil "~s" (where-fn "U6-B")))
           (check "U6 replay did not define U6-WHERE in CL-USER"
                  (null (find-symbol "U6-WHERE" "CL-USER")))))

       ;; --- missing package is skipped, status :partial ------------------
       (let ((session "u6-live"))
         (eval-in session "(defun u6-gone () :gone)" "U6-GONE")
         (delete-package "U6-GONE")
         (let ((result (base eval-session-replay session :limit 20
                                                   :continue-on-error t
                                                   :approval :none)))
           (check "U6 missing package is :partial"
                  (eq (getf result :status) :partial)
                  (format nil "~s" (getf result :status)))
           (check "U6 missing package increments :skipped"
                  (plusp (getf result :skipped))
                  (format nil "~s" (getf result :skipped)))
           (check "U6 missing package appears in :diverged"
                  (some (lambda (entry)
                          (eq (getf entry :reason) :missing-package))
                        (getf result :diverged))
                  (format nil "~s" (getf result :diverged)))))

       ;; --- truncation is reported ---------------------------------------
       (let ((session "u6-trunc"))
         (dotimes (i 4)
           (eval-in session (format nil "(defparameter *u6-trunc-~d* ~d)" i i)
                    "CL-USER"))
         (let ((result (base eval-session-replay session :limit 2
                                                   :continue-on-error t
                                                   :approval :none)))
           (check "U6 replay limit 2 runs 2" (eql 2 (getf result :count))
                  (format nil "~s" (getf result :count)))
           (check "U6 replay truncation is 2" (eql 2 (getf result :truncated))
                  (format nil "~s" (getf result :truncated)))))

       ;; --- replay failure is visible ------------------------------------
       (let ((session "u6-div"))
         (eval-in session "(defvar *u6-flag* t)" "CL-USER")
         (eval-in session "(unless *u6-flag* (error \"u6 diverged\"))" "CL-USER")
         (setf (symbol-value (find-symbol "*U6-FLAG*" "CL-USER")) nil)
         (let ((result (base eval-session-replay session :limit 20
                                                   :continue-on-error t
                                                   :approval :none)))
           (check "U6 replay failure is :partial"
                  (eq (getf result :status) :partial)
                  (format nil "~s" (getf result :status)))
           (check "U6 replay failure count 1" (eql 1 (getf result :failed))
                  (format nil "~s" (getf result :failed)))
           (check "U6 replay failure reason is visible"
                  (some (lambda (entry)
                          (search "u6 diverged" (or (getf entry :reason) "")))
                        (getf result :diverged))
                  (format nil "~s" (getf result :diverged)))))

       ;; --- child replay protocol carries packages -----------------------
       (let ((session "u6-child"))
         ;; CL is package-locked in a child; use two unlocked packages that
         ;; exist in every workspace child.
         (eval-in session "(defun u6-child-base () :base)" "EIKONAL.EDITOR.BASE")
         (eval-in session "(defun u6-child-user () :user)" "CL-USER")
         (let* ((row (base platform-eval-child
                           "(cl:list (and (fboundp 'cl-user::u6-child-user) (cl-user::u6-child-user)) (and (fboundp 'eikonal.editor.base::u6-child-base) (eikonal.editor.base::u6-child-base)))"
                           :profile :workspace
                           :timeout 60
                           :replay-session session
                           :session-id session))
                (replay (getf row :replay)))
           (check "U6 child eval ok"
                  (eq (getf row :status) :ok)
                  (format nil "~s" (getf row :status)))
           (check "U6 child replay ran both forms"
                  (and replay (eql 2 (getf replay :count))
                       (zerop (getf replay :failed)))
                  (format nil "~s" replay))
           (check "U6 child target sees both package definitions"
                  (search ":USER :BASE" (getf row :printed))
                  (format nil "~s" (getf row :printed))))))
  (dolist (name '("U6-A" "U6-B"))
    (let ((package (find-package name)))
      (when package (ignore-errors (delete-package package)))))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(finish "REPLAY-PACKAGE")
