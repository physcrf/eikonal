;;; check-read-only-approval.lisp --- 只读 live-image 工具免审批。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-read-only-approval.lisp
;;;
;;; 用户 2026-12-10：editor 免审批之后，lisp-inspect 仍然弹审批。它是只读的
;;; （describe/apropos/find-definition/state/tool-surface/system/image-status/
;;; inspect/debug-report/session/transcript/checkpoint/stale/source-*），
;;; 不该走 safety 表的 :unknown → :ask。这里把下一个 listener 模拟成 safety 表
;;; 的 :ask，断言只读工具直接 :allow，写入口仍然 :ask。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *probe-failures* 0)
(defvar *probe-checks* 0)

(defun probe-check (name ok &optional detail)
  (incf *probe-checks*)
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail)
  (unless ok (incf *probe-failures*)))

(defun probe-exec (name args call-id agent)
  "The EXECUTION object native.tools hands a pre-execute listener."
  (eikonal.harness.native.tools:execution-from-plist
   (list :name name :call-id call-id :arguments args :agent agent)))

(defun probe-gate (exec)
  "Run the editor gate with a fallback that behaves like the harness safety
table: :unknown tools would ask."
  (eikonal.chat.harness::%editor-command-gate
   exec
   (lambda () (list :kind :ask :reason "safety table"))))

(defun probe-allow-p (answer)
  (and (eq (getf answer :kind) :allow)
       (eq (getf answer :source) :read-only)))

;; 部署闸：门禁探针里没有编辑器包时 gate 把它当开着；有包时显式打开。
(let ((package (find-package "EIKONAL.EDITOR.BASE")))
  (when package
    (set (intern "*PLATFORM-RUNTIME-WRITE-ENABLED*" package) t)))

(let ((agent (list :agent-read))
      (eikonal.chat.harness::*action-space-global*
        (list :mode :runtime-dev
              :allowed '("lisp-inspect" "lisp-project" "lisp-system" "lisp-stale"))))
  (dolist (case '(("lisp-inspect" ("op" "describe" "name" "car"))
                  ("lisp-inspect" ("op" "tool-surface"))
                  ("lisp-inspect" ("op" "checkpoint"))
                  ("lisp-project" ("query" "systems"))
                  ("lisp-system" ())
                  ("lisp-stale" ())))
    (destructuring-bind (tool args) case
      (let ((answer (probe-gate (probe-exec tool args
                                            (format nil "call_~a" tool)
                                            agent))))
        (probe-check (format nil "~a 只读放行" tool)
                     (probe-allow-p answer)
                     (format nil "answer=~s" answer))))))

;; 写入口不能被这条放宽带走。
(let ((agent (list :agent-write))
      (eikonal.chat.harness::*action-space-global*
        (list :mode :runtime-dev
              :allowed '("lisp-eval" "lisp-source" "lisp-build"))))
  (dolist (case '(("lisp-eval" ("form" "(+ 1 2)"))
                  ("lisp-source" ("op" "replace-form"
                                  "path" "/tmp/x.lisp"
                                  "new-text" "(defun x () 1)"))
                  ("lisp-build" ("system" "eikonal.editor"))))
    (destructuring-bind (tool args) case
      (let ((answer (probe-gate (probe-exec tool args
                                            (format nil "call_~a" tool)
                                            agent))))
        (probe-check (format nil "~a 仍然问" tool)
                     (eq (getf answer :kind) :ask)
                     (format nil "answer=~s" answer))))))

;; editor 族仍然放行（已有行为，防止本次分支顺序把它挤掉）。
(let* ((eikonal.chat.harness::*action-space-global*
         (list :mode :editor-act :allowed '("editor")))
       (answer (probe-gate (probe-exec "editor" '("op" "buffers")
                                       "call_editor" (list :agent-editor)))))
  (probe-check "editor 仍然放行"
               (eq (getf answer :kind) :allow)
               (format nil "answer=~s" answer)))

(format t "~&@@@ READ-ONLY-APPROVAL：检查数 = ~d，失败数 = ~d~%"
        *probe-checks* *probe-failures*)
(if (zerop *probe-failures*)
    (progn (format t "~&@@@ READ-ONLY-APPROVAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ READ-ONLY-APPROVAL-FAILED~%") (uiop:quit 1)))
