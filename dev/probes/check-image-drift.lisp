;;; check-image-drift.lisp --- U0/U1 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-drift.lisp
;;;
;;; U0: every eval/load observation can say which image it came from
;;;     (boot mode, id, root, profile, load/mutation generation, drift).
;;; U1: definition evals and lisp-compile move MUTATION-GENERATION; any eval
;;;     moves DRIFT; a timeout leaves SUSPECT behind; CHECKPOINT is a load
;;;     recipe, not a snapshot.
;;;
;;; Exits 0 with `@@@ IMAGE-DRIFT-OK`, 1 otherwise.  This probe is deliberately
;;; fast (about one 1s timeout) and does not touch any source file.
(cl:in-package #:cl-user)

(require :sb-posix)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))
(defparameter *state* (merge-pathnames "_eikonal-fasl/u0-u1-probe-state/" *root*))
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

(defun probe-identity ()
  (eikonal.editor.platform:image-identity))

(defun probe-generation ()
  (eikonal.editor.platform:platform-image-generation))

(defun probe-status ()
  (eikonal.editor.platform:image-status))

(defun probe-eval (form)
  (eikonal.editor.platform:eval-string form :caller :agent :source :tool
                                          :package :cl-user :timeout 10))

(defun image-of (result)
  (eikonal.editor.platform::eval-result-image result))

;;; --- U0: the identity has a stable shape before anything runs --------------
(let ((identity (probe-identity)))
  (check "U0 boot-mode"
         (member (getf identity :boot-mode) '(:source :core))
         (format nil "~s" (getf identity :boot-mode)))
  (check "U0 image-id string"
         (and (stringp (getf identity :image-id))
              (plusp (length (getf identity :image-id))))
         (getf identity :image-id))
  (check "U0 root names the checkout"
         (and (stringp (getf identity :root))
              (search "eikonal" (getf identity :root)))
         (getf identity :root))
  (check "U0 profile :live" (eq (getf identity :profile) :live))
  (check "U0 fresh load generation 0"
         (eql 0 (getf identity :load-generation)))
  (check "U0 fresh mutation generation 0"
         (eql 0 (getf identity :mutation-generation)))
  (check "U0 fresh drift :none" (eq (getf identity :drift) :none))
  (check "U0 fresh suspect nil" (null (getf identity :suspect)))
  (check "U0 loaded is a list" (listp (getf identity :loaded)))
  (check "U0 recipe not truncated"
         (null (getf identity :recipe-truncated-p))))

;;; --- IMAGE-STATUS exposes the same identity plus the core view -------------
(let ((status (probe-status)))
  (check "U0 image-status boot-mode" (member (getf status :boot-mode) '(:source :core)))
  (check "U0 image-status image-id"
         (equal (getf status :image-id) (getf (probe-identity) :image-id)))
  (check "U0 image-status mutation field"
         (eql (getf status :mutation-generation) 0))
  (check "U0 image-status drift field" (eq (getf status :image-drift) :none))
  (check "U0 image-status keeps old :stale boolean"
         (member (getf status :stale) '(t nil)))
  (check "U0 image-status caches a content hash"
         (and (stringp (getf status :current-source-hash))
              (plusp (length (getf status :current-source-hash))))))

;;; --- U1: an eval that is not a definition moves drift only -----------------
(let ((result (probe-eval "(+ 1 2)")))
  (check "U1 arithmetic eval ok" (eq (eikonal.editor.platform::eval-result-status result) :ok))
  (check "U1 arithmetic drift :evals"
         (eq (getf (image-of result) :drift) :evals))
  (check "U1 arithmetic does not bump mutation"
         (eql 0 (getf (image-of result) :mutation-generation))))

;;; --- U1: a definition eval bumps mutation, and the result carries it ------
(let* ((result (probe-eval "(defun image-drift-probe-f (x) (* x 2))"))
       (image (image-of result)))
  (check "U1 defun eval ok" (eq (eikonal.editor.platform::eval-result-status result) :ok))
  (check "U1 defun image has boot-mode"
         (member (getf image :boot-mode) '(:source :core)))
  (check "U1 defun bumps mutation to 1"
         (eql 1 (getf image :mutation-generation)))
  (check "U1 defun drift :evals" (eq (getf image :drift) :evals))
  (check "U1 defun load generation stays 0"
         (eql 0 (getf image :load-generation))))

(check "U1 definition is live" (eql 42 (image-drift-probe-f 21)))

;;; --- U1: LISP-COMPILE is a mutation too (it used to stay generation 0) -----
(let ((row (eikonal.editor.platform:platform-lisp-compile
            "(defun image-drift-probe-g () :compiled)")))
  (check "U1 lisp-compile returns an image"
         (eq (getf (getf row :image) :boot-mode) :source)
         (format nil "~s" (getf row :image)))
  (check "U1 lisp-compile bumps mutation to 2"
         (eql 2 (getf (probe-identity) :mutation-generation)))
  (check "U1 compiled definition is live" (eq :compiled (image-drift-probe-g)))
  (check "U1 lisp-compile drift :evals"
         (eq (getf (probe-identity) :drift) :evals)))

;;; --- U1: checkpoint is explicitly a load recipe ---------------------------
(let ((checkpoint (eikonal.editor.platform:platform-image-checkpoint)))
  (check "U1 checkpoint kind :load-recipe"
         (eq (getf checkpoint :kind) :load-recipe))
  (check "U1 checkpoint restores nothing in-image"
         (equal (getf checkpoint :restores)
                '(:definitions nil :globals nil :buffers nil)))
  (check "U1 checkpoint counts mutations"
         (eql 2 (getf checkpoint :mutation-generation)))
  (check "U1 checkpoint carries identity"
         (stringp (getf (getf checkpoint :image) :image-id))))

;;; --- U1: a timeout leaves a sticky suspect --------------------------------
(let ((result (eikonal.editor.platform:eval-form '(loop) :timeout 1 :thread :worker
                                                        :caller :agent)))
  (check "U1 timeout is a failed result"
         (eq (eikonal.editor.platform::eval-result-status result) :failed))
  (check "U1 timeout code EVAL_TIMEOUT"
         (equal (getf (eikonal.editor.platform:%eval-condition-plist
                       (eikonal.editor.platform::eval-result-condition result))
                      :code)
                "EVAL_TIMEOUT"))
  (let ((identity (probe-identity)))
    (check "U1 timeout sets suspect" (not (null (getf identity :suspect))))
    (check "U1 suspect has a reason"
           (stringp (getf (getf identity :suspect) :reason)))))
(eikonal.editor.platform:platform-note-image-suspect "second reason must not win")
(check "U1 suspect is sticky (first reason kept)"
       (not (search "second reason"
                    (getf (getf (probe-identity) :suspect) :reason))))

;;; --- U1: replay is drift :replay and still counts definition mutations ----
(let* ((session "u0-u1-probe")
       (result (eikonal.editor.platform:eval-session-eval-string
                session "(defun image-drift-probe-h () :replayed)"
                :caller :agent :source :tool :package :cl-user))
       (before (getf (probe-identity) :mutation-generation)))
  (check "U1 replay seed defun ok"
         (eq (eikonal.editor.platform::eval-result-status result) :ok))
  (let ((replay (eikonal.editor.platform:eval-session-replay
                 session :limit 5 :continue-on-error t :approval :session)))
    (check "U1 replay returns ok"
           (eq (getf replay :status) :ok)
           (format nil "~s" (getf replay :status)))
    (check "U1 replay drift :replay"
           (eq (getf (probe-identity) :drift) :replay))
    (check "U1 replay counted a mutation"
           (> (getf (probe-identity) :mutation-generation) before))))

;;; --- U1: generation plist carries the new fields --------------------------
(let ((generation (probe-generation)))
  (check "U1 generation has mutation-generation"
         (integerp (getf generation :mutation-generation)))
  (check "U1 generation has drift"
         (keywordp (getf generation :drift)))
  (check "U1 generation has mutation history count"
         (integerp (getf generation :mutation-history-count))))

(finish "IMAGE-DRIFT")
