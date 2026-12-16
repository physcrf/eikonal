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
;;;   3. 默认目录回落到临时 `eikonal/logs/`（不放 ~/.eikonal.d/），且 RUN.LISP 真的接上了这个入口；
;;;   4. CALL-WITH-CRASH-REPORT 在**信号时刻**抓栈：日志里有最内层的帧，
;;;      而不是只有 load 帧（HANDLER-CASE 的 handler 跑在拆栈之后）。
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

(defun probe-temp-root ()
  "探针的临时根目录：EIKONAL_CRASH_PROBE_DIR（沙箱里 /tmp 可能只读），否则 /tmp/。"
  (let ((env (sb-ext:posix-getenv "EIKONAL_CRASH_PROBE_DIR")))
    (pathname (cond ((null env) "/tmp/")
                    ((zerop (length env)) "/tmp/")
                    ((char= #\/ (char env (1- (length env)))) env)
                    (t (concatenate 'string env "/"))))))

(defparameter *probe-temp-root*
  (merge-pathnames
   (format nil "eikonal-crash-log-probe-~d/" (get-universal-time))
   (probe-temp-root)))

(defun read-file-text (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (loop for line = (read-line in nil nil)
            while line do (write-line line out)))))

(let* ((directory *probe-temp-root*)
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
  (check "默认目录回落到临时 eikonal/logs（不是 ~/.eikonal.d）"
         (let ((directory
                 (namestring (eikonal.crash-log:crash-log-directory))))
           (and (search "/eikonal/logs/" directory)
                (not (search "/.eikonal.d/" directory))))
         (namestring (eikonal.crash-log:crash-log-directory))))

;;; 信号时刻抓栈（2026-12-14）：HANDLER-CASE 的 handler 跑在栈拆掉之后，日志里只剩
;;; load 帧；CALL-WITH-CRASH-REPORT 用 HANDLER-BIND，在出事的现场抓。判据：日志正文里
;;; 必须出现最内层那个函数名，而不只是 RUN.LISP 的 load 帧。
(defun probe-boom-deep (n)
  (if (zerop n)
      (error "probe deep boom")
      (1+ (probe-boom-deep (1- n)))))

(let* ((directory (merge-pathnames
                   (format nil "eikonal-crash-probe-~d/" (get-universal-time))
                   *probe-temp-root*))
       (eikonal.crash-log:*crash-log-directory* directory)
       (result (eikonal.crash-log:call-with-crash-report
                (lambda () (probe-boom-deep 3))
                :how "probe outer" :exit-code nil
                :stream (make-broadcast-stream))))
  (check "CALL-WITH-CRASH-REPORT 不退出，答 :REPORTED" (eq result :reported))
  (let* ((files (directory (merge-pathnames "crash-*.log" directory)))
         (texts (mapcar #'read-file-text files)))
    (check "信号时刻写出了日志" (plusp (length files)))
    (check "日志里有最内层的帧 PROBE-BOOM-DEEP"
           (and (some (lambda (text) (search "PROBE-BOOM-DEEP" text)) texts) t))
    (check "日志里有调用链中间的帧 CALL-WITH-CRASH-REPORT"
           (and (some (lambda (text) (search "CALL-WITH-CRASH-REPORT" text)) texts)
                t))))

;;; 静态接线：run.lisp 必须加载这个文件，外层走信号时刻入口，hook 仍然写日志。
(let ((text (read-file-text (merge-pathnames "../../run.lisp" *load-truename*))))
  (check "run.lisp 加载 dev/crash-log.lisp"
         (and (search "dev/crash-log.lisp" text) t))
  (check "外层走信号时刻抓栈的入口"
         (and (search "eikonal.crash-log:call-with-crash-report" text) t))
  (check "debugger hook 仍写崩溃日志"
         (and (search "eikonal.crash-log:write-crash-log" text) t)))

(format t "~&@@@ 崩溃日志探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CRASH-LOG-OK~%") (sb-ext:exit :code 0))
    (progn (format t "~&@@@ CRASH-LOG-FAILED~%") (sb-ext:exit :code 1)))
