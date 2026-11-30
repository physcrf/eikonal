;;;; 4 条核心数据完整性检查的 runner（GT1，2026-11-30）。
;;;;
;;;; 门禁拆掉后，唯一的自动安全网是 `dev/checks/` 里的 4 条断言：
;;;; document model / transaction / paths / api-surface。这里把「跑它们」做成
;;;; 一个函数，ASDF 的 `test-op` 与 `dev/checks/run.lisp` 共用同一份实现。
;;;;
;;;; 检查文件本身仍是脚本：`sbcl --non-interactive --load dev/checks/check-*.lisp`
;;;; 可以单独跑，由 `cl-user::*check-runner-active*` 让它们不要自己 QUIT。
(defpackage #:eikonal.checks
  (:use #:cl)
  (:export #:run-dev-checks
           #:checks-directory))

(in-package #:eikonal.checks)

;; 支持文件在运行时才 `load`，编译本文件时 CL-USER 还没有这个 defvar；
;; 声明成 special，下面的 `let` 才是动态绑定（否则检查文件看到的是全局 NIL，
;; 会各自 QUIT 把 runner 截断）。
(declaim (special cl-user::*check-runner-active*))

(defparameter *check-files*
  '(("check-document-model" "document 协议检查")
    ("check-document-transaction" "document 事务检查")
    ("check-document-paths" "路径位置检查")
    ("check-api-surface" "API 分层检查"))
  "保留的 4 条核心不变量；其余手动审计已在 GT1.3 删除。")

(defun checks-directory ()
  "本 checkout 的 dev/checks/（从 ASDF 系统源目录推，不写死路径）。"
  (merge-pathnames
   "dev/checks/"
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-parent-directory-pathname
     (asdf:system-source-directory "eikonal.test")))))

(defun run-dev-checks (&key ((:directory directory) (checks-directory)))
  "依次加载 4 个检查文件，打印逐份 + 合计结果；全绿返回 T。

检查文件与 support.lisp 都跑在 CL-USER，沿用它们熟悉的 `check` / `report-audit`
接口；支持文件是脚本级的，故这里显式引用 CL-USER 的符号。"
  (let ((support (merge-pathnames "support.lisp" directory))
        (total-checks 0)
        (total-failures 0)
        (failed '()))
    (load support)
    (let ((cl-user::*check-runner-active* t))
      (dolist (spec *check-files*)
        (destructuring-bind (name label) spec
          (declare (ignore label))
          (cl-user::reset-checks name)
          (format t "~&@@@ === ~a ===~%" name)
          (handler-case
              (handler-bind ((warning #'muffle-warning))
                (load (merge-pathnames (concatenate 'string name ".lisp")
                                       directory)))
            (error (condition)
              (incf cl-user::*failures*)
              (format t "~&@@@ 失败 [~a] 加载即报错：~a~%" name condition)))
          (incf total-checks cl-user::*checks*)
          (incf total-failures cl-user::*failures*)
          (unless (zerop cl-user::*failures*)
            (push name failed)))))
    (format t "~&@@@ 核心检查合计 = ~d，失败 = ~d~%" total-checks total-failures)
    (if failed
        (progn
          (format t "~&@@@ TEST-FAILED：~{~a~^, ~}~%" (nreverse failed))
          nil)
        (progn
          (format t "~&@@@ TEST-OK~%")
          t))))
