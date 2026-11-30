;;; 查询出错时的可见性工具：返回 NIL，但同一位置第一次出错写一行。
;;;
;;; 只读查询（平台自述、帮助、运行时内省）不该让整条查询失败，但也不该无声无息。
;;; 这里只放机制；调用点用 `WITH-NOTED-ERRORS`，上下文串写「函数:行」方便定位。
;;;
;;; 去重是全局的（一个进程一张表）：默认同一位置只在第一次出错时写一行，重画/循环里
;;; 不会刷屏。CLEAR-NOTED-ERRORS 或 EIKONAL_NOTED_ERRORS=all+backtrace 可重新打开；
;;; NOTED-ERROR-SUMMARY / NOTED-ERROR-COUNT 给重复出错一个可查的数字。
(cl:in-package #:eikonal.typesetting.clim)

(defvar *noted-error-sites* (make-hash-table :test #'equal)
  "已报过的出错位置（上下文串）-> 次数。默认同一处只写第一行。")

(defvar *noted-error-last* nil
  "最近一次被吞掉的错误：( :context ... :class ... :message ... )。")

(defparameter *noted-error-mode*
  (let ((value (uiop:getenv "EIKONAL_NOTED_ERRORS")))
    (cond ((and value (search "all" (string-downcase value))) :all)
          ((and value (search "quiet" (string-downcase value))) :quiet)
          (t :once)))
  "报告策略：:once（默认，每个位置第一行）、:all（每次都写）、:quiet（只计数）。

设 EIKONAL_NOTED_ERRORS=all / quiet 可在不重编译的情况下切换；:all 也用于
复现“第一次之后就被静音”的错误。")

(defparameter *noted-error-backtrace-p*
  (let ((value (uiop:getenv "EIKONAL_NOTED_ERRORS")))
    (and value (not (null (search "backtrace" (string-downcase value))))))
  "T 时在报告 condition 后附 8 行 SBCL backtrace；EIKONAL_NOTED_ERRORS=all+backtrace 打开。")

(defun clear-noted-errors ()
  "清空去重表，让每个位置的下一次错误重新可见；返回清掉的位置数。"
  #+sbcl
  (sb-thread:with-mutex (*noted-error-sites-lock*)
    (let ((count (hash-table-count *noted-error-sites*)))
      (clrhash *noted-error-sites*)
      (setf *noted-error-last* nil)
      count))
  #-sbcl
  (let ((count (hash-table-count *noted-error-sites*)))
    (clrhash *noted-error-sites*)
    (setf *noted-error-last* nil)
    count))

(defun noted-error-summary ()
  "按次数从高到低回答 ((位置 . 次数) ...)；去重表的一份快照。"
  #+sbcl
  (sb-thread:with-mutex (*noted-error-sites-lock*)
    (sort (loop for key being the hash-keys of *noted-error-sites*
                  using (hash-value count)
                collect (cons key count))
          #'> :key #'cdr))
  #-sbcl
  (sort (loop for key being the hash-keys of *noted-error-sites*
                using (hash-value count)
              collect (cons key count))
        #'> :key #'cdr))

(defun noted-error-last ()
  "最近一次被吞掉的错误 (:context ... :class ... :message ...)，没有则 NIL。"
  *noted-error-last*)

(defun noted-error-count ()
  "已记录的错误总次数（不是位置数）。"
  #+sbcl
  (sb-thread:with-mutex (*noted-error-sites-lock*)
    (loop for count being the hash-values of *noted-error-sites* sum count))
  #-sbcl
  (loop for count being the hash-values of *noted-error-sites* sum count))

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
  "把 CONDITION 记到 *ERROR-OUTPUT*（策略见 *NOTED-ERROR-MODE*）；返回 NIL。

CONTEXT 可以是手写字符串，也可以是 `DEFINITION-SOURCE` 给的对象；后者由
`SOURCE-LOCATION-STRING` 转成文件位置。去重表的写要加锁；写 stderr / backtrace
放在锁外，避免慢 I/O 卡住别的线程。"
  (let ((context (noted-error-context-string context))
        (first-p nil)
        (report-p nil))
    #+sbcl
    (sb-thread:with-mutex (*noted-error-sites-lock*)
      (let ((previous (gethash context *noted-error-sites* 0)))
        (setf (gethash context *noted-error-sites*) (1+ previous)
              first-p (zerop previous)
              report-p (or first-p (eq *noted-error-mode* :all)))))
    #-sbcl
    (let ((previous (gethash context *noted-error-sites* 0)))
      (setf (gethash context *noted-error-sites*) (1+ previous)
            first-p (zerop previous)
            report-p (or first-p (eq *noted-error-mode* :all))))
    (setf *noted-error-last*
          (list :context context
                :class (prin1-to-string (type-of condition))
                :message (princ-to-string condition)))
    (when (and report-p (not (eq *noted-error-mode* :quiet)))
      (format *error-output* "~&~a 出错：~a~%" context condition)
      (when *noted-error-backtrace-p*
        #+sbcl (ignore-errors (sb-debug:print-backtrace :stream *error-output* :count 8))
        (finish-output *error-output*)))
    nil))

(defmacro with-noted-errors ((&optional context) &body body)
  "像 IGNORE-ERRORS 一样返回 NIL，但同一位置第一次出错时写一行到 *ERROR-OUTPUT*。

CONTEXT 可省略；缺省用调用点的 `DEFINITION-SOURCE`（文件/顶层形式），不再手写
「函数:行」。显式字符串仍支持，给没有源码位置的生成代码用。"
  `(handler-case (progn ,@body)
     (error (condition)
       ;; LD1.4：strict 模式下不再静默吞错，给 :CONTINUE / :ABORT 两个选择；
       ;; 默认路径保持原来的「第一次记一行」。
       (if (and (boundp 'eikonal.document:*eikonal-strict*)
                eikonal.document:*eikonal-strict*)
           (cerror "继续（吞掉这个错误）" "~a" condition)
           (note-error-once (or ,context (base:definition-source)) condition)))))
