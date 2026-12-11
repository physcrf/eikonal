;;; check-crash-log.lisp --- 崩溃日志真的落盘、内容能定位（2026-12-11）。
;;;
;;;   sbcl --no-userinit --non-interactive --load dev/probes/check-crash-log.lisp
;;;
;;; 用户报「回合进行中编辑器连续退出两次」，事后只剩聊天里一条「上一次回合在编辑器退出
;;; 时被打断」——因为 RUN.LISP 的 debugger hook 只写终端。这个探针查三件事：
;;;
;;;   1. `eikonal.crash-log:write-crash-log` 在临时目录里落一个文件，里面有线程名、
;;;      condition 和回溯头；
;;;   2. 目录不可写时返回 NIL 而不是再抛一个错（崩溃路径上不能再崩）；
;;;   3. 默认目录回落到 ~/.eikonal.d/，且 RUN.LISP 真的接上了这个入口。
;;;
;;; 不需要 bootstrap：crash-log.lisp 的契约就是「只依赖 CL + SB-DEBUG」。
;;; 手动探针，不进 make test。

(load (merge-pathnames "../crash-log.lisp" *load-truename*))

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

(defun count-substring (needle haystack)
  (loop with step = (length needle)
        for start = (search needle haystack)
        then (search needle haystack :start2 (+ start step))
        while start count 1))

(let* ((directory (merge-pathnames (format nil "eikonal-crash-log-probe-~d/"
                                           (get-universal-time))
                                   #p"/tmp/"))
       (eikonal.crash-log:*crash-log-directory* directory)
       (condition (make-condition 'simple-error :format-control "probe boom"))
       (path (eikonal.crash-log:write-crash-log
              condition :thread "probe thread" :how "probe"))
       (text (and path (probe-file path) (read-file-text path))))
  (check "写出一个 crash 文件" (and path (probe-file path))
         (and path (namestring path)))
  (check "文件头点明条件类型" (and text (search "UNHANDLED SIMPLE-ERROR" text)))
  (check "线程名在文件里" (and text (search "thread: probe thread" text)))
  (check "how 在文件里" (and text (search "how: probe" text)))
  (check "condition 文本在文件里" (and text (search "probe boom" text)))
  (check "回溯段在文件里" (and text (search "--- backtrace ---" text)))
  ;; 目录不可写：返回 NIL，且不要信号。
  (check "不可写目录安静失败"
         (let ((eikonal.crash-log:*crash-log-directory* #p"/proc/eikonal-probe/"))
           (handler-case
               (null (eikonal.crash-log:write-crash-log
                      condition :thread "x" :how "probe"))
             (error () nil))))
  (setf eikonal.crash-log:*crash-log-directory* nil)
  (check "默认目录回落到 ~/.eikonal.d/"
         (and (search "/.eikonal.d/"
                      (namestring (eikonal.crash-log:crash-log-directory)))
              t)
         (namestring (eikonal.crash-log:crash-log-directory))))

;;; 静态接线：run.lisp 必须加载这个文件，并在两个 hook 里都调用它。
(let ((text (read-file-text (merge-pathnames "../../run.lisp" *load-truename*))))
  (check "run.lisp 加载 dev/crash-log.lisp"
         (and (search "dev/crash-log.lisp" text) t))
  (check "两个 hook 都写崩溃日志"
         (>= (count-substring "eikonal.crash-log:write-crash-log" text) 2)))

(format t "~&@@@ 崩溃日志探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CRASH-LOG-OK~%") (sb-ext:exit :code 0))
    (progn (format t "~&@@@ CRASH-LOG-FAILED~%") (sb-ext:exit :code 1)))
