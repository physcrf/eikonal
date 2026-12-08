;;; check-agent-session.lisp --- AS1 manual probe (not part of make test).
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-agent-session.lisp
;;;
;;; Covers the AS1 exit criteria:
;;;   1. `(in-package ...)` in one eval persists to the next eval in the session;
;;;   2. another session is still in CL-USER;
;;;   3. eval-batch threads the package and the definition lands in the target package;
;;;   4. reset returns to CL-USER and the transcript keeps a :reset marker;
;;;   5. transcript form/status/package match the shared eval log;
;;;   6. lisp-state read through the editor bridge sees document/buffer/view.
;;;
;;; Exits 0 with `@@@ AGENT-SESSION-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root* (merge-pathnames "../../"
                                      (uiop:pathname-directory-pathname
                                       *load-truename*)))
(defparameter *state* (merge-pathnames "as1-probe-state/" *root*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_EVAL_LOG") "1"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun query (op args)
  (eikonal.editor.platform:platform-query op args))

(defun eval-in (session form)
  (query :lisp-eval (list :form form :session-id session :approval :ask)))

;;; --- 1. package persists in one session -------------------------------------
(check "1a in-package form evaluates"
       (eq (getf (eval-in "chat:probe-a" "(in-package :eikonal.editor.base)") :status)
           :ok))
(check "1 package persists to the next eval"
       (equal (getf (eval-in "chat:probe-a" "(package-name *package*)") :package)
              "EIKONAL.EDITOR.BASE"))

;;; --- 2. a different session does not inherit the package --------------------
(check "2 another session stays in CL-USER"
       (equal (getf (eval-in "chat:probe-b" "(package-name *package*)") :package)
              "COMMON-LISP-USER"))

;;; --- 3. eval-batch threads the package -------------------------------------
(let ((row (query :eval-batch
                  (list :forms #("(in-package :eikonal.editor.base)"
                                 "(defun as1-probe-symbol () :as1-ok)")
                        :session-id "chat:probe-c"
                        :approval :ask))))
  (check "3 eval-batch succeeds" (eq (getf row :status) :ok))
  (check "3 batch ends in the target package"
         (equal (getf row :package) "EIKONAL.EDITOR.BASE"))
  (check "3 definition landed in the target package"
         (fboundp (find-symbol "AS1-PROBE-SYMBOL" :eikonal.editor.base)))
  (check "3 the definition still evaluates after the batch"
         (search "AS1-OK"
                 (getf (eval-in "chat:probe-c" "(as1-probe-symbol)") :printed))))

;;; --- 4. reset: package, history, transcript marker -------------------------
(let ((row (query :lisp-session-reset (list :session-id "chat:probe-a"))))
  (check "4 reset answers ok" (eq (getf row :status) :ok))
  (check "4 reset clears history"
         (eq (getf (query :lisp-session (list :session-id "chat:probe-a"))
                   :history-count)
             0)))
(check "4 package is back to CL-USER after reset"
       (equal (getf (eval-in "chat:probe-a" "(package-name *package*)") :package)
              "COMMON-LISP-USER"))
(let ((row (query :lisp-transcript (list :session-id "chat:probe-a" :limit 10))))
  (check "4 transcript keeps a :reset marker"
         (loop for entry in (getf row :entries)
               thereis (eq (getf entry :status) :reset))))

;;; --- 5. transcript agrees with the shared eval log -------------------------
(let* ((form "(list :as1-check 5)")
       (row (eval-in "chat:probe-e" form))
       (transcript (getf (query :lisp-transcript
                                (list :session-id "chat:probe-e"))
                         :entries))
       (entry (find form transcript :key (lambda (item) (getf item :form))
                                 :test #'equal))
       (log (find form (eikonal.editor.platform:eval-log-entries :limit 100)
                  :key (lambda (item) (getf item :form))
                  :test #'equal :from-end t)))
  (check "5 the eval succeeded" (eq (getf row :status) :ok))
  (check "5 transcript has the form" entry)
  (check "5 transcript form/status/package match eval-log"
         (and entry log
              (equal (getf entry :form) (getf log :form))
              (eq (getf entry :status) (getf log :status))
              (equal (getf entry :package) (getf log :package)))
         (format nil "transcript=~s log=~s" entry log)))

;;; --- 6. lisp-state through the bridge (frame-local, agent path) ------------
(defparameter *probe-file* (merge-pathnames "as1-probe.txt" *state*))
(with-open-file (out *probe-file* :direction :output :if-exists :supersede
                                    :external-format :utf-8)
  (write-line "as1 probe" out))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal as1 probe"))

(unwind-protect
     (progn
       (unless (wait-until (lambda () (and *frame*
                                           (eikonal.editor.api:editor-window *frame*))))
         (error "离屏 frame 没有起来"))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *probe-file*)))
       (sleep 0.3)
       (setf eikonal.chat:*editor-bridge*
             (eikonal.editor.base::editor-bridge-for-frame *frame*))
       (check "6 :lisp-state is in the frame-local op set"
              (eikonal.editor.platform:platform-frame-local-op-p :lisp-state))
       (let ((row (eikonal.chat:editor-query :lisp-state '())))
         (check "6 lisp-state reads document/buffer/view through the bridge"
                (and row
                     (or (getf row :document)
                         (getf row :buffer)
                         (getf row :view)))
                (format nil "~s" row))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors
      (eikonal.clim:disown-frame (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ AGENT-SESSION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ AGENT-SESSION-FAILED~%") (uiop:quit 1)))
