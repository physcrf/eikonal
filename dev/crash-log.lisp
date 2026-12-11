;;; crash-log.lisp --- 未处理条件的持久记录（RUN.LISP 的 debugger hook 用）。
;;;
;;; 为什么单独一个文件：RUN.LISP 的 hook 只能把 "!!! UNHANDLED ..." 写进
;;; *ERROR-OUTPUT*（终端）。终端一关、一滚，崩溃原因就没了 —— 2026-12-11 两次
;;; 「回合进行中编辑器退出」就是这么丢掉的：会话记录只剩「上一次回合在编辑器退出时
;;; 被打断」，没有任何 condition，事后查不出来。这里把同一份信息落进状态目录的
;;; crash-<universal-time>.log，下一次至少能回答「哪个线程、什么条件、栈在哪」。
;;;
;;; 只依赖 CL + SB-DEBUG：这个文件在 bootstrap 之前就被 RUN.LISP 加载，那时
;;; quicklisp / asdf 都还没有。状态目录优先用已经加载的 EIKONAL.CHAT 的
;;; CHAT-STATE-DIRECTORY，没有就回落到 ~/.eikonal.d/（与那个函数的默认值同一处）。
;;;
;;; 手动探针：dev/probes/check-crash-log.lisp。

(defpackage #:eikonal.crash-log
  (:use #:cl)
  (:export #:*crash-log-directory*
           #:crash-log-directory
           #:write-crash-log))

(in-package #:eikonal.crash-log)

(defparameter *crash-log-directory* nil
  "崩溃日志写到哪个目录；NIL = 运行时算（见 CRASH-LOG-DIRECTORY）。

探针把它绑到临时目录，生产路径不碰。")

(defun crash-log-directory ()
  "崩溃日志目录：已加载的 EIKONAL.CHAT 说了算，否则 ~/.eikonal.d/。"
  (or *crash-log-directory*
      (let ((package (find-package "EIKONAL.CHAT")))
        (when package
          (let ((fn (find-symbol "CHAT-STATE-DIRECTORY" package)))
            (when (and fn (fboundp fn))
              (ignore-errors (funcall fn))))))
      (merge-pathnames ".eikonal.d/" (user-homedir-pathname))))

(defun write-crash-log (condition &key thread (how "unhandled")
                                     (backtrace-count 80))
  "把 CONDITION 写进 <状态目录>/crash-<universal-time>.log，返回路径；失败给 NIL。

THREAD 是线程名（字符串或 NIL），HOW 说明是谁写的（debugger hook / outer handler /
回合线程）。写盘和回溯都用 IGNORE-ERRORS 包着：崩溃路径上再抛一个错只会把现场搞得更糟。"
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
          (ignore-errors
            (sb-debug:print-backtrace :stream out :count backtrace-count))
          (finish-output out))))
    path))
