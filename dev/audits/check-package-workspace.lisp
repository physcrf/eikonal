;;; 包工作区审计：真实五包（markdown/math/image/smex/eikon）的发现、
;;; 递归依赖加载与卸载保护（HX1 起 link 已并入 core，不再是同级包）。
;;;
;;; 不进核心 --full：它显式加载六个包仓库，属于包门禁；由
;;; dev/check-package-repos.sh 在包测试通过后调用。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.package" :silent t))

(load (merge-pathnames "../package-workspace.lisp" *load-truename*))

(let* ((names '("markdown" "math" "image" "smex" "eikon"))
       (eikonal.package:*package-directories* (workspace-package-directories))
       (eikonal.package:*package-archives*
         (list (workspace-package-archive))))
  (eikonal.package:package-initialize :force t)
  (eikonal.package:package-refresh-contents)
  (eikonal.package:discover-packages)
  (dolist (name names)
    (check (format nil "工作区发现包 ~a" name)
           (not (null (eikonal.package:find-runtime-package name)))))
  ;; 加载 eikon 必须递归带出 math/image（hyperlink 随 core 已在）。
  (handler-case
      (eikonal.package:load-package "eikon")
    (error (condition)
      (check "加载 eikon" nil (princ-to-string condition))))
  (check "eikon 已加载"
         (eikonal.package:package-loaded-p "eikon"))
  (dolist (name '("math" "image"))
    (check (format nil "eikon 的依赖 ~a 已递归加载" name)
           (eikonal.package:package-loaded-p name)))
  (check "卸载被依赖的 image 被拒绝"
         (handler-case
             (progn (eikonal.package:package-unload "image") nil)
           (eikonal.package:package-dependency-error () t)))
  (check "卸载 eikon 成功"
         (not (null (eikonal.package:package-unload "eikon"))))
  (check "eikon 卸载后 image 不再有依赖者"
         (null (eikonal.package:package-dependents "image"))))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[PACKAGE-WORKSPACE-FAILED~;PACKAGE-WORKSPACE-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
