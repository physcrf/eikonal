;;; check-bounded-backtrace.lisp --- 崩溃/看门狗打栈不能把堆吃光。
;;;
;;;   sbcl --no-userinit --non-interactive --load dev/probes/check-bounded-backtrace.lisp
;;;
;;; 2026-12-16 用户报 eikonal 崩：画公式时按 C-c，debugger hook 的
;;; `trivial-backtrace:print-backtrace-to-stream` 在 SBCL 上把
;;; *PRINT-LENGTH*/*PRINT-LEVEL* 绑成 NIL，于是某个帧参数（整页 layout / 公式盒
;;; 树）被无界 pretty-print，先 HEAP-EXHAUSTED 再 Control stack exhausted。
;;;
;;; 判据：
;;;   A. 同一组有界打印设置 + :ARGUMENT-LIMIT 打 20 万元素的帧参数，输出有界；
;;;   B. RUN.LISP 的 debugger hook 不再调 TRIVIAL-BACKTRACE 的无界入口；
;;;   C. 聊天看门狗的跨线程打栈走同一个有界实现。
;;; 手动探针，不进 make test。

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun read-file-text (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (loop for line = (read-line in nil nil)
            while line do (write-line line out)))))

;;; A. 有界打印设置本身。帧参数必须真的活着，否则编译器会把参数从调试信息里删掉。
(declaim (optimize (debug 3)))
(defun probe-print-large-frame (payload)
  (let ((text
          (with-output-to-string (out)
            (let ((sb-ext:*debug-print-variable-alist*
                    (list* (cons '*print-length* 12)
                           (cons '*print-level* 6)
                           (cons '*print-circle* t)
                           (cons '*print-pretty* nil)
                           sb-ext:*debug-print-variable-alist*)))
              (sb-debug:print-backtrace :stream out :count 80 :argument-limit 4096)))))
    (length payload)
    text))

(let* ((payload (loop for i below 200000 collect i))
       (text (probe-print-large-frame payload)))
  (check "大帧参数的栈输出被 PRINT-LENGTH/LEVEL 与 ARGUMENT-LIMIT 截断"
         (< (length text) 100000)
         (format nil "~d chars (unbounded would be ~d+)" (length text) (* 200000 2))))

;;; B/C. 静态接线：两处真正生产路径必须走有界打印。
(let ((run (read-file-text (merge-pathnames "../../run.lisp" *load-truename*)))
      (watchdog (read-file-text
                 (merge-pathnames "../../code/chat/watchdog.lisp" *load-truename*))))
  (check "run.lisp 的 debugger hook 用 sb-debug 有界打栈"
         (and (search "sb-debug:print-backtrace" run)
              (search ":argument-limit" run)
              (not (search "trivial-backtrace:print-backtrace-to-stream" run))))
  (check "run.lisp 的无界 TRIVIAL-BACKTRACE 入口已删除"
         (not (search "trivial-backtrace" run)))
  (check "看门狗跨线程打栈改成有界实现"
         (and (search "%chat-watchdog-print-backtrace" watchdog)
              (search ":argument-limit" watchdog)
              (search "sb-debug:print-backtrace" watchdog))))

(format t "~&@@@ 有界打栈探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BOUNDED-BACKTRACE-OK~%") (sb-ext:exit :code 0))
    (progn (format t "~&@@@ BOUNDED-BACKTRACE-FAILED~%") (sb-ext:exit :code 1)))
