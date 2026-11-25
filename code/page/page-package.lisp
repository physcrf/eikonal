;;; 页面命名空间（MC1d）：`;;; eikonal-use:` 的受控 import。
;;;
;;; 页面正文默认在 CL-USER 里读，所有构造器都写限定名。声明
;;; `;;; eikonal-use: eikonal.math eikonal.base` 后，读正文前建一个**页面包**，
;;; 按声明顺序 import 这些包的导出符号，于是正文可以省略 provider 前缀：
;;;
;;;   ;;; eikonal-requires: eikonal.math
;;;   ;;; eikonal-use: eikonal.math eikonal.base
;;;   (document (make-math-formula (seq (var "a"))))
;;;
;;; 规则（MC1 §5.2）：
;;;   * `eikonal-requires` 仍然是依赖声明；`eikonal-use` 只是 import 列表。
;;;   * 顺序就是同名冲突时的优先级；两个包导出同名但不同符号时**报错**
;;;     （PAGE-IMPORT-CONFLICT），不静默选一个。与 CL 同名也算冲突。
;;;   * 只 import 导出符号；内部符号仍然不可见（reader 会报缺外部符号）。
;;;   * 包缺失：不 import，正文里的无前缀符号 intern 到页面包，解释器按
;;;     未登记操作符处理成占位（页面只读），不崩溃。
;;;   * 页面包保持存活（不删），这样 `'a` 这类 quote 的符号身份不会在读完
;;;     正文后变成 uninterned。新代码应优先用 `(var "a")` 的字符串身份。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition page-import-conflict (page-error)
  ((name :initarg :name :initform nil :reader page-import-conflict-name)
   (packages :initarg :packages :initform nil
             :reader page-import-conflict-packages)
   (symbols :initarg :symbols :initform nil
            :reader page-import-conflict-symbols))
  (:report
   (lambda (condition stream)
     (format stream
             "页面 import 冲突：符号 ~a 同时来自 ~{~a~^ 与 ~}。~
              请在 ;;; eikonal-use: 里只保留一个包，或给这个符号写限定名。"
             (page-import-conflict-name condition)
             (page-import-conflict-packages condition)))))

;;; ---------------------------------------------------------------------------
;;; 页面包
;;; ---------------------------------------------------------------------------

(defvar *page-package-counter* 0
  "页面包的自增编号；每个声明的 eikonal-use 页面一个包。")

(defvar *page-packages* '()
  "读过的页面包，保持存活。页面里的 quote 符号可以合法地引用它。")

(defun find-page-provider-package (name)
  "按头部里的小写 provider 名找包；找不到给 NIL。"
  (or (find-package name)
      (find-package (string-upcase name))))

(defun %page-package-name ()
  (format nil "EIKONAL.PAGE.USER.~d" (incf *page-package-counter*)))

(defun %import-page-symbol (package symbol source)
  "把一个导出符号 import 进页面包；同名不同符号立即报冲突。"
  (multiple-value-bind (existing status)
      (find-symbol (symbol-name symbol) package)
    (declare (ignore status))
    (cond
      ((null existing)
       (import symbol package))
      ((eq existing symbol)
       ;; 两个包 re-export 同一个符号：不是冲突。
       nil)
      ((and (eq status :inherited)
            ;; 明确的页面短算符（= + * …）可以 shadow CL；普通 provider
            ;; 导出与 CL 同名仍是可见冲突。
            (eikonal.page:page-operator-p symbol))
       (shadowing-import symbol package))
      (t
       (error 'page-import-conflict
              :name (symbol-name symbol)
              :packages (list (package-name (symbol-package existing))
                              (package-name source))
              :symbols (list existing symbol))))))

(defun make-page-package (use &key name)
  "按 USE（有序的小写 provider 包名）建页面包并 import 它们的导出符号。

USE 里缺失的 provider 跳过（正文会得到确定的占位）；两个包的同名导出符号
（或与 CL 的同名符号）不同时发 PAGE-IMPORT-CONFLICT。返回包对象。"
  (let ((package (make-package (or name (%page-package-name)) :use '(:cl))))
    (dolist (provider use)
      (let ((source (find-page-provider-package provider)))
        (when (and source
                   (not (eikonal.placeholder:placeholder-package-p source)))
          (do-external-symbols (symbol source)
            (%import-page-symbol package symbol source)))))
    (push package *page-packages*)
    package))

(defun page-package-for-header (header)
  "HEADER 的 eikonal-use 对应的页面包；没有 use 就给 NIL（调用者用 CL-USER）。"
  (let ((use (page-header-use header)))
    (when use
      (make-page-package use))))
