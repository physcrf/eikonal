;;; 审计共用的小工具：计数、逐条报告、汇总，以及失败/超时的现场快照。
;;;
;;; 用法（audits 里的脚本先 load ../bootstrap.lisp，再 load 本文件）：
;;;   (load (merge-pathnames "audit-support.lisp" *load-truename*))
;;;
;;; 约定不变：每个审计仍自己决定怎么汇总（有的写「检查数」，有的写「N 项」），
;;; 这个文件只把最容易抄漂的 `CHECK` 与两个计数器收在一处。
;;;
;;; DL1 D3（2026-11-19）：断言失败时把当前 buffer / 焦点 / 事件环 / 截图落到
;;; `dev/audits/_failure-<name>/`，失败日志带 `@@@ dump <dir>`；门禁设置了
;;; `EIKONAL_AUDIT_TIMEOUT` 时再起一个看门狗，在超时前 dump 一次（被 timeout 杀掉
;;; 之前留下现场）。
(cl:in-package #:cl-user)

(defvar *checks* 0
  "本审计已执行的检查数。")

(defvar *failures* 0
  "本审计失败的检查数。")

(defvar *audit-finished-p* nil
  "REPORT-AUDIT 置真；看门狗看到就退出，避免正常跑完还写一份假现场。")

(defvar *failure-dump-directory* nil
  "最近一次失败现场目录的 namestring，供 REPORT-AUDIT/门禁引用。")

(defvar *failure-dump-written-p* nil
  "只 dump 第一次失败；后面的失败只计数，不重复写盘。")

;;; ---------------------------------------------------------------------------
;;; 现场快照（DL1 D3）
;;; ---------------------------------------------------------------------------

(defun audit-name ()
  "审计名：优先 EIKONAL_AUDIT_NAME，否则当前 LOAD 的脚本名（去掉 check- 前缀）。

`CHECK` 在脚本被 LOAD 的期间调用，此时 `*LOAD-TRUENAME*` 就是那个脚本；分组
runner 逐个 LOAD 成员时也是各自的名字。"
  (or (let ((env (uiop:getenv "EIKONAL_AUDIT_NAME")))
        (and env (plusp (length env)) env))
      (when *load-truename*
        (let ((name (pathname-name *load-truename*)))
          (when name
            (if (and (> (length name) 6) (string= name "check-" :end1 6))
                (subseq name 6)
                name))))
      "audit"))

(defun audit-directory ()
  (if *load-truename*
      (uiop:pathname-directory-pathname *load-truename*)
      (uiop:getcwd)))

(defun %audit-live-frame ()
  "The frame a failure dump should describe, or NIL in headless audits."
  (or (ignore-errors
        (let ((frame (and (find-package "EIKONAL.EDITOR.BASE")
                          (find-symbol "EVAL-TARGET-FRAME" "EIKONAL.EDITOR.BASE"))))
          (and frame (fboundp frame) (funcall frame))))
      (ignore-errors
        (let ((symbol (find-symbol "*APPLICATION-FRAME*" "EIKONAL.CLIM")))
          (and symbol (boundp symbol) (symbol-value symbol))))))

(defun %audit-current-buffer (frame)
  (or (ignore-errors
        (let ((symbol (find-symbol "EDITOR-PAGE-BUFFER" "EIKONAL.EDITOR.BASE")))
          (and symbol (fboundp symbol) (funcall symbol frame))))
      (ignore-errors
        (let ((symbol (find-symbol "CURRENT-BUFFER" "EIKONAL.EDITOR.BASE")))
          (and symbol (fboundp symbol) (funcall symbol))))))

(defun %audit-buffer-plist (buffer)
  (when buffer
    (list :name (ignore-errors
                  (funcall (find-symbol "NAME" "EIKONAL.ESCLADOS.UTILITIES") buffer))
          :class (class-name (class-of buffer))
          :modified (ignore-errors
                      (let ((symbol (find-symbol "BUFFER-MODIFIED-P"
                                                 "EIKONAL.BASE")))
                        (and symbol (funcall symbol buffer))))
          :revision (ignore-errors
                      (let ((symbol (find-symbol "DOCUMENT-REVISION"
                                                 "EIKONAL.DOCUMENT")))
                        (and symbol (funcall symbol buffer))))
          :text (ignore-errors
                  (let ((text (funcall (find-symbol "BUFFER-TEXT"
                                                    "EIKONAL.BASE")
                                       buffer)))
                    (when (stringp text)
                      (subseq text 0 (min (length text) 65536))))))))

(defun %audit-state-plist (frame)
  (let ((base (find-package "EIKONAL.EDITOR.BASE")))
    (list :time (get-universal-time)
          :audit (audit-name)
          :frame (and frame (princ-to-string frame))
          :frame-state (and frame (ignore-errors
                                    (funcall (find-symbol "FRAME-STATE"
                                                          "EIKONAL.CLIM")
                                             frame)))
          :focus (and frame
                      (ignore-errors
                        (let* ((target (funcall (find-symbol "FOCUS-TARGET" base)
                                                frame))
                               (kind (find-symbol "FOCUS-TARGET-KIND" base))
                               (owner (find-symbol "FOCUS-TARGET-OWNER" base))
                               (pane (find-symbol "FOCUS-TARGET-PANE" base)))
                          (list :kind (funcall kind target)
                                :owner (funcall owner target)
                                :pane (and (funcall pane target)
                                           (class-name
                                            (class-of (funcall pane target))))))))
          :chat-focus (and frame
                           (ignore-errors
                             (funcall (find-symbol "FRAME-CHAT-FOCUS" base) frame)))
          :editor-read-busy (and frame
                                 (ignore-errors
                                   (funcall (find-symbol "FRAME-EDITOR-READ" base)
                                            frame)))
          :buffers (and frame
                        (ignore-errors
                          (mapcar #'%audit-buffer-plist
                                  (funcall (find-symbol "BUFFERS"
                                                        "EIKONAL.ESCLADOS.FRAME")
                                           frame))))
          :current-buffer (%audit-buffer-plist (%audit-current-buffer frame))
          :trace (and frame
                      (ignore-errors
                        (funcall (or (find-symbol "INPUT-TRACE-ENTRIES-PLIST"
                                                  base)
                                     (find-symbol "INPUT-TRACE-ENTRIES" base))
                                 frame :limit 50))))))

(defun %write-sexp (path value)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-readably* t) (*print-pretty* t))
      (prin1 value out)
      (terpri out)))
  path)

(defun %audit-screenshot (frame directory)
  (when (and frame (find-package "EIKONAL.EDITOR.BASE"))
    (let ((symbol (find-symbol "FRAME-SCREENSHOT" "EIKONAL.EDITOR.BASE")))
      (when (and symbol (fboundp symbol))
        (let ((ppm (merge-pathnames "screenshot.ppm" directory)))
          (handler-case
              (progn
                (funcall symbol frame :path ppm)
                ;; 有 ImageMagick 就留 PNG；没有就留 PPM，现场一样能看。
                (let ((png (merge-pathnames "screenshot.png" directory)))
                  (handler-case
                      (progn
                        (uiop:run-program
                         (list "convert" (namestring ppm) (namestring png))
                         :output :string :error-output :string)
                        (ignore-errors (delete-file ppm))
                        png)
                    (error () ppm))))
            (error (condition)
              (format t "~&@@@ dump 截图失败：~a~%" condition)
              nil)))))))

(defun dump-audit-state (&key reason detail)
  "Write one failure scene and answer its directory namestring.

REASON is :FAILURE or :TIMEOUT.  Never signals: a broken dump must not mask the
audit result it is trying to preserve."
  (handler-case
      (let* ((name (audit-name))
             (directory (merge-pathnames
                         (format nil "_failure-~a/" name)
                         (audit-directory)))
             (frame (%audit-live-frame))
             (state (%audit-state-plist frame)))
        (ensure-directories-exist (merge-pathnames "state.sexp" directory))
        (%write-sexp (merge-pathnames "state.sexp" directory)
                     (list* :reason reason :detail detail state))
        (let ((buffer (getf state :current-buffer)))
          (when (and buffer (getf buffer :text))
            (with-open-file (out (merge-pathnames "buffer.txt" directory)
                                 :direction :output :if-exists :supersede
                                 :external-format :utf-8)
              (write-string (getf buffer :text) out))))
        (%write-sexp (merge-pathnames "trace.sexp" directory)
                     (or (getf state :trace) '()))
        (%audit-screenshot frame directory)
        (with-open-file (out (merge-pathnames "README.txt" directory)
                             :direction :output :if-exists :supersede
                             :external-format :utf-8)
          (format out "audit: ~a~%reason: ~a~%time: ~a~%~
                       ~%state.sexp   frame/focus/buffers/current buffer~%~
                       trace.sexp   last 50 input events~%~
                       buffer.txt    current buffer text (up to 64 KiB)~%~
                       screenshot.*  live window, when a frame exists~%"
                  name reason (get-universal-time)))
        (setf *failure-dump-directory* (namestring directory)
              *failure-dump-written-p* t)
        (namestring directory))
    (error (condition)
      (format t "~&@@@ dump 失败：~a~%" condition)
      nil)))

(defun %failure-dump (detail)
  (unless *failure-dump-written-p*
    (let ((directory (dump-audit-state :reason :failure :detail detail)))
      (when directory
        (format t "~&@@@ dump ~a~%" directory)))))

(defvar *failure-watchdog* nil
  "Thread that dumps shortly before the gate's TIMEOUT kills this process.")

(defun start-failure-watchdog ()
  "Arm a dump for EIKONAL_AUDIT_TIMEOUT; only gate runs set that variable."
  (let ((timeout (ignore-errors
                   (parse-integer (or (uiop:getenv "EIKONAL_AUDIT_TIMEOUT") "")
                                  :junk-allowed t))))
    (when (and timeout (> timeout 20) (null *failure-watchdog*))
      (setf *failure-watchdog*
            (sb-thread:make-thread
             (lambda ()
               (sleep (max 5 (- timeout 15)))
               (unless *audit-finished-p*
                 (format t "~&@@@ dump-before-timeout (~as)~%" timeout)
                 (dump-audit-state :reason :timeout
                                   :detail (format nil "gate timeout ~as" timeout))))
             :name "audit failure dump watchdog")))))

(defun stop-failure-watchdog ()
  (setf *audit-finished-p* t))

(start-failure-watchdog)

(defun reset-audit ()
  "把计数清零；一个进程里连续跑多个审计时用。"
  (setf *checks* 0
        *failures* 0
        *failure-dump-written-p* nil
        *audit-finished-p* nil)
  (values))

(defun check (name ok &optional detail)
  "记一条检查：NAME 是给人看的描述，OK 是结果，DETAIL 只在需要时打印。"
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (%failure-dump (list :check name :detail detail)))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun report-audit (&key (label "检查"))
  "打印汇总；有失败时返回 NIL，否则 T。"
  (stop-failure-watchdog)
  (format t "~&@@@ ~a数 = ~d，失败数 = ~d~%" label *checks* *failures*)
  (when *failure-dump-directory*
    (format t "~&@@@ dump-directory ~a~%" *failure-dump-directory*))
  (finish-output)
  (zerop *failures*))
