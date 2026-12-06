;;; check-headless-image-tools.lisp --- 2026-12-06: image tools without a bridge.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-headless-image-tools.lisp
;;;
;;; IMG-05 registered LISP-EVAL / LISP-LOAD / LISP-INSPECT without an editor
;;; bridge, but %PLATFORM-QUERY still called CHAT:EDITOR-QUERY, which refuses
;;; with "当前窗口没有提供平台查询" when no bridge exists.  Registration looked
;;; green while every call failed.  This probe installs no bridge, builds the
;;; harness deployment, and then *calls* the image ops through the same
;;; %PLATFORM-QUERY the tools use.
;;;
;;; It is a manual probe, not part of make test.  Exits 0 with
;;; `@@@ HEADLESS-IMAGE-TOOLS-OK`.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "_eikonal-fasl/headless-image-state/" *root*))

(setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CHAT_MODE") "runtime-dev"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh-home/" *state*)))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

;; A headless editor: the platform/eval modules are loaded, there is just no
;; window and no editor bridge.  Without EIKONAL.EDITOR.BASE there is no
;; PLATFORM-QUERY at all, and the image tools correctly cannot run.
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[ — ~a~]~%" ok name detail)
  ok)

(defun query (op args)
  "The same entry the tools use, with no EXEC: no session, no bridge."
  (eikonal.chat.harness::%platform-query op args nil))

(defun error-of (thunk)
  (handler-case (progn (funcall thunk) nil)
    (error (condition) condition)))

;; --- the premise -----------------------------------------------------------
(check "no-editor-bridge" (null (eikonal.chat:editor-bridge-active-p)))

;; Registration without a bridge still lists the image tools.
(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :runtime-dev))
       (session (eikonal.chat:make-chat-session :anchor *root* :backend backend))
       (deployment (eikonal.chat.harness::ensure-harness-deployment
                    backend session :hold nil)))
  (check "deployment-lists-lisp-eval"
         (and (member "lisp-eval" (getf deployment :tool-names) :test #'string=) t)
         (format nil "~s" (getf deployment :tool-names)))
  (ignore-errors
    (eikonal.chat.harness::release-harness-deployment backend deployment)))

;; --- lisp-eval -------------------------------------------------------------
(let ((row (query :lisp-eval (list :form "(+ 20 22)"))))
  (check "lisp-eval-runs"
         (and (eq (getf row :status) :ok)
              (search "42" (or (getf row :printed) "")))
         (format nil "~s" row)))

;; --- read-only image queries ----------------------------------------------
(let ((row (query :lisp-state '())))
  (check "lisp-state-answers" (and row t) (format nil "~s" row)))
(check "lisp-stale-answers" (listp (query :lisp-stale '())))
(let ((row (query :lisp-generation '())))
  (check "lisp-generation-answers" (and (getf row :generation) t)
         (format nil "~s" row)))

;; --- read-file: disk reads inside the roots, refusal outside --------------
(let ((file (merge-pathnames "probe-source.lisp" *state*)))
  (with-open-file (out file :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string "(defun headless-probe () :ok)" out)
    (terpri out))
  (let ((row (query :read-file (list :path (namestring file)))))
    (check "read-file-disk"
           (and (eq (getf row :source) :disk)
                (search "headless-probe" (or (getf row :text) "")))
           (format nil "~s" row))))
(let ((condition (error-of (lambda () (query :read-file (list :path "/etc/hostname"))))))
  (check "read-file-outside-refused"
         (and condition (search "RUNTIME_COMPILE_REFUSED" (princ-to-string condition)))
         (and condition (princ-to-string condition))))

;; --- snapshot: the path gate runs before the frame requirement ------------
(let ((condition (error-of (lambda () (query :screenshot
                                            (list :path "/etc/evil.png"))))))
  (check "snapshot-outside-refused"
         (and condition (search "截图只允许" (princ-to-string condition)))
         (and condition (princ-to-string condition))))

;; --- run-test image: tracked load + parsed counts --------------------------
(let ((row (query :run-test-image (list :timeout 180))))
  (check "run-test-image"
         (and (eq (getf row :status) :ok)
              (>= (or (getf row :tests) 0) 300)
              (zerop (or (getf row :failures) 1)))
         (format nil "status=~a tests=~a failures=~a generation=~a"
                 (getf row :status) (getf row :tests)
                 (getf row :failures) (getf row :generation))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ HEADLESS-IMAGE-TOOLS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ HEADLESS-IMAGE-TOOLS-FAILED~%") (uiop:quit 1)))
