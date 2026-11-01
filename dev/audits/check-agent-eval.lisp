;;; Tier A 评测：脚本驱动的平台任务（无模型、确定性、可进 CI）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-agent-eval.lisp
;;;
;;; 每项任务在真实离屏 frame 上执行，断言**平台状态**（文档文本、模式、选区、
;;; 文档摘要、错误码），不断言模型输出。任务表与指纹落一份 JSONL，供 Tier B 沿用同一
;;; 记录格式（见 eikonal.harness 的 docs/platform-introspection-plan.md §6）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.harness.util.crypto" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 指纹与记录
;;; ---------------------------------------------------------------------------

(defparameter *eval-tools*
  '("editor-buffers" "editor-read" "editor-write" "editor-commands" "editor-command"
    "editor-where-is" "editor-mode" "editor-modes" "editor-selection"
    "editor-node-at-point" "editor-document" "editor-page" "editor-call-command"
    "editor-undo" "editor-redo" "lisp-describe" "lisp-arglist" "lisp-callers"
    "lisp-macroexpand" "lisp-class" "lisp-system" "lisp-compile" "lisp-eval"
    "lisp-load-system" "lisp-load-file" "lisp-generation"))

(defparameter *eval-whitelist*
  '("undo" "redo" "comment-line" "uncomment-line" "toggle-read-only" "set-mode"
    "split-window" "delete-window" "delete-other-windows"
    "toggle-main-document-surface" "save-buffer" "revert-buffer"
    "chat-interrupt" "new-chat"))

(defun eval-fingerprint ()
  (let ((canonical (format nil "api=~a;tools=~{~a~^,~};whitelist=~{~a~^,~}"
                           (eikonal.package:runtime-api-version)
                           (sort (copy-list *eval-tools*) #'string-lessp)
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
    (format out "{\"task\":\"~a\",\"tier\":\"A\",\"pass\":~a,\"fingerprint\":\"~a\"}~%"
            task (if pass "true" "false") (eval-fingerprint)))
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

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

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
             (let ((buffer (eikonal.base:make-empty-standard-buffer))
                   (object (list :object)))
               (eikonal.text.editing:insert-items
                (eikonal.text.editing:point buffer) (list #\h #\e object))
               (handler-case
                   (progn (eikonal.editor.base::apply-editor-text-edit
                           buffer (format nil "e~a" object) "X")
                          nil)
                 (error () t)))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(let ((passed (count-if #'second *eval-results*))
      (total (length *eval-results*)))
  (format t "~&@@@ 评测指纹 = ~a~%" (eval-fingerprint))
  (format t "~&@@@ 任务 = ~d，通过 = ~d，记录 = ~a~%"
          total passed (namestring (eval-record-path))))

(unless (report-audit :label "Tier A 评测")
  (uiop:quit 1))
(format t "~&@@@ AGENT-EVAL-OK~%")
(finish-output)
(uiop:quit 0)
