;;; check-document-mode.lisp --- EM2 P1: the :document product action space.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-document-mode.lisp
;;;
;;; 产品文档档：只给 editor / editor-present / editor-act 三个平台工具，并把
;;; bash/write/edit/apply_patch/pty 这些 harness 写/执行面藏掉；read/grep/glob 留着。
;;; 模式 prompt 也换掉：不再讲 lisp-inspect/run-probe/父红头绿，改成 document
;;; transaction、revision、undo、save 的完成定义。
;;;
;;; 无窗口部署（headless）：editor 工具因没有 bridge 不注册，但 allow 集与 deny 仍可测。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-document-mode-probe/" (uiop:temporary-directory)))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*)))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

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
                               :action-space :document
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
           (let* ((prompt (system-text (capture-adapter-last-options adapter)))
                  (agent (gethash session
                                  (eikonal.chat.harness:harness.chat.backend.agents backend)))
                  (visible (eikonal.chat.harness::agent-visible-tool-names agent))
                  (allowed (eikonal.chat.harness::action-space-allowed-tools :document)))
             (format t "~&@@@ prompt length: ~d~%" (length prompt))
             (check "document 身份在 prompt 里"
                    (and (search "You are Eikonal's document assistant" prompt) t))
             (check "document 档的 persona 不是开发档默认"
                    (and (search "careful writing and document assistant" prompt)
                         (null (search "Eikonal engineer developing the Eikonal editor itself"
                                       prompt))
                         (null (search "Lisp master working on Eikonal development"
                                       prompt))
                         t))
             (check "document 路由在 prompt 里"
                    (and (search "Work on the user's current page" prompt) t))
             (check "不再有自开发的 Route by question type"
                    (null (search "Route by question type" prompt)))
             (check "完成定义是 revision/undo/save，不是父红头绿"
                    (and (search "The page/buffer text really changed" prompt)
                         (null (search "parent commit or OLD_*" prompt))
                         t))
             (check "平台 allow 集只有三个文档工具"
                    (equal (sort (copy-list allowed) #'string<)
                           (sort (list "editor" "editor-act" "editor-present") #'string<)))
             (check "editor 在 allow 集，lisp-eval 不在"
                    (and (eikonal.chat.harness::action-space-tool-allowed-p agent "editor")
                         (not (eikonal.chat.harness::action-space-tool-allowed-p
                               agent "lisp-eval"))))
             (check "bash/write/edit/apply_patch 已从可见工具面藏掉"
                    (and visible
                         (not (member "bash" visible :test #'string=))
                         (not (member "write" visible :test #'string=))
                         (not (member "edit" visible :test #'string=))
                         (not (member "apply_patch" visible :test #'string=))
                         t)
                    (format nil "visible=~s" visible))
             (check "read/grep/glob 仍可见（读文件无害）"
                    (and (member "read" visible :test #'string=)
                         (member "grep" visible :test #'string=)
                         (member "glob" visible :test #'string=)))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session)))))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ DOCUMENT-MODE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
