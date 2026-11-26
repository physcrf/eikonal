;;; 审计：live eval 不再逐次弹审批。
;;;
;;; 用户 2026-11-24：以后 eikonal 总是允许运行 eval，不用再问。
;;; 用户 2026-11-26：无论 eikonal 在哪个工作区，都允许 lisp-load-system 与
;;; lisp-load-file。
;;; 放行 lisp-eval / eval-batch / lisp-load-system / lisp-load-file；lisp-compile
;;; 仍要问。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-eval-auto-approval.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(check "lisp-eval 自动放行"
       (eikonal.chat.harness::auto-allowed-live-eval-tool-p "lisp-eval"))
(check "eval-batch 自动放行"
       (eikonal.chat.harness::auto-allowed-live-eval-tool-p "eval-batch"))
(check "lisp-load-system 自动放行"
       (eikonal.chat.harness::auto-allowed-live-eval-tool-p "lisp-load-system"))
(check "lisp-load-file 自动放行"
       (eikonal.chat.harness::auto-allowed-live-eval-tool-p "lisp-load-file"))
(check "lisp-compile 仍要审批"
       (not (eikonal.chat.harness::auto-allowed-live-eval-tool-p "lisp-compile")))

(let* ((agent (list :auto-eval-agent))
       (asked nil)
       (outcome (eikonal.chat.harness::answer-approval-request
                 nil
                 (list :tool-name "lisp-eval" :agent agent)
                 (lambda (request)
                   (declare (ignore request))
                   (setf asked t)
                   :unavailable))))
  (check "eval 审批直接给 :allowed-once" (eq outcome :allowed-once)
         (format nil "~s" outcome))
  (check "eval 审批没有去问界面" (null asked) (format nil "~s" asked))
  (check "eval 审批给 agent 记了会话授权"
         (eikonal.chat.harness::live-write-granted-p agent)))

(let* ((agent (list :auto-load-system-agent))
       (asked nil)
       (outcome (eikonal.chat.harness::answer-approval-request
                 nil
                 (list :tool-name "lisp-load-system" :agent agent)
                 (lambda (request)
                   (declare (ignore request))
                   (setf asked t)
                   :unavailable))))
  (check "lisp-load-system 审批直接给 :allowed-once" (eq outcome :allowed-once)
         (format nil "~s" outcome))
  (check "lisp-load-system 审批没有去问界面" (null asked)
         (format nil "~s" asked))
  (check "lisp-load-system 审批给 agent 记了会话授权"
         (eikonal.chat.harness::live-write-granted-p agent)))

(let* ((agent (list :auto-load-file-agent))
       (asked nil)
       (outcome (eikonal.chat.harness::answer-approval-request
                 nil
                 (list :tool-name "lisp-load-file" :agent agent)
                 (lambda (request)
                   (declare (ignore request))
                   (setf asked t)
                   :unavailable))))
  (check "lisp-load-file 审批直接给 :allowed-once" (eq outcome :allowed-once)
         (format nil "~s" outcome))
  (check "lisp-load-file 审批没有去问界面" (null asked)
         (format nil "~s" asked))
  (check "lisp-load-file 审批给 agent 记了会话授权"
         (eikonal.chat.harness::live-write-granted-p agent)))

(report-audit :label "live eval 自动审批")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
