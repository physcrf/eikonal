;;; check-prompt-budget.lisp --- EM3: per-step prompt + tool-schema budget.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-prompt-budget.lisp
;;;
;;; Boots one standard deployment without a window, runs one scripted turn and
;;; prints the size of the system prompt and of every tool schema the model gets
;;; each step.  The numbers are chars, not model tokens; they show where the
;;; per-step constant lives (the editor/lisp-inspect merged tools are expected to
;;; dominate).
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-prompt-budget-probe/" (uiop:temporary-directory)))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*)))
(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defclass capture-adapter (eikonal.harness.native.llm:llm-adapter)
  ((last-options :initform nil :accessor capture-adapter-last-options)))
(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter capture-adapter) options &key on-chunk)
  (declare (ignore on-chunk))
  (setf (capture-adapter-last-options adapter) options)
  (vector (list :type :block-start :index 0 :block-type :text)
          (list :type :text-delta :index 0 :text "OK")
          (list :type :block-stop :index 0)
          (list :type :done)))

(defun system-text (options)
  (let ((messages (getf options :messages)))
    (or (loop for message across messages
              when (eq (getf message :role) :system)
                return (with-output-to-string (out)
                         (loop for block across (getf message :content)
                               when (eq (getf block :type) :text)
                                 do (write-string (getf block :text) out))))
        "")))

(defun schema-text (tool)
  "A printable form for one tool definition, or NIL."
  (handler-case (format nil "~s" tool) (error () nil)))

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :repair
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace*) :backend backend)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'capture-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter ctx (list "scenario") adapter)
           (eikonal.chat:chat-backend-send backend session "say OK")
           (let* ((options (capture-adapter-last-options adapter))
                  (prompt (system-text options))
                  (tools (getf options :tools)))
             (format t "~&@@@ PROMPT-CHARS ~d~%" (length prompt))
             (format t "~&@@@ TOOLS-COUNT ~a~%" (if tools (length tools) 0))
             (let ((rows '()) (total 0))
               (loop for tool across (or tools #())
                     for text = (schema-text tool)
                     for size = (if text (length text) 0)
                     do (incf total size)
                        (push (cons (or (getf tool :name)
                                        (and text (subseq text 0 (min 40 (length text)))))
                                    size)
                              rows))
               (format t "~&@@@ TOOL-SCHEMA-CHARS ~d~%" total)
               (dolist (row (sort rows #'> :key #'cdr))
                 (format t "~&@@@ TOOL ~8d  ~a~%" (cdr row) (car row)))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))
(uiop:quit 0)
