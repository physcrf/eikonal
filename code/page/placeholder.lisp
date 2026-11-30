;;; 读失败占位：让真 reader 遇到缺包时继续读完一个页面形式。
;;;
;;; 设计（EF1 §3.2）：不预扫描、不改写 token。`read` 碰到缺包会发 PACKAGE-ERROR；
;;; 这里按需建一个**空壳包**，让 reader 自己把符号读进来，然后从形式起点重读。
;;; 一个形式里缺几个包就重读几次；读完整个页面后空壳全部删掉。缺包的名字和符号
;;; 留在条件里，页面解释器据此生成 PLACEHOLDER-OBJECT。
(cl:in-package #:eikonal.placeholder)

(defparameter *stub-packages* (make-hash-table :test #'equal)
  "本次读取建的空壳包：小写包名 -> 包对象。动态绑定，读完即删。")

(defun placeholder-package-p (package)
  "PACKAGE 是不是这次读取按需建的空壳？"
  (and (packagep package)
       (eq (find-package (package-name package)) package)
       (let ((name (string-downcase (package-name package))))
         (eq (gethash name *stub-packages*) package))))

(defun ensure-placeholder-package (name)
  "按 NAME 建一个 `:use '()` 的空壳包并登记；已存在就返回它。"
  (let* ((key (string-downcase (string name)))
         (existing (gethash key *stub-packages*)))
    (or existing
        (let ((package (or (find-package name)
                           (make-package name :use '()))))
          (setf (gethash key *stub-packages*) package)
          package))))

(defun %stub-package-taken-over-p (package)
  "空壳是不是已经被 DEFPACKAGE/LOAD-SYSTEM 接管？接管了就不能删。"
  (or (package-use-list package)
      (package-used-by-list package)
      ;; 有函数/变量定义说明真实系统已经在这份包上工作。
      (loop for symbol being the external-symbols of package
            thereis (or (fboundp symbol) (boundp symbol)))))

(defun call-with-placeholder-packages (function)
  "在全新的 `*STUB-PACKAGES*` 动态绑定里调 FUNCTION；结束后删掉本次空壳。"
  (let ((*stub-packages* (make-hash-table :test #'equal)))
    (unwind-protect
         (funcall function)
      (maphash (lambda (name package)
                 (declare (ignore name))
                 (when (and (eq (find-package (package-name package)) package)
                            (not (%stub-package-taken-over-p package)))
                   (ignore-errors (delete-package package)))) ; swallow-ok: stale stub cleanup
               *stub-packages*)
      (clrhash *stub-packages*))))

(defun %page-readtable ()
  "标准 readtable 的副本，禁掉 `#.` 与 `#S`（v1 页面不需要）。"
  (let ((table (copy-readtable nil)))
    (flet ((disabled (stream character argument)
             (declare (ignore stream character argument))
             (error "页面里不允许 #. / #S 这类读期构造。")))
      (set-dispatch-macro-character #\# #\. #'disabled table)
      (set-dispatch-macro-character #\# #\S #'disabled table))
    table))

(defun %handle-package-error (condition)
  "按 PACKAGE-ERROR 的内容建空壳/补外部符号；不能恢复时重新发条件。"
  (let ((package (package-error-package condition)))
    (etypecase package
      (string
       ;; 缺包：条件里给的是包名字符串（SBCL 实测；EF1 §2）。
       (ensure-placeholder-package package))
      (package
       (unless (placeholder-package-p package)
         ;; 已存在的真包里缺外部符号：不许把「用了内部符号」洗成占位。
         (error condition))
       (destructuring-bind (name &optional package-name)
           (simple-condition-format-arguments condition)
         (declare (ignore package-name))
         (let ((symbol (or (find-symbol name package)
                           (intern name package))))
           (export symbol package)
           symbol))))))

(defun read-form-with-placeholders (string start declared-providers &key package)
  "从 STRING 的 START 读一个顶层形式，缺包时按需建空壳并重试。

DECLARED-PROVIDERS 是小写字符串表，只用来给缺包条件分类（头部声明过的是
`:provider-missing`，没声明的留给解释器按 `:operator-not-allowed` 处理）。
返回 (values form end-position eof-p)；EOF 时 form 为 NIL、eof-p 为 T。"
  (declare (ignore declared-providers))
  (with-input-from-string (stream string)
    (let ((attempts 0)
          (position start))
      (loop
        (file-position stream position)
        (handler-case
            (let* ((*package* (or package (find-package '#:cl-user)))
                   (*read-eval* nil)
                   (*readtable* (%page-readtable))
                   (form (read stream nil :eof)))
              (cond
                ((eq form :eof)
                 (return (values nil (file-position stream) t)))
                (t
                 (return (values form (file-position stream) nil)))))
          (package-error (condition)
            (incf attempts)
            (when (> attempts 100)
              (error 'eikonal.page:too-many-placeholders
                     :form (subseq string position (min (length string)
                                                       (+ position 200)))
                     :count attempts))
            (%handle-package-error condition)))))))

(defun make-placeholder (&rest arguments)
  "转发到 EIKONAL.DOCUMENT:MAKE-PLACEHOLDER；机制在这里，类在 document 包。"
  (apply #'eikonal.document:make-placeholder arguments))
