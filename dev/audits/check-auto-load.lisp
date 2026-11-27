;;; 包自动加载：all 发现本目录运行时包（默认档），selected 只带依赖，禁用跳过。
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
  (check "本目录发现 8 个带清单的运行时包"
         (= 8 (length (eikonal.package:all-runtime-packages))))
  (let ((loaded (eikonal.package:package-auto-load :mode :selected)))
    (check "selected 只加载 selected 的 eikon"
           (and (eikonal.package:package-loaded-p "eikon")
                (member "eikon" loaded
                        :key #'eikonal.package:package-desc-name
                        :test #'string=)))
    ;; HX1：hyperlink 已是 core 组件，不是可选运行时包；eikon 的 :requires 只剩
    ;; math/image，二者应被 selected 递归带出。
    (check "selected 递归带出 math/image；hyperlink 随 core 已在"
           (and (every (lambda (name) (eikonal.package:package-loaded-p name))
                       '("math" "image"))
                (not (null (find-package "EIKONAL.HYPERLINK")))))
    (check "selected 不加载 markdown/smex"
           (and (not (eikonal.package:package-loaded-p "markdown"))
                (not (eikonal.package:package-loaded-p "smex"))))
    (check "selected 不加载 latex/ebib/pdf"
           (and (not (eikonal.package:package-loaded-p "latex"))
                (not (eikonal.package:package-loaded-p "ebib"))
                (not (eikonal.package:package-loaded-p "pdf")))))
  ;; 先禁用 smex，后面几次 :all 都应跳过它。
  (eikonal.package:disable-package "smex")
  ;; 缺一个依赖的包：:all 仍继续加载其它包，只 warn，不中断启动。
  (let* ((broken-dir (merge-pathnames "eikonal-missing-package/"
                                      (uiop:temporary-directory)))
         (manifest (merge-pathnames "eikonal-package.sexp" broken-dir))
         (warnings '()))
    (ensure-directories-exist manifest)
    (with-open-file (out manifest :direction :output :if-exists :supersede
                                 :external-format :utf-8)
      (write-string
       "(:name \"missingdemo\" :version \"0.1.0\" :api-version 5
         :kind :runtime :systems (\"eikonal.missingdemo\")
         :requires ((\"nosuchpkg\" \">=0.1\")))" out))
    (setf eikonal.package:*package-directories*
          (append eikonal.package:*package-directories* (list broken-dir)))
    (eikonal.package:package-initialize :force t)
    (handler-bind ((warning (lambda (condition)
                              (push (princ-to-string condition) warnings)
                              (muffle-warning condition))))
      (eikonal.package:package-auto-load :mode :all))
    (check "缺依赖的包只 warn，不中断其它包"
           (and (some (lambda (text) (search "missingdemo" text)) warnings)
                (eikonal.package:package-loaded-p "markdown")))
    (check "缺依赖的包本身没有标成 loaded"
           (not (eikonal.package:package-loaded-p "missingdemo")))
    (ignore-errors (uiop:delete-directory-tree broken-dir :validate t)))
  ;; 禁用 smex 后 :all 跳过它。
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
