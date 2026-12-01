;;; run.lisp --- AE1 tool-level agent eval runner (manual, not make test).
;;;
;;;   make agent-eval
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/agent-eval/run.lisp
;;;
;;; One offscreen frame, no model, no network: the suite calls the same
;;; PLATFORM-QUERY ops the agent tools call and asserts the tool-level outcome.
;;; Failure prints `@@@ 失败 <task> <detail>` and exits non-zero.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root* (merge-pathnames "../../"
                                      (uiop:pathname-directory-pathname
                                       *load-truename*)))
(defparameter *state* (merge-pathnames "_eikonal-fasl/agent-eval-state/" *root*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_EVAL_LOG") "0"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(load (merge-pathnames "suite.lisp" *load-truename*))

(uiop:quit (if (eikonal.agent-eval:run-suite) 0 1))
