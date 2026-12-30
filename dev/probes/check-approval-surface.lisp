;;; check-approval-surface.lisp --- runtime-dev 档里没有工具会弹审批面板。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-approval-surface.lisp
;;;
;;; 这是一张整表审计，不是单点回归：2026-12-10 用户连续报了 run-test、
;;; run-audit、lisp-build 三个「为什么还要审批」，说明靠逐个加白名单会漏。
;;; 这里遍历 +ACTION-SPACE-* 定义的全部 21 个 runtime-dev 工具，走真实的
;;; %EDITOR-COMMAND-GATE + answer-approval-request 路径，断言：
;;;
;;;   * trusted 部署里没有任何一个工具真的把问题送到界面（prompt 计数为 0）；
;;;   * 只读 / editor / 例行工具走 :allow，live 写走 gate :ask 但 answerer
;;;     自动放行（不弹面板）；
;;;   * 新增工具如果掉进 safety 表的 :unknown → :ask，这张表会红，作者必须
;;;     显式决定它归哪一类（或把它加进 +NO-APPROVAL-AGENT-TOOLS+）。
;;;
;;; 已知不覆盖：`editor-act {op:"call-command"}` 按命令元数据决定，需要真实编辑器
;;; 桥；它不在本表里（上面的 editor-act 用一个普通 op 走 editor 族放行）。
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
  (eikonal.harness.native.tools:execution-from-plist
   (list :name name :call-id call-id :arguments args :agent agent)))

(defun probe-gate (exec)
  (eikonal.chat.harness::%editor-command-gate
   exec (lambda () (list :kind :ask :reason "safety table"))))

;;; 每个 runtime-dev 工具的**代表调用**。merged 工具要带真实的 op：审批按
;;; %EFFECTIVE-LIVE-TOOL 映射出的原工具名判（lisp-load {op:"compile"} →
;;; lisp-compile），不带 op 测不到那条路。
(defparameter *cases*
  '(("editor" ("op" "buffers"))
    ("editor-present" ())
    ("editor-act" ("op" "edit"))
    ("lisp-inspect" ("op" "describe" "name" "car"))
    ("lisp-arglist" ())
    ("lisp-callers" ("name" "car"))
    ("lisp-macroexpand" ("form" "(+ 1 2)"))
    ("lisp-class" ("name" "standard-object"))
    ("lisp-who-binds" ("name" "x"))
    ("lisp-who-sets" ("name" "x"))
    ("lisp-generation" ())
    ("eval-log" ())
    ("lisp-disassemble" ("name" "car"))
    ("lisp-project" ("query" "systems"))
    ("lisp-eval" ("form" "(+ 1 2)"))
    ("lisp-load" ("op" "compile" "system" "eikonal.editor"))
    ("lisp-source" ("op" "replace-form"
                    "path" "/tmp/x.lisp"
                    "new-text" "(defun x () 1)"))
    ("lisp-build" ("system" "eikonal.editor"))
    ("run-audit" ("name" "caret-diagnostics"))
    ("run-test" ("mode" "child"))
    ;; EM3 起 run-probe 就在 +ACTION-SPACE-RUNTIME-DEV-EXTRA-TOOLS+ 里，这张表
    ;; 一直漏了它（父提交上这条审计是红的：allowed=22 covered=21）。
    ("run-probe" ("name" "check-bug-ticket.lisp"))
    ("repair-verify" ())
    ("bug" ("op" "list"))
    ("eval" ("form" "(+ 1 2)"))))

(defun action-space-constant (name)
  (symbol-value (find-symbol name (find-package "EIKONAL.CHAT.HARNESS"))))

;; 和 +ACTION-SPACE-* 对账：本表必须正好覆盖 runtime-dev 允许集的工具面。
(let* ((allowed (append (action-space-constant "+ACTION-SPACE-EDITOR-READ-TOOLS+")
                        (action-space-constant "+ACTION-SPACE-EDITOR-ACT-EXTRA-TOOLS+")
                        (action-space-constant "+ACTION-SPACE-RUNTIME-READ-EXTRA-TOOLS+")
                        (action-space-constant "+ACTION-SPACE-RUNTIME-DEV-EXTRA-TOOLS+")))
       (covered (mapcar #'first *cases*)))
  (probe-check "覆盖 runtime-dev 的全部工具"
               (null (set-difference allowed covered :test #'string=))
               (format nil "allowed=~d covered=~d missing=~s"
                       (length allowed) (length covered)
                       (set-difference allowed covered :test #'string=)))
  (probe-check "表里没有多余的已隐藏工具"
               (null (set-difference covered allowed :test #'string=))
               (format nil "extra=~s"
                       (set-difference covered allowed :test #'string=))))

(setf (symbol-function 'eikonal.chat.harness::guarded-agent-trust-p)
      (lambda () nil))

(let ((eikonal.chat.harness::*action-space-global*
        (list :mode :runtime-dev
              :allowed (append (action-space-constant "+ACTION-SPACE-EDITOR-READ-TOOLS+")
                               (action-space-constant "+ACTION-SPACE-EDITOR-ACT-EXTRA-TOOLS+")
                               (action-space-constant "+ACTION-SPACE-RUNTIME-READ-EXTRA-TOOLS+")
                               (action-space-constant "+ACTION-SPACE-RUNTIME-DEV-EXTRA-TOOLS+")))))
  (format t "~&~24a ~10a ~26a ~8a ~a~%" "tool" "gate" "effective" "prompt?" "outcome")
  (dolist (case *cases*)
    (destructuring-bind (tool args) case
      (let* ((agent (list :agent tool))
             (id (format nil "call_~a" tool))
             (exec (probe-exec tool args id agent))
             (answer (probe-gate exec))
             (kind (getf answer :kind))
             (effective (nth-value 0
                                   (eikonal.chat.harness::%effective-live-tool
                                    tool
                                    (eikonal.harness.api.values:execution-arguments
                                     exec))))
             (prompt-p nil)
             (outcome :allowed))
        (when (eq kind :ask)
          (let* ((asked 0)
                 (eikonal.chat:*user-question-answerer*
                   (lambda (&rest ignore)
                     (declare (ignore ignore))
                     (incf asked)
                     nil))
                 (result (eikonal.chat.harness::answer-approval-request
                          nil
                          (list :agent agent :tool-name tool :call-id id)
                          (lambda (request)
                            (declare (ignore request))
                            :unavailable))))
            (setf outcome result
                  prompt-p (plusp asked))))
        (format t "~&~24a ~10a ~26a ~8a ~a~%"
                tool (format nil "~a/~a" kind (getf answer :source))
                effective (if prompt-p "YES" "no") outcome)
        (probe-check (format nil "~a 不把审批送到界面" tool)
                     (not prompt-p)
                     (format nil "gate=~a effective=~a" kind effective))))))

(format t "~&@@@ APPROVAL-SURFACE：检查数 = ~d，失败数 = ~d~%"
        *probe-checks* *probe-failures*)
(if (zerop *probe-failures*)
    (progn (format t "~&@@@ APPROVAL-SURFACE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ APPROVAL-SURFACE-FAILED~%") (uiop:quit 1)))
