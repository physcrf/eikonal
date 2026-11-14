;;; Tier A 评测：脚本驱动的平台任务（无模型、确定性、可进 CI）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-agent-eval.lisp
;;;
;;; 每项任务在真实离屏 frame 上执行，断言**平台状态**（文档文本、模式、选区、
;;; 文档摘要、错误码），不断言模型输出。任务表与指纹落一份 JSONL，供 Tier B 沿用同一
;;; 记录格式（见 eikonal.harness 的 docs/platform-introspection-plan.md §6）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t)
  (ql:quickload "eikonal.harness.util.crypto" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 指纹与记录
;;; ---------------------------------------------------------------------------

;;; AM1：四档工具表（§3.1）。指纹按**该模式**的工具表算，所以不同模式指纹不同。
(defparameter *eval-mode-tools*
  '((:editor-read
     "editor-buffers" "editor-read" "editor-commands" "editor-command"
     "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
     "editor-node-at-point" "editor-document" "editor-page")
    (:editor-act
     "editor-buffers" "editor-read" "editor-commands" "editor-command"
     "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
     "editor-node-at-point" "editor-document" "editor-page"
     "editor-edit" "editor-call-command" "editor-undo" "editor-redo")
    (:runtime-read
     "editor-buffers" "editor-read" "editor-commands" "editor-command"
     "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
     "editor-node-at-point" "editor-document" "editor-page"
     "lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
     "lisp-class" "lisp-system" "lisp-generation" "image-status" "inspect"
     "eval-log")
    (:runtime-dev
     "editor-buffers" "editor-read" "editor-commands" "editor-command"
     "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
     "editor-node-at-point" "editor-document" "editor-page"
     "editor-edit" "editor-call-command" "editor-undo" "editor-redo"
     "lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
     "lisp-class" "lisp-system" "lisp-generation" "image-status" "inspect"
     "eval-log" "lisp-compile" "lisp-eval" "eval-batch" "lisp-load-system"
     "lisp-load-file" "lisp-build" "run-audit" "run-test" "eval")))

(defvar *eval-mode* :editor-act
  "当前任务所属的动作空间档；指纹与每条记录都带它。")

(defparameter *eval-whitelist*
  '("undo" "redo" "comment-line" "uncomment-line" "toggle-read-only" "set-mode"
    "split-window" "delete-window" "delete-other-windows"
    "toggle-main-document-surface" "save-buffer" "revert-buffer"
    "chat-interrupt" "new-chat"))

(defun eval-fingerprint (&optional (mode *eval-mode*))
  "Tier A 指纹：api + space + 该模式的工具表 + 白名单。

工具表按模式算，所以 editor-read / editor-act / runtime-read / runtime-dev 的指纹
两两不同；旧基线（45/45、14/18 那些）没有 space 这一项，**作废**，不可与新数比较。"
  (let ((canonical (format nil "api=~a;space=~a;tools=~{~a~^,~};whitelist=~{~a~^,~}"
                           (eikonal.package:runtime-api-version)
                           (string-downcase (symbol-name mode))
                           (sort (copy-list (cdr (assoc mode *eval-mode-tools*)))
                                 #'string-lessp)
                           (sort (copy-list *eval-whitelist*) #'string-lessp))))
    (eikonal.harness.util.crypto:sha256-hex canonical)))

(defparameter *eval-results* '())

(defvar *eval-record-file* nil)

(defun eval-record-path ()
  (or *eval-record-file*
      (setf *eval-record-file*
            (merge-pathnames (format nil "eikonal-tier-a-~a.jsonl"
                                     (get-universal-time))
                             (uiop:temporary-directory)))))

(defun eval-record (task pass)
  (push (list task pass) *eval-results*)
  (with-open-file (out (eval-record-path) :direction :output
                                          :if-exists :append
                                          :if-does-not-exist :create)
    (format out "{\"task\":\"~a\",\"tier\":\"A\",\"mode\":\"~a\",\"pass\":~a,\"fingerprint\":\"~a\"}~%"
            task (string-downcase (symbol-name *eval-mode*))
            (if pass "true" "false") (eval-fingerprint)))
  pass)

(defun eval-task (task thunk)
  (let ((pass (handler-case (and (funcall thunk) t) (error () nil))))
    (eval-record task pass)
    (check task pass)))

;;; ---------------------------------------------------------------------------
;;; 真实离屏 frame
;;; ---------------------------------------------------------------------------

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "agent-eval-tier-a")

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled))))

(defun page-buffer ()
  (ignore-errors (eikonal.editor.base::editor-page-buffer *frame*)))

(defun buffer-text ()
  (let ((buffer (page-buffer)))
    (and buffer (ignore-errors (eikonal.base:buffer-text buffer)))))

(defun command (name args)
  (eikonal.api:platform-call-command name args :frame *frame*))

(defun refused-code (thunk code)
  (handler-case
      (progn (funcall thunk) nil)
    (error (condition)
      (and (search code (princ-to-string condition)) t))))

(defun ensure-content ()
  (let ((buffer (page-buffer)))
    (when (and buffer (zerop (length (or (buffer-text) ""))))
      (eikonal.editor.base:insert-document buffer (list "hello eval")))
    buffer))

;;; ---------------------------------------------------------------------------
;;; 任务
;;; ---------------------------------------------------------------------------

(eval-task "A01 命令清单可列"
           (lambda ()
             (> (length (eikonal.api:platform-commands)) 50)))

(eval-task "A02 键位反查"
           (lambda ()
             (string= "find-file"
                      (getf (eikonal.api:platform-where-is "C-x C-f") :command))))

(eval-task "A03 非白名单命令被拒（错误码）"
           (lambda ()
             (refused-code (lambda () (command "find-file" '()))
                           "COMMAND_NOT_AGENT_CALLABLE")))

(eval-task "A04 缺参数被拒（错误码）"
           (lambda ()
             (refused-code (lambda () (command "set-mode" '()))
                           "COMMAND_ARGS_MISSING")))

(eval-task "A05 macroexpand 有展开结果"
           (lambda ()
             (let ((row (eikonal.api:platform-lisp-macroexpand "(when x 1)")))
               (and row (getf row :expanded-p)
                    (search "IF" (getf row :expanded))))))

(eval-task "A06 节点查询"
           (lambda ()
             (let* ((document (eikonal.document:make-text-document "abc"))
                    (node (eikonal.api:platform-node-at document 0 0)))
               (and node (getf node :kind)))))

(eval-task "A07 选区查询形状"
           (lambda ()
             (let ((row (eikonal.api:platform-selection *frame*)))
               (and row (listp (getf row :point))
                    (= 2 (length (getf row :point)))))))

(eval-task "A08 文档摘要与节点"
           (lambda ()
             (ensure-content)
             (let ((summary (eikonal.api:platform-document-summary
                             (eikonal.editor.base::platform-current-document *frame*))))
               (and summary (> (getf summary :nodes) 0)))))

(eval-task "A09 运行时 describe"
           (lambda ()
             (eq :function
                 (getf (eikonal.api:platform-lisp-describe "car") :kind))))

(eval-task "A10 运行时写默认关"
           (lambda ()
             (refused-code (lambda () (eikonal.api:platform-lisp-eval "(+ 1 2)"))
                           "RUNTIME_COMPILE_REFUSED")))

(eval-task "A11 对象缓冲区拒绝跨对象的替换"
           (lambda ()
             (let ((buffer (eikonal.base:make-text-buffer-from-string "he"))
                   (object (list :object)))
               (eikonal.document:document-insert
                buffer (eikonal.document:document-end-position buffer)
                (list (eikonal.document:make-inline-object object)))
               (eikonal.document:document-insert
                buffer (eikonal.document:document-end-position buffer)
                (list (eikonal.document:make-text-run "llo")))
               (handler-case
                   (progn (eikonal.editor.base::apply-editor-text-edit
                           buffer "hello" "HELLO")
                          nil)
                 (error () t)))))

;;; ---------------------------------------------------------------------------
;;; 动作空间模式（AM1）：每个模式至少一条 Tier A 任务
;;; ---------------------------------------------------------------------------
;;; 用的是真实的 minimal 树 + 真实的 %INSTALL-EDITOR-TOOLS + 真实的 restrict；
;;; 断言的是 agent 作用域里「模型能看见什么」「隐藏的名字调用得到什么」。

(defparameter *all-platform-tools*
  (remove-duplicates (loop for entry in *eval-mode-tools* append (cdr entry))
                     :test #'equal))

(defun eval-mode-visible (registry agent)
  "AGENT 作用域里可见的平台工具名（不含 harness 自带的 bash/read/write）。"
  (remove-if-not (lambda (name) (member name *all-platform-tools* :test #'equal))
                 (mapcar #'car
                         (eikonal.harness.core.tools::tool-view-visible
                          (eikonal.harness.core.tools::view registry agent)))))

(defun eval-mode-call (registry agent name)
  "以 AGENT 的身份调用 NAME，返回结果文本。"
  (princ-to-string
   (eikonal.harness.core.tools:tool-runtime-execute
    registry
    (list :call-id (format nil "eval-mode-~a" name)
          :name name
          :arguments eikonal.harness.util.json:+empty-object+
          :agent agent
          :signal (eikonal.harness.util.timeout:make-abort-signal)))))

(defun eval-mode-hidden-tool (mode)
  "该模式用来证明「隐藏」的工具名；:runtime-dev 没有隐藏的平台工具，给 NIL。"
  (case mode
    ((:editor-read :editor-act) "lisp-describe")
    (:runtime-read "editor-edit")
    (t nil)))

;; 这个进程没有编辑器窗（Tier A 的 frame 任务走平台 API，不走编辑器桥），但模式树里的
;; 平台工具只有在桥「开着」时才注册。装一个假桥：注册口径与真实窗口一致，查询不执行。
(setf eikonal.chat:*editor-bridge*
      (eikonal.chat:make-editor-bridge
       :list-buffers (lambda () '())
       :read-buffer (lambda (name) (declare (ignore name)) nil)
       :current-buffer (lambda () nil)
       :query (lambda (op args) (declare (ignore op args)) nil)))

(dolist (mode '(:editor-read :editor-act :runtime-read :runtime-dev))
  (let ((*eval-mode* mode))
    (let* ((config (eikonal.harness.boot.minimal:resolve-config
                    (list :workspace "/tmp")))
           (path nil)
           (ctx nil))
      (multiple-value-setq (ctx path)
        (eikonal.harness.boot.minimal:boot-tree config))
      (unwind-protect
           (let* ((names (eikonal.chat.harness::%install-editor-tools ctx))
                  (dispose (eikonal.chat.harness::install-action-space-restriction
                            ctx mode names)))
             (unwind-protect
                  (let ((registry
                          (cordis:context-get
                           ctx eikonal.harness.core.tools:+tool-runtime-service-name+)))
                    (multiple-value-bind (agent id agent-dispose)
                        (eikonal.harness.boot.turn:create-agent ctx config "/tmp")
                      (declare (ignore id))
                      (unwind-protect
                           (progn
                             (eval-task
                              (format nil "M-~a visible tool set matches the contract" mode)
                              (lambda ()
                                (let ((expected (sort (copy-list
                                                       (cdr (assoc mode *eval-mode-tools*)))
                                                      #'string-lessp))
                                      (actual (sort (copy-list
                                                     (eval-mode-visible registry agent))
                                                    #'string-lessp)))
                                  (equal expected actual))))
                             (when (eval-mode-hidden-tool mode)
                               (eval-task
                                (format nil "M-~a hidden tool is UNKNOWN_TOOL" mode)
                                (lambda ()
                                  (search "UNKNOWN_TOOL"
                                          (eval-mode-call registry agent
                                                          (eval-mode-hidden-tool mode))))))
                             ;; runtime-dev 是唯一显式开启写运行时的档；开
                             ;; 着也仍然逐次审批：没有审批人时调用被拒。
                             (when (eq mode :runtime-dev)
                               (eval-task
                                "M-runtime-dev lisp-eval refused without an approver"
                                (lambda ()
                                  ;; LV1：部署闸关着时 gate 直接拒绝、不弹审批；这条要测
                                  ;; 的是「没有审批人」那一支，所以把闸打开再调。
                                  (let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
                                    (unwind-protect
                                         (progn
                                           (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
                                           (search "继续吗"
                                                   (eval-mode-call registry agent "lisp-eval")))
                                      (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")
                                            (or old "")))))))
                             ;; editor-act 下全部 12 个 lisp-*/写工具都不可见。
                             (when (eq mode :editor-act)
                               (eval-task
                                "M-editor-act has none of the runtime tools visible"
                                (lambda ()
                                  (null (intersection
                                         (eval-mode-visible registry agent)
                                         (list "lisp-describe" "lisp-arglist"
                                               "lisp-callers" "lisp-macroexpand"
                                               "lisp-class" "lisp-system"
                                               "lisp-generation" "lisp-compile"
                                               "lisp-eval" "lisp-load-system"
                                               "lisp-load-file" "lisp-build"
                                               "run-audit")
                                         :test #'equal))))))
                        (funcall agent-dispose)))
                    (funcall dispose)))
        (eikonal.harness.boot.minimal:dispose-tree ctx path))))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(let ((passed (count-if #'second *eval-results*))
      (total (length *eval-results*)))
  (format t "~&@@@ 评测指纹 = ~a~%" (eval-fingerprint))
  ;; 四档指纹样例：space 与工具表都不同，所以两两不同。
  (dolist (mode '(:editor-read :editor-act :runtime-read :runtime-dev))
    (format t "~&@@@ 指纹 ~a = ~a~%" mode (eval-fingerprint mode)))
  (format t "~&@@@ 任务 = ~d，通过 = ~d，记录 = ~a~%"
          total passed (namestring (eval-record-path))))

(unless (report-audit :label "Tier A 评测")
  (uiop:quit 1))
(format t "~&@@@ AGENT-EVAL-OK~%")
(finish-output)
(uiop:quit 0)
