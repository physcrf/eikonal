;;; check-physicist-persona.lisp --- the theoretical physicist shines in standard mode.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-physicist-persona.lisp
;;;
;;; The persona stays anchored on the current Eikon document, but in :standard it
;;; gets the theorist's standard-mode workflow (tools for checks, model assumptions,
;;; regime checks, then return to the page).  Other persona/mode pairs keep the
;;; base prefix, and the first line stays the same for the status-bar label.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-physicist-persona-probe/" (uiop:temporary-directory)))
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

;; These identities are personal, not part of the default registry.
(let ((personal (merge-pathnames ".eikonal.d/personas.lisp" (user-homedir-pathname))))
  (when (probe-file personal)
    (load personal)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun prompt-has (needle prompt)
  (and (search needle prompt) t))

;;; --- pure persona selection ---
(let* ((base (eikonal.chat:chat-persona-prefix :theoretical-physicist))
       (standard (eikonal.chat:chat-persona-prefix-for-mode
                  :theoretical-physicist :standard))
       (runtime (eikonal.chat:chat-persona-prefix-for-mode
                 :theoretical-physicist :runtime-dev))
       (math (eikonal.chat:chat-persona-prefix :mathematician))
       (math-standard (eikonal.chat:chat-persona-prefix-for-mode
                       :mathematician :standard)))
  (check "physicist 仍以当前 Eikon 文档为工作对象"
         (and (prompt-has "You are a theoretical physicist working on the current Eikon document."
                          base)
              (prompt-has "The current page is the working object" base)))
  (check "标准模式追加理论物理工作流"
         (and (prompt-has "In standard mode, use the mode's tools as a theorist's scratchpad"
                          standard)
              (prompt-has "lisp-eval or bash" standard)
              (prompt-has "Return to the current page" standard)))
  (check "非标准模式不追加标准模式段"
         (and (string= base runtime)
              (null (search "theorist's scratchpad" runtime))))
  (check "mathematician 不受影响"
         (and (string= math math-standard)
              (null (search "theorist's scratchpad" math-standard))))
  (check "标准变体首行不变，状态栏标签仍可反查"
         (let ((first (subseq standard 0 (position #\Newline standard))))
           (and (string= first (subseq base 0 (position #\Newline base)))
                (equal "theoretical physicist"
                       (eikonal.chat:chat-persona-label-for-prefix standard))))))

;;; --- the harness prompt follows the mode with the selected persona ---
(defclass capture-adapter (eikonal.harness.native.llm:llm-adapter)
  ((last-options :initform nil :accessor capture-adapter-last-options)))

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter capture-adapter) options &key on-chunk)
  (declare (ignore on-chunk))
  (setf (capture-adapter-last-options adapter) options)
  (vector (list :type :block-start :index 0 :block-type :text)
          (list :type :text-delta :index 0 :text "OK")
          (list :type :block-end :index 0 :block (list :type :text :text "OK"))
          (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
          (list :type :finish :reason (list :kind :stop))))

(defun message-text (message)
  (let ((content (eikonal.harness.native.llm:message-content message)))
    (with-output-to-string (out)
      (loop for block across content
            do (let ((text (getf block :text)))
                 (when (stringp text) (write-string text out)))))))

(defun system-text (options)
  (let ((messages (getf options :messages)))
    (or (loop for message across messages
              when (eq (eikonal.harness.native.llm:message-role message) :system)
                return (message-text message))
        "")))

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :standard
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace*)
                 :backend backend
                 :persona :theoretical-physicist)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment
                   backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'capture-adapter)))
           (eikonal.harness.native.llm:llm-register-adapter
            ctx (list "scenario") adapter)
           (eikonal.chat:chat-backend-send backend session "say OK")
           (let ((prompt (system-text (capture-adapter-last-options adapter))))
             (check "标准模式的 prompt 同时带 physicist 身份与标准工作流"
                    (and (prompt-has "You are a theoretical physicist working on the current Eikon document."
                                     prompt)
                         (prompt-has "In standard mode, use the mode's tools as a theorist's scratchpad"
                                     prompt)
                         (prompt-has "Work on the user's everyday task inside the editor"
                                     prompt))))
           (eikonal.chat:chat-backend-set-action-space backend :runtime-dev)
           (eikonal.chat:chat-backend-send backend session "say OK again")
           (let ((prompt (system-text (capture-adapter-last-options adapter))))
             (check "切回 runtime-dev 后去掉标准工作流但保留 physicist 身份"
                    (and (prompt-has "You are a theoretical physicist working on the current Eikon document."
                                     prompt)
                         (null (search "theorist's scratchpad" prompt))
                         (prompt-has "Before you say a bug is fixed" prompt))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))
(format t "~&@@@ PHYSICIST-PERSONA：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
