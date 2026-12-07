;;; 页面命名空间（PF1.0）：命名空间 = 声明 provider 的**操作符白名单**。
;;;
;;; 老路（PAGE-PACKAGE.LISP，MC1d）把 `;;; eikonal-use:` 里每个 provider 包的
;;; **全部导出符号** import 进页面包：先有包才写导言，且 `eikonal.base` 与
;;; `eikonal.page` 都导出 DOCUMENT 时会撞名。新路从 `*PAGE-OPERATORS*` 出发：
;;;
;;;   * 预置核心格式词汇（provider `:CORE` 的登记操作符），第一个形式因此可以
;;;     无前缀写成 `(document …)` / `(block-page …)`；
;;;   * 按页头 `;;; eikonal-requires:` 的 provider 列表，只 import **这些 provider
;;;     登记过的操作符符号**（不是整包导出）；
;;;   * 两个 provider 登记了同名不同符号 -> PAGE-OPERATOR-CONFLICT；
;;;   * 读端仍接受限定名；写端把 `*PACKAGE*` 绑到页面包，能短则短。
;;;
;;; PF1.0 不动文件格式：页头仍是 `;;;` 三行，旧 `eikonal-use` 作为补充 import 源
;;; 保留到 PF1.5。PAGE-PACKAGE.LISP 的旧 `MAKE-PAGE-PACKAGE` 也留着（eikonal.eikon
;;; 的 MC1d 检查仍用它），PF1.5 再删。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition page-operator-conflict (page-error)
  ((name :initarg :name :initform nil
         :reader page-operator-conflict-name)
   (providers :initarg :providers :initform nil
              :reader page-operator-conflict-providers)
   (symbols :initarg :symbols :initform nil
            :reader page-operator-conflict-symbols))
  (:report
   (lambda (condition stream)
     (format stream
             "页面操作符冲突：~a 同时由 ~{~a~^ 与 ~} 登记。~
              请在 ;;; eikonal-requires: 里只保留一个 provider，~
              或给这个符号写限定名。"
             (page-operator-conflict-name condition)
             (page-operator-conflict-providers condition)))))

;;; ---------------------------------------------------------------------------
;;; 从操作符表建命名空间
;;; ---------------------------------------------------------------------------

(defvar *page-namespace-counter* 0
  "页面命名空间包的自增编号。")

(defun %page-namespace-name ()
  (format nil "EIKONAL.PAGE.NAMESPACE.~d" (incf *page-namespace-counter*)))

(defun %namespace-provider-matches-p (entry provider)
  (let ((registered (page-operator-entry-provider entry))
        (wanted (%page-provider-name provider)))
    (if (eq wanted :core)
        (eq registered :core)
        (and (stringp registered)
             (string-equal registered wanted)))))

(defun %import-operator-symbol (package symbol provider)
  "把 SYMBOL 导入页面命名空间；同名不同符号 -> PAGE-OPERATOR-CONFLICT。

与 CL 同名时按「页面短操作符」处理：shadowing-import，保持 `(list …)` 这类
构造器可用；真正的两个 provider 撞名才报错。"
  (multiple-value-bind (existing status)
      (find-symbol (symbol-name symbol) package)
    (cond
      ((null existing)
       (import symbol package))
      ((eq existing symbol)
       nil)
      ((and (eq status :inherited)
            (page-operator-p symbol))
       (shadowing-import symbol package))
      (t
       (error 'page-operator-conflict
              :name (symbol-name symbol)
              :providers (list (or (and existing
                                        (symbol-package existing)
                                        (package-name (symbol-package existing)))
                                   "?")
                               (or (and provider (string provider)) "?"))
              :symbols (list existing symbol))))))

(defun %core-alias-p (symbol)
  "EF1 的 `(eikonal.base:document …)` 是核心词汇 DOCUMENT 的兼容别名。

核心预置要的是 `eikonal.page:document`（页面类当前住在这里）；把 base 那个
同名符号也 import 进来会立刻和它冲突。限定名照旧能解析，所以这里跳过别名。"
  (and (string= (symbol-name symbol) "DOCUMENT")
       (eq (symbol-package symbol) (find-package "EIKONAL.BASE"))))

(defun %collect-provider-operators (providers)
  "PROVIDERS（小写字符串或 :CORE）登记过的操作符条目，按符号名排序。"
  (let ((entries '()))
    (maphash (lambda (symbol entry)
               (declare (ignore symbol))
               (when (some (lambda (provider)
                             (%namespace-provider-matches-p entry provider))
                           providers)
                 (push entry entries)))
             *page-operators*)
    (sort entries #'string-lessp
          :key (lambda (entry)
                 (symbol-name (page-operator-entry-symbol entry))))))

(defun import-page-namespace-providers (package providers)
  "把 PROVIDERS 登记过的操作符 import 进已有页面包 PACKAGE。

PF1.1 的读路径先用空 requires 建包、读完导言再把 requires import 进来；"
  (dolist (provider providers)
    (unless (eq (%page-provider-name provider) :core)
      (dolist (entry (%collect-provider-operators (list provider)))
        (%import-operator-symbol package
                                 (page-operator-entry-symbol entry)
                                 (page-operator-entry-provider entry))))))

(defun make-page-namespace (providers &key name)
  "按 PROVIDERS 建页面命名空间包。

PROVIDERS 是导言 requires 的小写 provider 名（或 :CORE）；核心词汇总是先预置。
缺失的 provider 跳过（正文里的调用按未登记操作符落占位）。返回包对象。"
  (let ((package (make-package (or name (%page-namespace-name)) :use '(:cl))))
    ;; 1. 核心格式词汇：provider :CORE 的登记操作符 + 四段/引用名字。
    (dolist (entry (%collect-provider-operators '(:core)))
      (let ((symbol (page-operator-entry-symbol entry)))
        (unless (%core-alias-p symbol)
          (%import-operator-symbol package symbol :core))))
    (dolist (symbol +page-format-vocabulary+)
      (%import-operator-symbol package symbol :core))
    ;; 2. 声明的 provider 登记过的操作符。
    (import-page-namespace-providers package providers)
    (push package *page-packages*)
    package))

(defun page-namespace-for-header (header)
  "HEADER 的命名空间包：requires 是权威，eikonal-use 作为补充（PF1.5 删）。

`*PAGE-PACKAGES*` 保活，页面里 quote 的符号身份不会在读完正文后漂。"
  (let ((providers (remove-duplicates
                    (append (page-header-requires header)
                            (page-header-use header))
                    :test #'string-equal)))
    (make-page-namespace providers)))
