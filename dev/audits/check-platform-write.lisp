;;; 宿主运行时受限写审计（E4a）。
;;;
;;;   sbcl --non-interactive --load check-platform-write.lisp
;;;
;;; 编译/求值/加载三条路 + 部署闸、符号闸、包闸、读入闸。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;; 一个不会被包锁拦住、也不在 EIKONAL* 白名单里的包，用来测包闸。
(defpackage #:platform-audit-pkg (:use #:cl))

(defun refuses-p (thunk &optional (needle nil))
  (handler-case
      (progn (funcall thunk) nil)
    (error (condition)
      (if needle
          (search needle (princ-to-string condition))
          t))))

(check "部署闸默认关" (not (eikonal.api:platform-lisp-write-enabled-p)))
(check "未开启时编译被拒"
       (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                              "(defun platform-audit-probe (x) (* x 2))"))
                  "RUNTIME_COMPILE_REFUSED"))
(check "未开启时求值被拒"
       (refuses-p (lambda () (eikonal.api:platform-lisp-eval "(+ 1 2)"))
                  "RUNTIME_COMPILE_REFUSED"))

(let ((eikonal.editor.base::*platform-runtime-write-enabled* t))
  (check "开启后可编译定义"
         (progn (eikonal.api:platform-lisp-compile
                 "(defun platform-audit-probe (x) (* x 2))")
                (and (fboundp 'platform-audit-probe)
                     (= 42 (platform-audit-probe 21)))))
  (check "非定义算子被拒"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile "(setf *x* 1)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "禁用符号被拒"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                                "(defun platform-audit-bad () (sb-ext:exit))"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "包白名单拒绝 CL 里的定义"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                                "(defun platform-audit-pkg::platform-audit-car (x) x)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "不能重定义运行时写闸门"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                                "(defun eikonal.editor.base::platform-lisp-write-enabled-p () t)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "load-system 拒绝非 eikonal 系统"
         (refuses-p (lambda () (eikonal.api:platform-lisp-load-system "fiveam"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "eval 正常求值"
         (string= "3" (getf (eikonal.api:platform-lisp-eval "(+ 1 2)") :value)))
  (check "eval 拒绝禁用符号"
         (refuses-p (lambda () (eikonal.api:platform-lisp-eval "(sb-ext:quit)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "eval 的 #. 读入被关"
         (refuses-p (lambda () (eikonal.api:platform-lisp-eval "#.(+ 1 2)"))))
  (check "load-system 能加载已注册系统"
         (let ((row (eikonal.api:platform-lisp-load-system "eikonal.typesetting")))
           (and row (string= "eikonal.typesetting" (getf row :system))))))

(let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
  (unwind-protect
       (progn
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "false")
         (check "部署闸只认 1（false 不开）"
                (not (eikonal.api:platform-lisp-write-enabled-p)))
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
         (check "部署闸 1 开启"
                (eikonal.api:platform-lisp-write-enabled-p)))
    (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") (or old ""))))

(when (fboundp 'platform-audit-probe)
  (fmakunbound 'platform-audit-probe))

(unless (report-audit :label "运行时写")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-WRITE-OK~%")
(finish-output)
