;;; 审计：with-noted-errors / platform-query 的语义与线程安全（Q2-B1 / Q3）。
;;;
;;;   sbcl --non-interactive --load check-query-errors.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 1. 语义：成功返回 body 的值；出错返回 NIL，且同一位置只写一行；
;;; 2. 线程安全：重画线程与命令线程会同时写去重表——SBCL 会报
;;;    `Unsafe concurrent operations on #<HASH-TABLE ...>`（check-chat-surface
;;;    抓到过一次），所以这里用多个线程压一下；

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defmacro capturing-error-output (&body body)
  "跑 BODY，返回 (values body 的值，写到 *ERROR-OUTPUT* 的文本)。"
  `(let ((stream (make-string-output-stream)))
     (let ((*error-output* stream))
       (values (progn ,@body) (get-output-stream-string stream)))))

(let ((value nil) (text nil))
  (multiple-value-setq (value text)
    (capturing-error-output
      (eikonal.editor.base::with-noted-errors ("check:success")
        (+ 1 2))))
  (check "成功时返回 body 的值" (eql 3 value) value)
  (check "成功时不写错误输出" (string= "" text) text))

(multiple-value-bind (value text)
    (capturing-error-output
      (eikonal.editor.base::with-noted-errors ("check:error-once")
        (error "第一次失败")))
  (check "出错时返回 NIL" (null value) value)
  (check "出错时写一行" (search "check:error-once" text) text)
  (check "错误文本带原因" (search "第一次失败" text) text))

(let ((stream (make-string-output-stream)))
  (let ((*error-output* stream))
    (eikonal.editor.base::note-error-once "check:dedupe" (make-condition 'simple-error :format-control "重复失败"))
    (eikonal.editor.base::note-error-once "check:dedupe" (make-condition 'simple-error :format-control "重复失败"))
    (eikonal.editor.base::note-error-once "check:dedupe" (make-condition 'simple-error :format-control "重复失败")))
  (let ((lines (remove-if (lambda (line) (string= "" line))
                          (uiop:split-string (get-output-stream-string stream)
                                             :separator '(#\Newline)))))
    (check "同一位置只写一行" (eql 1 (length lines)) lines)))

;;; 并发：8 个线程各写 200 次（各自独立的 *ERROR-OUTPUT* 与上下文），
;;; 只要没有线程被 SBCL 的 hash-table 并发检查打断、每线程恰好一行，就算过。
(let* ((threads
         (loop for index below 8
               collect (let ((stream (make-string-output-stream))
                             (context (format nil "check:thread-~d" index)))
                         (sb-thread:make-thread
                          (lambda ()
                            (let ((*error-output* stream))
                              (dotimes (n 200)
                                (eikonal.editor.base::note-error-once
                                 context
                                 (make-condition 'simple-error
                                                 :format-control "并发失败"))))
                            stream)))))
       (streams (mapcar #'sb-thread:join-thread threads))
       (lines (loop for stream in streams
                    append (remove-if (lambda (line) (string= "" line))
                                      (uiop:split-string (get-output-stream-string stream)
                                                         :separator '(#\Newline))))))
  (check "多线程写去重表不报并发错误（每线程 join 成功）"
         (eql 8 (length streams))
         (length streams))
  (check "并发下每个位置仍然只写一行" (eql 8 (length lines))
         (format nil "~d 行" (length lines))))

(unless (report-audit :label "查询错误去重")
  (uiop:quit 1))
(format t "~&@@@ QUERY-ERRORS-OK~%")
(finish-output)
