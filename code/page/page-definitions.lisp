;;; `.eikon` 的 `(definitions …)` 段（PF1.3）。
;;;
;;;   (definitions
;;;     (quartic (image "figs/quartic.png" :width 640))
;;;     (model   (figure (image "figs/model.png") :caption "…")))
;;;
;;; 名字 intern 在页面命名空间里（每份文档一个包），值是白名单求值的结果；没有全局
;;; 副作用。正文用 `(definition NAME)` 取值 —— 取的是**拷贝**，不是同一个对象：
;;;
;;;   * `document-object-identity` 是弱 EQ 表按对象分配的 id，同一对象出现在两处会
;;;     让引用索引/「光标在哪」串；
;;;   * figure 的题注缓存写在对象上，共享实例会让两张图显示同一个题注。
;;;
;;; 拷贝走 `MAKE-LOAD-FORM`：能被写进 `.eikon` 的对象都有它（image/figure/formula/
;;; cross-reference/hyperlink/rich-text…），`(eval (make-load-form value))` 造一个
;;; 独立实例；表/向量用 COPY-TREE/COPY-SEQ；原子原样（不可变）。
;;;
;;; 失败局部化：缺名 -> PAGE-DEFINITION-MISSING；重复 -> PAGE-DEFINITION-CONFLICT；
;;; 定义表达式求值失败 -> 存占位，引用站点各得一个占位，页面其余部分照常。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition page-definition-missing (page-error)
  ((name :initarg :name :initform nil
         :reader page-definition-missing-name))
  (:report (lambda (condition stream)
             (format stream "页面里没有叫 ~a 的定义。"
                     (page-definition-missing-name condition)))))

(define-condition page-definition-conflict (page-error)
  ((name :initarg :name :initform nil
         :reader page-definition-conflict-name))
  (:report (lambda (condition stream)
             (format stream "页面里定义名 ~a 重复。"
                     (page-definition-conflict-name condition)))))

;;; ---------------------------------------------------------------------------
;;; 表与拷贝
;;; ---------------------------------------------------------------------------

(defvar *page-definitions* (make-hash-table :test #'eq)
  "当前页面的定义表：名字符号 -> 值。LOAD 时按页面动态绑定。")

(defun copy-page-definition-value (value)
  "定义值的站点拷贝：表/向量复制，有 MAKE-LOAD-FORM 的对象重建，原子原样。"
  (cond
    ((or (null value) (eq value t) (characterp value) (numberp value)
         (stringp value) (symbolp value) (pathnamep value))
     value)
    ((consp value) (copy-tree value))
    ((vectorp value) (copy-seq value))
    (t
     (handler-case (eval (make-load-form value))
       (error () value)))))

(defun definition (name)
  "页面操作符：取定义 NAME 的一个拷贝；没有就发 PAGE-DEFINITION-MISSING。"
  (multiple-value-bind (value found-p)
      (gethash name *page-definitions*)
    (unless found-p
      (error 'page-definition-missing :name name))
    (copy-page-definition-value value)))

(eval-when (:load-toplevel :execute)
  (define-page-operator 'definition :provider :core
                        :documentation "取 definitions 段某个名字的拷贝。"))

;;; ---------------------------------------------------------------------------
;;; 读段
;;; ---------------------------------------------------------------------------

(defun eval-page-definitions (form)
  "求值 `(definitions (NAME EXPR)…)`，返回按文件顺序的 `(NAME . VALUE)` 表。

按顺序绑定，重名报冲突。"
  (unless (and (consp form) (eq (first form) 'definitions))
    (error 'page-form-error :form form))
  (let ((ordered '()))
  (dolist (entry (rest form))
    (unless (and (consp entry) (symbolp (first entry)) (= 2 (length entry)))
      (error 'page-form-error :form entry))
    (let ((name (first entry)))
      (when (or (nth-value 1 (gethash name *page-definitions*))
                (nth-value 1 (gethash name eikonal.page::*page-pagedata*)))
        (error 'page-definition-conflict :name name))
      (let ((value (eval-page-form (second entry))))
        (setf (gethash name *page-definitions*) value)
        (push (cons name value) ordered))))
  (nreverse ordered)))
