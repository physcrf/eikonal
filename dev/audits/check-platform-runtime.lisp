;;; 宿主运行时只读查询审计（E3）。
;;;
;;;   sbcl --non-interactive --load check-platform-runtime.lisp
;;;
;;; 直接查 SBCL 内省：describe/arglist/callers/macroexpand/class/system。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(check "运行时可用" (eikonal.api:platform-runtime-available-p))

(let ((row (eikonal.api:platform-lisp-describe "car")))
  (check "describe car 的 kind 是函数" (eq :function (getf row :kind)))
  (check "describe car 的包是 COMMON-LISP"
         (string= "COMMON-LISP" (getf row :package)))
  (check "describe car 有 arglist" (getf row :arglist)))

(let ((row (eikonal.api:platform-lisp-describe "help-find-symbol")))
  (check "describe 编辑器函数能给出定义文件"
         (and (getf row :source)
              (search "help-data.lisp" (getf (getf row :source) :path)))))

(let ((row (eikonal.api:platform-lisp-arglist "mapcar")))
  (check "arglist mapcar 含 LIST"
         (and row (search "LIST" (getf row :arglist)))))

(let ((row (eikonal.api:platform-lisp-callers "help-command-bindings")))
  (check "callers 至少一个" (and row (plusp (getf row :count))))
  (check "callers 的条目有名字"
         (and row (getf (first (getf row :callers)) :name))))

(check "对变量查 callers 给 NIL"
       (null (eikonal.api:platform-lisp-callers "*platform-command-policy*")))

(let ((row (eikonal.api:platform-lisp-macroexpand "(when x 1)")))
  (check "macroexpand 标记已展开" (getf row :expanded-p))
  (check "macroexpand 结果含 IF"
         (search "IF" (getf row :expanded))))

(let ((row (eikonal.api:platform-lisp-class "standard-object")))
  (check "class standard-object 有父类"
         (and row (member "slot-object" (getf row :superclasses) :test #'string=))))

(check "不存在的类给 NIL"
       (null (eikonal.api:platform-lisp-class "no-such-class-xyz")))

(let ((row (eikonal.api:platform-lisp-system)))
  (check "system 报告 SBCL"
         (and row (string= "SBCL" (getf row :implementation))))
  (check "system 有版本与包数"
         (and (getf row :version) (plusp (getf row :packages)))))

(unless (report-audit :label "运行时查询")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-RUNTIME-OK~%")
(finish-output)
