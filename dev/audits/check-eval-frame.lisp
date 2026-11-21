;;; 审计：DL1 D0/D1/D2——活窗口的 :eval-frame / :screenshot / :trace。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eval-frame.lisp
;;;
;;; 回答的问题：socket 线程能不能在**用户正在跑的 frame** 里求值（而不是自己另起
;;; 一个线程读不到 `*application-frame*`）？截图是否落到文件、尺寸是否为正？事件环
;;; 是否记下了坐标与焦点？没有 frame 时是否明确失败？
;;;
;;; 2026-11-19 建：此前 :eval-frame / :screenshot / :trace 三个 op 都不存在，
;;; 开发环路只能靠冷启动验证。
(cl:in-package #:cl-user)

(require :sb-bsd-sockets)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-eval-frame-state/"
                                   (uiop:temporary-directory))))
(ensure-directories-exist (uiop:getenv "EIKONAL_STATE_DIR"))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; This audit drives the eval channel (run.sh 默认带 --dev，自 2026-11-21);
;; :eval-frame is write-class since
;; 2026-11-21 and needs the deployment gate.  The gate-off case is asserted below.
(sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" "1" 1)

(defparameter *socket-path*
  (merge-pathnames "eikonal-eval-frame.sock" (uiop:temporary-directory)))
(defparameter *ppm-path*
  (merge-pathnames "eikonal-eval-frame.ppm" (uiop:temporary-directory)))
(defparameter *frame* nil)

(defun socket-request (request)
  (let ((socket (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (sb-bsd-sockets:socket-connect socket (namestring *socket-path*))
    (let ((stream (sb-bsd-sockets:socket-make-stream
                   socket :input t :output t :buffering :full
                   :external-format :utf-8)))
      (unwind-protect
           (let ((*read-eval* nil))
             (write request :stream stream)
             (terpri stream)
             (force-output stream)
             (read stream nil :eof))
        (close stream)
        (sb-bsd-sockets:socket-close socket)))))

(defun start-frame ()
  (setf *frame*
        (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
  (eikonal.clim.sys:make-process
   (lambda () (eikonal.clim:run-frame-top-level *frame*))
   :name "eval-frame audit")
  (wait-until (lambda ()
                (and (eq (eikonal.clim:frame-state *frame*) :enabled)
                     (eikonal.clim.internals::frame-process *frame*)))
              :seconds 30)
  (eikonal.editor.base::register-eval-frame *frame*)
  *frame*)

(defun top-level-mirror-ready-p ()
  (let* ((top (eikonal.clim:frame-top-level-sheet *frame*))
         (mirror (and top (eikonal.clim:sheet-direct-mirror top))))
    (and mirror (eikonal.clim.render:image-mirror-image mirror))))

(unwind-protect
     (progn
       (eikonal.editor.base::start-eval-socket :path *socket-path*)

       ;; 1. 没有登记 frame 时，:eval-frame 必须明确失败（不是悄悄在别处求值）。
       (check "无 frame 时 :eval-frame 明确失败"
              (let ((row (socket-request '(:op :eval-frame :form "(+ 1 2)"))))
                (and (eq (getf row :status) :failed)
                     (search "no live frame" (getf row :error)))))

       (start-frame)
       (check "frame 创建后注册为 eval 目标"
              (eq *frame* (eikonal.editor.base::eval-target-frame)))

       (check "frame 已画出 mirror"
              (wait-until #'top-level-mirror-ready-p :seconds 20))
       (check "启动时 frame:buffers 包含当前 *scratch*（bridge 不误报无桥）"
              (let ((buffers (eikonal.esclados.frame:buffers *frame*)))
                (and buffers
                     (find "*scratch*" buffers
                           :key (lambda (buffer)
                                  (ignore-errors
                                    (eikonal.esclados.utils:name buffer)))
                           :test #'equal))))

       ;; 1.4 运行时写闸关着时，:eval-frame 必须拒绝；只开 socket 不是后门。
       (let ((saved (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
         (unwind-protect
              (progn
                (sb-posix:unsetenv "EIKONAL_AGENT_RUNTIME_WRITE")
                (check ":eval-frame 没开运行时写闸时拒绝"
                       (let ((row (socket-request
                                   '(:op :eval-frame :form "(+ 1 2)"))))
                         (and (eq (getf row :status) :failed)
                              (search "EIKONAL_AGENT_RUNTIME_WRITE"
                                      (getf row :error))))))
           (if (and saved (plusp (length saved)))
               (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" saved 1)
               (sb-posix:unsetenv "EIKONAL_AGENT_RUNTIME_WRITE"))))

       ;; 1.5 交接 deadline 是墙钟，不是循环次数：frame 线程里的 thunk 超过
       ;; SECONDS 时必须按时报错；超时后 slot 要释放，下一次交接仍可用。
       ;; 2026-11-21：bridge 曾持 pending 锁跑 thunk，等待方拿不到锁，:seconds 形同虚设。
       (check "editor-call-on-frame 到点报错（不等 thunk 结束）"
              (let ((started (get-internal-real-time)))
                (handler-case
                    (progn
                      (eikonal.editor.base::editor-call-on-frame
                       *frame* (lambda () (sleep 1.0) :late) :seconds 0.2)
                      nil)
                  (error (condition)
                    (and (search "没有完成这次读取" (princ-to-string condition))
                         (< (/ (- (get-internal-real-time) started)
                               internal-time-units-per-second)
                            0.8))))))
       (check "超时后 slot 已释放，下一次交接可用"
              (eq :ok (eikonal.editor.base::editor-call-on-frame
                       *frame* (lambda () :ok) :seconds 5)))

       ;; 1.6 命令循环的 *STANDARD-OUTPUT* 不能是窗格（2026-11-21）。
       ;; CLIM 生成窗格时把 FRAME-STANDARD-OUTPUT 指到布局里第一个 application-pane
       ;; （AI 状态栏）；命令循环若照它绑，帧线程上任何 FORMAT —— ASDF 的
       ;; `; compiling file` / `; wrote ... .fasl` 尤其多 —— 都会画满整幅窗口
       ;; （用户报的「输入任务之后整个界面输出成 fasl 编译信息」）。
       (check "帧线程的 *STANDARD-OUTPUT* 不是窗格"
              (eikonal.editor.base::editor-call-on-frame
               *frame*
               (lambda () (not (typep *standard-output* 'eikonal.clim:sheet)))
               :seconds 5))
       (check "帧线程 FORMAT T 能写但不落到任何窗格"
              (handler-case
                  (progn
                    (eikonal.editor.base::editor-call-on-frame
                     *frame*
                     (lambda ()
                       (format t "; compiling file /tmp/audit-probe.lisp~%")
                       (format t "; wrote /tmp/audit-probe.fasl~%")
                       (finish-output))
                     :seconds 5)
                    t)
                (error () nil)))

       ;; 2. 在活 frame 线程里求值：*application-frame* 必须就是那个窗口。
       (check ":eval-frame 在活 frame 里求值"
              (let ((row (socket-request '(:op :eval-frame :form "(+ 1 2)"))))
                (and (eq (getf row :status) :ok)
                     (equal "3" (getf row :printed))
                     (eq (getf row :source) :frame))))

       (check ":eval-frame 能读 UI 状态（frame-state = :ENABLED）"
              (let ((row (socket-request
                          '(:op :eval-frame
                            :form "(eikonal.clim:frame-state
                                    eikonal.clim:*application-frame*)"))))
                (and (eq (getf row :status) :ok)
                     (search "ENABLED" (getf row :printed)))))

       ;; D0 的出口判据：活窗口往返 < 200ms。先暖一次（第一次会编译/找包），
       ;; 再量 10 次取中位数；数字打在 @@@ 行后面，人能看见。
       (socket-request '(:op :eval-frame :form "(+ 0 0)"))
       (check ":eval-frame 往返中位 < 200ms"
              (let* ((times
                       (loop repeat 10
                             collect (let ((start (get-internal-real-time)))
                                       (socket-request '(:op :eval-frame
                                                         :form "(+ 1 2)"))
                                       (/ (* 1000.0
                                             (- (get-internal-real-time) start))
                                          internal-time-units-per-second))))
                     (sorted (sort (copy-list times) #'<))
                     (median (nth (floor (length sorted) 2) sorted)))
                (format t "~&@@@ eval-frame 往返毫秒：~{~,1f~^ ~} 中位 ~,1f~%"
                        times median)
                (< median 200)))

       ;; 3. 截图：PPM 落文件、尺寸与文件头一致。
       (check ":screenshot 落 PPM 文件"
              (let ((row (socket-request (list :op :screenshot
                                               :path (namestring *ppm-path*)))))
                (and (eq (getf row :status) :ok)
                     (probe-file *ppm-path*)
                     (plusp (getf row :width))
                     (plusp (getf row :height))
                     (with-open-file (in *ppm-path* :element-type '(unsigned-byte 8))
                       (let ((head (make-array 3 :element-type '(unsigned-byte 8))))
                         (read-sequence head in)
                         (equalp head #(80 54 10))))))) ; "P6\n"

       ;; 4. 事件环：合成一次 pointer motion + 一次焦点迁移，:trace 看得到坐标与焦点。
       (let* ((pane (eikonal.editor.base::frame-chat-input *frame*))
              (pointer (eikonal.clim:port-pointer (eikonal.clim:port *frame*))))
         (eikonal.clim:handle-event
          pane
          (make-instance 'eikonal.clim:pointer-motion-event
                         :sheet pane :pointer pointer :x 24 :y 18))
         ;; 焦点切换会触发局部重画，必须在 frame 线程上做；从审计主线程直接 setf
         ;; 会在 CLIM 里留下 active output record，紧接着的 :eval-frame 偶发
         ;; OUTPUT-RECORD-COUNT 断言。
         (eikonal.editor.base::editor-call-on-frame
          *frame*
          (lambda ()
            (setf (eikonal.editor.base::focus-target *frame*) :input))))
       (let* ((row (socket-request '(:op :trace :limit 10)))
              (entries (getf row :entries)))
         (check ":trace 返回事件"
                (and (eq (getf row :status) :ok)
                     (listp entries)
                     (plusp (length entries))))
         (check ":trace 记下坐标/焦点/迁移"
                (and (find :motion entries :key (lambda (entry) (getf entry :type)))
                     (find :transition entries :key (lambda (entry) (getf entry :type)))
                     (let ((motion (find :motion entries
                                         :key (lambda (entry) (getf entry :type)))))
                       ;; 直接 HANDLE-EVENT 时坐标会被窗格原生变换再算一次，所以断言
                       ;; 「有整数坐标」而不是具体的 24/18；关键是坐标和焦点都落进了条目。
                       (and (integerp (getf motion :x))
                            (integerp (getf motion :y))
                            (getf motion :focus)
                            (getf (getf motion :focus) :kind)))))))

       ;; 4.5 端到端：真的跑 dev/repl.sh（Python 客户端），证明 D0 的输入面能用：
       ;; 不是只在 Lisp 里自己发 plist。
       (let ((saved (uiop:getenv "EIKONAL_REPL_SOCKET_PATH"))
             (saved-write (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
         (unwind-protect
              (progn
                (sb-posix:setenv "EIKONAL_REPL_SOCKET_PATH"
                                 (namestring *socket-path*) 1)
                ;; --load 与镜像内 LISP-LOAD-FILE 共用运行时写闸；run.sh --dev 会开。
                (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" "1" 1)
                (let ((script (merge-pathnames "../../dev/repl.sh"
                                               *load-truename*)))
                  ;; 第一条 client 调用偶尔撞上 frame 命令循环还没接上（不是产品
                  ;; 失败；同一 form 第二次就过）。重试一次，审计只验「能求值」。
                  (sleep 0.3)
                  (multiple-value-bind (out err code)
                      (multiple-value-bind (first-out first-err first-code)
                          (uiop:run-program (list (namestring script) "(+ 40 2)")
                                            :output :string
                                            :error-output :string
                                            :ignore-error-status t)
                        (if (and (/= first-code 0) (string= "" first-out))
                            (progn
                              (sleep 0.5)
                              (uiop:run-program (list (namestring script) "(+ 40 2)")
                                                :output :string
                                                :error-output :string
                                                :ignore-error-status t))
                            (values first-out first-err first-code)))
                    (check "dev/repl.sh 在活窗口求值 -> 42"
                           (and (eql 0 code)
                                (string= "42" (string-trim '(#\Space #\Newline
                                                             #\Return)
                                                           out)))
                           (format nil "exit=~a out=~s err=~s" code out err)))
                  (let ((png (merge-pathnames "eikonal-client-snap.png"
                                              (uiop:temporary-directory))))
                    (multiple-value-bind (out err code)
                        (uiop:run-program
                         (list (namestring script) "--snap" (namestring png))
                         :output :string :error-output :string
                         :ignore-error-status t)
                      (check "dev/repl.sh --snap 写出 PNG"
                             (and (eql 0 code)
                                  (probe-file png)
                                  (plusp (with-open-file (in png
                                                             :element-type
                                                             '(unsigned-byte 8))
                                           (file-length in))))
                             (format nil "exit=~a out=~s err=~s" code out err))
                      (when (probe-file png)
                        (ignore-errors (delete-file png)))))
                  (multiple-value-bind (out err code)
                      (uiop:run-program (list (namestring script) "--trace" "3")
                                        :output :string
                                        :error-output :string
                                        :ignore-error-status t)
                    (check "dev/repl.sh --trace 输出事件行"
                           (and (eql 0 code)
                                (plusp (length (string-trim '(#\Space #\Newline)
                                                            out))))
                           (format nil "exit=~a out=~s err=~s" code out err)))
                  ;; D2+：--load 在活 frame 里 load 多定义文件，再 eval 验证。
                  (let ((file (merge-pathnames "eikonal-dl1-load.lisp"
                                               (uiop:temporary-directory))))
                    (with-open-file (out file :direction :output
                                              :if-exists :supersede
                                              :external-format :utf-8)
                      (write-string "(defun eikonal-dl1-load-probe () :loaded)" out))
                    (unwind-protect
                         (progn
                           (multiple-value-bind (out err code)
                               (uiop:run-program
                                (list (namestring script) "--load" (namestring file))
                                :output :string :error-output :string
                                :ignore-error-status t)
                             (check "dev/repl.sh --load 在活窗口 load 文件"
                                    (and (eql 0 code)
                                         (string= "T"
                                                  (string-trim '(#\Space #\Newline)
                                                               out)))
                                    (format nil "exit=~a out=~s err=~s" code out err)))
                           (check "--load 之后的定义能 eval-frame 调用"
                                  (let ((row (socket-request
                                              '(:op :eval-frame
                                                :form "(eikonal-dl1-load-probe)"))))
                                    (and (eq (getf row :status) :ok)
                                         (search "LOADED" (getf row :printed))))))
                      (ignore-errors (delete-file file)))))
           (if saved
               (sb-posix:setenv "EIKONAL_REPL_SOCKET_PATH" saved 1)
               (sb-posix:unsetenv "EIKONAL_REPL_SOCKET_PATH"))
           (if saved-write
               (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" saved-write 1)
               (sb-posix:unsetenv "EIKONAL_AGENT_RUNTIME_WRITE"))))

       ;; 4.6 交接失败：保留原来的 condition（不是只留一个字符串）。
       (let ((saved (eikonal.editor.base::frame-editor-read *frame*)))
         (unwind-protect
              (progn
                (setf (eikonal.editor.base::frame-editor-read *frame*) t)
                (check "frame 交接失败带 EVAL_FRAME_ERROR 与原条件"
                       (let* ((row (socket-request
                                    '(:op :eval-frame :form "(+ 1 2)")))
                              (condition (getf row :condition))
                              (cause (getf condition :cause)))
                         (and (eq (getf row :status) :failed)
                              (string= "EVAL_FRAME_ERROR"
                                       (getf condition :code))
                              cause
                              (getf cause :message)))))
           (setf (eikonal.editor.base::frame-editor-read *frame*) saved)))

       ;; 5. 注销后立即回到「没有 frame」。
       (eikonal.editor.base::unregister-eval-frame *frame*)
       (check "注销 frame 时清空事件环"
              (null (eikonal.editor.base::input-trace-entries *frame*)))
       (check "注销 frame 后 :eval-frame 失败"
              (let ((row (socket-request '(:op :eval-frame :form "(+ 1 2)"))))
                (eq (getf row :status) :failed)))
       (eikonal.editor.base::register-eval-frame *frame*))
  (eikonal.editor.base::stop-eval-socket)
  ;; 不显式拆 frame：其他 GUI 审计同样让进程退出带走窗口；SBCL 的 SDL teardown
  ;; 偶尔在收尾时 abort，断言已经写完，不该被它带红。
  (when (probe-file *ppm-path*)
    (ignore-errors (delete-file *ppm-path*))))

(check "stop 之后 socket 文件被删掉" (not (probe-file *socket-path*)))

(unless (report-audit :label "eval frame 检查")
  (uiop:quit 1))
(format t "~&@@@ EVAL-FRAME-OK~%")
(finish-output)
(uiop:quit 0)
