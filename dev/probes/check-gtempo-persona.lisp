;;; check-gtempo-persona.lisp --- GTEMPO expert identity and standard-mode workflow.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-gtempo-persona.lisp
;;;
;;; The GTEMPO persona stays anchored on the current Eikon document, knows the
;;; GTEMPO method family and its common pitfalls, and in :standard gets the
;;; local-project/literature + tool-check workflow.  Other modes keep the base.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-gtempo-persona-probe/" (uiop:temporary-directory)))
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
(let* ((base (eikonal.chat:chat-persona-prefix :gtempo-expert))
       (standard (eikonal.chat:chat-persona-prefix-for-mode
                  :gtempo-expert :standard))
       (runtime (eikonal.chat:chat-persona-prefix-for-mode
                 :gtempo-expert :runtime-dev))
       (physicist (eikonal.chat:chat-persona-prefix-for-mode
                   :theoretical-physicist :standard)))
  (check "GTEMPO 身份存在且指名字段正确"
         (and (eikonal.chat:chat-persona-p :gtempo-expert)
              (equal "gtempo-expert"
                     (eikonal.chat:chat-persona-name :gtempo-expert))
              (equal "GTEMPO expert"
                     (eikonal.chat:chat-persona-label :gtempo-expert))))
  (check "GTEMPO 身份仍以当前 Eikon 文档为工作对象"
         (and (prompt-has "You are a GTEMPO (Grassmann time-evolving matrix product operators) expert working on the current Eikon document."
                          base)
              (prompt-has "The current page is the working object" base)))
  (check "GTEMPO 身份带核心方法与陷阱"
         (and (prompt-has "Feynman-Vernon influence functional" base)
              (prompt-has "Z2 graded GMPS/MPO" base)
              (prompt-has "Infinite GTEMPO" base)
              (prompt-has "second-order Weyl-GTEMPO" base)
              (prompt-has "Grassmann signs and ordering" base)))
  (check "标准模式追加 GTEMPO 项目/文献与工具工作流"
         (and (prompt-has "In standard mode, use the mode's tools as a GTEMPO practitioner"
                          standard)
              (prompt-has "~/Projects/gtempo" standard)
              (prompt-has "~/Nutstore/Literature" standard)
              (prompt-has "lisp-eval or bash" standard)))
  (check "非标准模式不追加标准模式段"
         (and (string= base runtime)
              (null (search "GTEMPO practitioner" runtime))))
  (check "physicist 的标准模式附加段不受影响"
         (and (prompt-has "theorist's scratchpad" physicist)
              (null (search "GTEMPO practitioner" physicist))))
  (check "中文/英文别名解析到 GTEMPO 身份"
         (and (eq :gtempo-expert (eikonal.chat:chat-persona-from-name "GTEMPO专家"))
              (eq :gtempo-expert (eikonal.chat:chat-persona-from-name "gtempo"))))
  (check "标准变体首行不变，状态栏标签仍可反查"
         (let ((first (subseq standard 0 (position #\Newline standard))))
           (and (string= first (subseq base 0 (position #\Newline base)))
                (equal "GTEMPO expert"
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
                 :persona :gtempo-expert)))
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
             (check "标准模式 prompt 同时带 GTEMPO 身份与工作流"
                    (and (prompt-has "You are a GTEMPO (Grassmann time-evolving matrix product operators) expert working on the current Eikon document."
                                     prompt)
                         (prompt-has "In standard mode, use the mode's tools as a GTEMPO practitioner"
                                     prompt)
                         (prompt-has "Work on the user's everyday task inside the editor"
                                     prompt))))
           (eikonal.chat:chat-backend-set-action-space backend :runtime-dev)
           (eikonal.chat:chat-backend-send backend session "say OK again")
           (let ((prompt (system-text (capture-adapter-last-options adapter))))
             (check "切回 runtime-dev 后去掉标准工作流但保留 GTEMPO 身份"
                    (and (prompt-has "You are a GTEMPO (Grassmann time-evolving matrix product operators) expert working on the current Eikon document."
                                     prompt)
                         (null (search "GTEMPO practitioner" prompt))
                         (prompt-has "Before you say a bug is fixed" prompt))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))
(format t "~&@@@ GTEMPO-PERSONA：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
