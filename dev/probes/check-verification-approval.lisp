;;; check-verification-approval.lisp --- run-test / run-audit / lisp-build 免逐次审批。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-verification-approval.lisp
;;;
;;; 用户 2026-12-10 依次要求（「run-test 需要审批」「run-audit 为什么也需要审批」
;;; 「lisp-build 也需要审批了」）。三者都不是只读工具（起子进程，run-test 的 image
;;; 模式还会把 eikonal.test 装进 live image），所以单独进
;;; +NO-APPROVAL-AGENT-TOOLS+，而不是混进只读名单。这里断言：
;;;   1. trusted 部署：run-test（child/image/无参）、run-audit、lisp-build 都
;;;      :allow（source :routine）；
;;;   2. guarded 部署：三者仍然 :ask；
;;;   3. 动作空间不允许时仍然 :deny（免审批不越过 allow-set）。
;;; 「运行时 dev 档里没有任何工具会弹面板」的整表审计在
;;; check-approval-surface.lisp。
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
  "Run the editor gate; the fallback behaves like the harness safety table
(:unknown tools would ask)."
  (eikonal.chat.harness::%editor-command-gate
   exec
   (lambda () (list :kind :ask :reason "safety table"))))

(defun probe-answer (tool args)
  (probe-gate (probe-exec tool args (format nil "call_~a" tool) (list :agent-probe))))

(defmacro with-guarded (value &body body)
  "Stub GUARDED-AGENT-TRUST-P for the probe (the editor package may not be loaded)."
  `(let ((original (symbol-function
                    'eikonal.chat.harness::guarded-agent-trust-p)))
     (unwind-protect
          (progn
            (setf (symbol-function 'eikonal.chat.harness::guarded-agent-trust-p)
                  (lambda () ,value))
            ,@body)
       (setf (symbol-function 'eikonal.chat.harness::guarded-agent-trust-p)
             original))))

;; trusted 部署：三种例行工具都直接放行。run-test 的 mode 不影响审批门
;; （image 的运行时写闸在 PLATFORM-RUN-TEST-IMAGE 里自己判）。
(with-guarded nil
  (let ((eikonal.chat.harness::*action-space-global*
          (list :mode :runtime-dev
                :allowed '("run-test" "run-audit" "lisp-build"))))
    (dolist (case '(("run-test" ("mode" "child"))
                    ("run-test" ("mode" "image"))
                    ("run-test" ())
                    ("run-audit" ("name" "caret-diagnostics"))
                    ("lisp-build" ("system" "eikonal.editor"))))
      (destructuring-bind (tool args) case
        (let* ((answer (probe-answer tool args))
               (kind (getf answer :kind))
               (source (getf answer :source)))
          (probe-check (format nil "~a ~s 免审批" tool args)
                       (and (eq kind :allow) (eq source :routine))
                       (format nil "answer=~s" answer)))))))

;; guarded 部署：仍然问。
(with-guarded t
  (let ((eikonal.chat.harness::*action-space-global*
          (list :mode :runtime-dev :allowed '("run-test" "run-audit" "lisp-build"))))
    (dolist (case '(("run-test" ("mode" "child"))
                    ("run-audit" ("name" "caret-diagnostics"))
                    ("lisp-build" ("system" "eikonal.editor"))))
      (destructuring-bind (tool args) case
        (let ((answer (probe-answer tool args)))
          (probe-check (format nil "guarded 的 ~a 仍然问" tool)
                       (eq (getf answer :kind) :ask)
                       (format nil "answer=~s" answer)))))))

;; 动作空间不允许时先 deny：免审批不越过 allow-set。
(with-guarded nil
  (let ((eikonal.chat.harness::*action-space-global*
          (list :mode :runtime-dev :allowed '("lisp-inspect"))))
    (dolist (case '(("run-test" ("mode" "child"))
                    ("run-audit" ("name" "caret-diagnostics"))
                    ("lisp-build" ("system" "eikonal.editor"))))
      (destructuring-bind (tool args) case
        (let ((answer (probe-answer tool args)))
          (probe-check (format nil "动作空间外的 ~a 仍然 deny" tool)
                       (eq (getf answer :kind) :deny)
                       (format nil "answer=~s" answer)))))))

(format t "~&@@@ VERIFICATION-APPROVAL：检查数 = ~d，失败数 = ~d~%"
        *probe-checks* *probe-failures*)
(if (zerop *probe-failures*)
    (progn (format t "~&@@@ VERIFICATION-APPROVAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ VERIFICATION-APPROVAL-FAILED~%") (uiop:quit 1)))
