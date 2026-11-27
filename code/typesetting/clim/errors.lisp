;;; 查询出错时的可见性工具：返回 NIL，但同一位置第一次出错写一行。
;;;
;;; 只读查询（平台自述、帮助、运行时内省）不该让整条查询失败，但也不该无声无息。
;;; 这里只放机制；调用点用 `WITH-NOTED-ERRORS`，上下文串写「函数:行」方便定位。
;;;
;;; 去重是全局的（一个进程一张表）：同一位置只在第一次出错时写一行，重画/循环里
;;; 不会刷屏。要重新看到，重启 image 即可。
(cl:in-package #:eikonal.typesetting.clim)

(defvar *noted-error-sites* (make-hash-table :test #'equal)
  "已报过的出错位置（上下文串）；同一处只写一行。")

#+sbcl
(defvar *noted-error-sites-lock* (sb-thread:make-mutex :name "noted error sites")
  "去重表的锁：重画线程与命令线程会同时写它（SBCL 会报
Unsafe concurrent operations on hash-table，check-chat-surface 抓到过）。")

(defun noted-error-context-string (context)
  "把 CONTEXT（字符串或 DEFINITION-SOURCE 对象）写成去重键/可读位置。"
  (cond
    ((stringp context) context)
    ((null context) "未知位置")
    (t (or (handler-case (base:source-location-string context)
             (error () nil))
           (format nil "~s" context)))))

(defun note-error-once (context condition)
  "把 CONDITION 记到 *ERROR-OUTPUT*，同一 CONTEXT 只报第一次；返回 NIL。

CONTEXT 可以是手写字符串，也可以是 `DEFINITION-SOURCE` 给的对象；后者由
`SOURCE-LOCATION-STRING` 转成文件位置。去重表的第一次写要加锁；写 stderr 放在锁外，
避免慢 I/O 卡住别的线程。"
  (let ((context (noted-error-context-string context))
        (first-p nil))
    #+sbcl
    (sb-thread:with-mutex (*noted-error-sites-lock*)
      (unless (gethash context *noted-error-sites*)
        (setf (gethash context *noted-error-sites*) t)
        (setf first-p t)))
    #-sbcl
    (unless (gethash context *noted-error-sites*)
      (setf (gethash context *noted-error-sites*) t)
      (setf first-p t))
    (when first-p
      (format *error-output* "~&~a 出错：~a~%" context condition))
    nil))

(defmacro with-noted-errors ((&optional context) &body body)
  "像 IGNORE-ERRORS 一样返回 NIL，但同一位置第一次出错时写一行到 *ERROR-OUTPUT*。

CONTEXT 可省略；缺省用调用点的 `DEFINITION-SOURCE`（文件/顶层形式），不再手写
「函数:行」。显式字符串仍支持，给没有源码位置的生成代码用。"
  `(handler-case (progn ,@body)
     (error (condition)
       (note-error-once (or ,context (base:definition-source)) condition))))
