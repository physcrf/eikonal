;;; 2026-12-04：活窗口里任何工具调用都返回
;;; `Error: malformed property list: #<EIKONAL.HARNESS.NATIVE.TOOLS:EXECUTION ...>`。
;;;
;;; 现象：editor-buffers / bash / lisp-eval / working-directory 全部一样；失败发生在
;;; 工具 body 之前，工具自己的命令根本没跑。
;;; 复现：把 HARNESS 的 `tools/pre-execute' 监听（%EDITOR-COMMAND-GATE）直接喂给一个
;;; EXECUTION 对象。它仍按旧 `core.tools' 的线格式用 (GETF exec :name) 读，GETF 在
;;; 结构体上报 MALFORMED PROPERTY LIST；native.tools 的 pre-execute 传的正是对象。
;;; 期望：监听和工具 body 都用 EXECUTION-* 访问器（同时兼容旧 plist），回答 :allow/:ask。
;;; 修复：eikonal/code/chat/harness/*.lisp 的 exec 读取改为
;;; EIKONAL.HARNESS.NATIVE.TOOLS:EXECUTION-{NAME,AGENT,ARGUMENTS,SIGNAL}。
;;;
;;;   make repro FILE=2026-12-04-pre-execute-execution-shape
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "scenario.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defun %probe-execution (&key (name "bash") (agent nil) (signal nil))
  "The object native.tools hands a pre-execute listener and a tool body."
  (eikonal.harness.native.tools:execution-from-plist
   (list :name name
         :call-id "call_00_probe"
         :arguments eikonal.harness.util.json:+empty-object+
         :agent agent
         :signal signal)))

;; 1. 非 live 写工具：监听读名字后交给下一个 listener。
(let ((answer (eikonal.chat.harness::%editor-command-gate
               (%probe-execution :name "bash")
               (lambda () (list :kind :allow)))))
  (eikonal.repro:check
   'pre-execute-gate-reads-execution-object
   (eq (getf answer :kind) :allow)
   (format nil "answer=~s" answer)))

;; 2. live 写工具：仍然要能走到 :ask，而不是在 GETF 上炸掉。
(let ((answer (eikonal.chat.harness::%editor-command-gate
               (%probe-execution :name "lisp-eval")
               (lambda () (list :kind :allow)))))
  (eikonal.repro:check
   'pre-execute-gate-asks-for-live-write
   (eq (getf answer :kind) :ask)
   (format nil "answer=~s" answer)))

;; 3. editor-call-command 读 :arguments 的分支（这里没有编辑器桥，所以是保守的 :ask）。
(let ((answer (eikonal.chat.harness::%editor-command-gate
               (%probe-execution :name "editor-call-command")
               (lambda () (list :kind :allow)))))
  (eikonal.repro:check
   'pre-execute-gate-reads-execution-arguments
   (eq (getf answer :kind) :ask)
   (format nil "answer=~s" answer)))

;; 4. 工具 body 侧共用的 %EDITOR-SESSION 也从 exec 取 agent。
(eikonal.repro:check
 'editor-session-reads-execution-object
 (null (eikonal.chat.harness::%editor-session (%probe-execution))))

;; 5. eval-batch 的审批记录从 exec 取 agent。
(eikonal.repro:check
 'live-write-approval-kind-reads-execution-object
 (eq (eikonal.chat.harness::live-write-approval-kind (%probe-execution))
     :ask))

;; 6. workflow body 的父 agent 与 signal。没有父 agent 时它应当报「没有调用 agent」，
;;    而不是 malformed property list。
(let ((failure (handler-case
                   (progn
                     (eikonal.chat.harness::run-workflow
                      eikonal.harness.util.json:+empty-object+
                      (%probe-execution :name "workflow"))
                     nil)
                 (error (condition) condition))))
  (eikonal.repro:check
   'workflow-reads-execution-agent-and-signal
   (and (typep failure 'simple-error)
        (search "no calling agent" (princ-to-string failure)))
   (format nil "condition=~a" failure)))
