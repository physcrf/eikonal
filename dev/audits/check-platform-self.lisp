;;; 自举构建审计（E6）：一次性子进程 cold build，不在当前 image 里编译。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(let ((root (eikonal.editor.base::platform-eikonal-root)))
  (check "仓库根定位到 eikonal/"
         (and root (probe-file (merge-pathnames "dev/bootstrap.lisp" root)))
         (and root (namestring root))))

(let ((row (eikonal.editor.base::platform-lisp-build-system "eikonal.editor")))
  (check "子进程构建 eikonal.editor 成功"
         (getf row :ok)
         (getf row :output))
  (check "构建结果带退出码" (integerp (getf row :exit))))

(check "冷启动是第 0 代"
       (let ((row (eikonal.editor.base::platform-image-generation)))
         (and (eql 0 (getf row :generation))
              (getf row :cold-p))))

(check "代际查询带字段"
       (let ((row (eikonal.editor.base::platform-image-generation)))
         (and (integerp (getf row :generation))
              (member :cold-p row)
              (listp (getf row :loads)))))

(check "build 不动 image 代际"
       (let ((before (getf (eikonal.editor.base::platform-image-generation) :generation)))
         (eikonal.editor.base::platform-lisp-build-system "eikonal.editor")
         (eql before (getf (eikonal.editor.base::platform-image-generation) :generation))))

(check "非 eikonal 系统被拒"
       (handler-case
           (progn (eikonal.editor.base::platform-lisp-build-system "cl-ppcre") nil)
         (error (condition)
           (search "RUNTIME_COMPILE_REFUSED" (princ-to-string condition)))))

(unless (report-audit :label "自举构建")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-SELF-OK~%")
(finish-output)
