;;; 包工作区审计：真实六包（markdown/math/image/link/smex/eikon）的发现、
;;; 递归依赖加载与卸载保护。
;;;
;;; 不进核心 --full：它显式加载六个包仓库，属于包门禁；由
;;; dev/check-package-repos.sh 在包测试通过后调用。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.package" :silent t))

(load (merge-pathnames "../package-workspace.lisp" *load-truename*))

(let* ((names '("markdown" "math" "image" "link" "smex" "eikon"))
       (eikonal.package:*package-directories* (workspace-package-directories))
       (eikonal.package:*package-archives*
         (list (workspace-package-archive))))
  (eikonal.package:package-initialize :force t)
  (eikonal.package:package-refresh-contents)
  (eikonal.package:discover-packages)
  (dolist (name names)
    (check (format nil "工作区发现包 ~a" name)
           (not (null (eikonal.package:find-runtime-package name)))))
  ;; 加载 eikon 必须递归带出 link/math/image。
  (handler-case
      (eikonal.package:load-package "eikon")
    (error (condition)
      (check "加载 eikon" nil (princ-to-string condition))))
  (check "eikon 已加载"
         (eikonal.package:package-loaded-p "eikon"))
  (dolist (name '("link" "math" "image"))
    (check (format nil "eikon 的依赖 ~a 已递归加载" name)
           (eikonal.package:package-loaded-p name)))
  (check "卸载被依赖的 link 被拒绝"
         (handler-case
             (progn (eikonal.package:package-unload "link") nil)
           (eikonal.package:package-dependency-error () t)))
  (check "卸载 eikon 成功"
         (not (null (eikonal.package:package-unload "eikon"))))
  (check "eikon 卸载后 link 不再有依赖者"
         (null (eikonal.package:package-dependents "link"))))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[PACKAGE-WORKSPACE-FAILED~;PACKAGE-WORKSPACE-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
