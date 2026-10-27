;;; 默认包自动加载：selected 只带依赖，all 发现本目录运行时包，禁用跳过。
;;; 不进核心 --full；由 make packages 在跨包审计后调用。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.package" :silent t))
(load (merge-pathnames "../package-workspace.lisp" *load-truename*))

(let ((eikonal.package:*package-directories* (workspace-package-directories))
      (eikonal.package:*package-archives*
        (list (workspace-package-archive)))
      (eikonal.package:*package-selected-packages* '("eikon")))
  (eikonal.package:package-initialize :force t)
  (eikonal.package:package-refresh-contents)
  (eikonal.package:discover-packages)
  (check "本目录发现 9 个带清单的运行时包"
         (= 9 (length (eikonal.package:all-runtime-packages))))
  (let ((loaded (eikonal.package:package-auto-load :mode :selected)))
    (check "selected 只加载 selected 的 eikon"
           (and (eikonal.package:package-loaded-p "eikon")
                (member "eikon" loaded
                        :key #'eikonal.package:package-desc-name
                        :test #'string=)))
    (check "selected 递归带出 link/math/image"
           (every (lambda (name) (eikonal.package:package-loaded-p name))
                  '("link" "math" "image")))
    (check "selected 不加载 markdown/smex"
           (and (not (eikonal.package:package-loaded-p "markdown"))
                (not (eikonal.package:package-loaded-p "smex"))))
    (check "selected 不加载 latex/ebib/pdf"
           (and (not (eikonal.package:package-loaded-p "latex"))
                (not (eikonal.package:package-loaded-p "ebib"))
                (not (eikonal.package:package-loaded-p "pdf")))))
  ;; 禁用 smex 后 :all 跳过它。
  (eikonal.package:disable-package "smex")
  (eikonal.package:package-auto-load :mode :all)
  (check "all 加载 markdown"
         (eikonal.package:package-loaded-p "markdown"))
  (check "all 加载 latex/ebib/pdf"
         (every (lambda (name) (eikonal.package:package-loaded-p name))
                '("latex" "ebib" "pdf")))
  (check "禁用的 smex 没被 all 加载"
         (not (eikonal.package:package-loaded-p "smex")))
  (check "没有加载测试/harness 系统"
         (let ((system (asdf:find-system "eikonal.harness" nil)))
           (and (null (find-package "EIKONAL.HARNESS"))
                (or (null system)
                    (not (asdf:component-loaded-p system)))))))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[AUTO-LOAD-FAILED~;AUTO-LOAD-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
