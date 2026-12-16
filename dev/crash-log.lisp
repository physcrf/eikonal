;;; crash-log.lisp --- 未处理条件的持久记录（RUN.LISP 的 debugger hook 用）。
;;;
;;; 为什么单独一个文件：RUN.LISP 的 hook 只能把 "!!! UNHANDLED ..." 写进
;;; *ERROR-OUTPUT*（终端）。终端一关、一滚，崩溃原因就没了 —— 2026-12-11 两次
;;; 「回合进行中编辑器退出」就是这么丢掉的：会话记录只剩「上一次回合在编辑器退出时
;;; 被打断」，没有任何 condition，事后查不出来。这里把同一份信息落进状态目录的
;;; crash-<universal-time>.log，下一次至少能回答「哪个线程、什么条件、栈在哪」。
;;;
;;; 只依赖 CL + SB-DEBUG/SB-EXT：这个文件在 bootstrap 之前就被 RUN.LISP 加载，那时
;;; quicklisp / asdf 都还没有。日志是临时诊断，尽量放 `$TMPDIR/eikonal/logs/`
;;;（通常 `/tmp/eikonal/logs/`），不放 `~/.eikonal.d/` 这种同步的用户状态目录。
;;;
;;; 2026-12-14：光在 handler 里写日志还不够 —— RUN.LISP 原来用 HANDLER-CASE 包
;;; EIKONAL，而 HANDLER-CASE 是**先拆栈再跑 handler**，写下来的「栈」只剩 load 帧
;;; （启动崩溃 invalid number of arguments: 1 就这么丢的）。CALL-WITH-CRASH-REPORT
;;; 用 HANDLER-BIND，在信号时刻抓栈，日志里才是真正的落笔点。
;;;
;;; 手动探针：dev/probes/check-crash-log.lisp。

(defpackage #:eikonal.crash-log
  (:use #:cl)
  (:export #:*crash-log-directory*
           #:crash-log-directory
           #:write-crash-log
           #:capture-backtrace
           #:call-with-crash-report))

(in-package #:eikonal.crash-log)

(defparameter *crash-log-directory* nil
  "崩溃日志写到哪个目录；NIL = 运行时算（见 CRASH-LOG-DIRECTORY）。

探针把它绑到临时目录，生产路径不碰。")

(defun crash-log-directory ()
  "崩溃日志目录：`$TMPDIR/eikonal/logs/`（通常 `/tmp/eikonal/logs/`）。"
  (or *crash-log-directory*
      (let* ((tmp (sb-ext:posix-getenv "TMPDIR"))
             (root (pathname (if (and tmp (plusp (length tmp)))
                                 (concatenate 'string tmp "/")
                                 "/tmp/"))))
        (merge-pathnames "eikonal/logs/" root))))

(defun write-crash-log (condition &key thread (how "unhandled") backtrace
                                     (backtrace-count 80))
  "把 CONDITION 写进 <临时目录>/eikonal/logs/crash-<universal-time>.log，返回路径；失败给 NIL。

THREAD 是线程名（字符串或 NIL），HOW 说明是谁写的（debugger hook / outer handler /
回合线程）。BACKTRACE 非 NIL 时原样写进日志（由 CAPTURE-BACKTRACE 在信号时刻抓好），
否则在这里现抓 BACKTRACE-COUNT 帧。写盘和回溯都用 IGNORE-ERRORS 包着：崩溃路径上
再抛一个错只会把现场搞得更糟。"
  (let ((path
          (ignore-errors
            (let* ((directory (crash-log-directory))
                   (path (merge-pathnames
                          (format nil "crash-~d.log" (get-universal-time))
                          directory)))
              (ensure-directories-exist path)
              path))))
    (when path
      (ignore-errors
        (with-open-file (out path :direction :output
                                  :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
          (multiple-value-bind (second minute hour day month year)
              (decode-universal-time (get-universal-time))
            (format out "!!! UNHANDLED ~a~%time: ~4,'0d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d~%"
                    (type-of condition) year month day hour minute second))
          (format out "unix: ~d~%thread: ~@[~a~]~%how: ~a~%condition: ~a~%~%"
                  (get-universal-time) thread how condition)
          (format out "--- backtrace ---~%")
          (if backtrace
              (write-string backtrace out)
              (ignore-errors
                (sb-debug:print-backtrace :stream out :count backtrace-count)))
          (finish-output out))))
    path))


;;; ---------------------------------------------------------------------------
;;; 信号时刻的现场（RUN.LISP 的外层用）
;;; ---------------------------------------------------------------------------

(defun current-thread-name ()
  "当前线程名（字符串或 NIL）。

不能直接写 BT:THREAD-NAME：这个文件在 bootstrap 之前读，bordeaux-threads 还不存在；
运行时按包名查一下，没有就答 NIL。"
  (let ((package (find-package "BORDEAUX-THREADS")))
    (when package
      (let ((name-fn (find-symbol "THREAD-NAME" package))
            (current-fn (find-symbol "CURRENT-THREAD" package)))
        (when (and name-fn current-fn
                   (fboundp name-fn) (fboundp current-fn))
          (ignore-errors (funcall name-fn (funcall current-fn))))))))

(defun capture-backtrace (&key (count 200))
  "把当前栈抓成字符串；失败给空串。必须在信号时刻调用（HANDLER-BIND 里）。

HANDLER-CASE 的 handler 跑在栈已经拆掉之后，那时抓到的只有 load 帧 —— 2026-12-14
的启动崩溃就是这么看不见落笔点的。"
  (with-output-to-string (out)
    (ignore-errors
      (sb-debug:print-backtrace :stream out :count count))))

(defun call-with-crash-report (thunk &key (how "outer handler") (label "outer")
                                    (stream *error-output*) (exit-code 4))
  "跑 THUNK；它信号 ERROR 时，在**拆栈之前**把现场写进终端和 crash 日志。

和 HANDLER-CASE 的差别就是「什么时候抓栈」：HANDLER-BIND 的 handler 在信号现场跑，
所以 WRITE-CRASH-LOG 能拿到真正出事的函数帧；HANDLER-CASE 要等栈拆完才跑 handler。

EXIT-CODE 非 NIL 时用 SB-EXT:EXIT 退出（生产路径）；NIL 时正常返回 :REPORTED，
给探针用，不会杀掉进程。"
  (block report
    (handler-bind
        ((error
           (lambda (condition)
             (let ((backtrace (capture-backtrace)))
               (ignore-errors
                 (format stream "~&!!! UNHANDLED (~a) ~a~%   ~a~%"
                         label (type-of condition) condition)
                 (write-string backtrace stream)
                 (finish-output stream))
               (ignore-errors
                 (write-crash-log condition
                                  :thread (current-thread-name)
                                  :how how
                                  :backtrace backtrace))
               (if exit-code
                   (sb-ext:exit :code exit-code)
                   (return-from report :reported))))))
      (funcall thunk))))
