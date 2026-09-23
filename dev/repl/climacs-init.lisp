;;; 常驻 REPL 的 climacs-2（Second-Climacs）调试镜像。
;;;
;;; 与 eikonal/run.lisp 用同一套 ASDF 设置和同一个 fasl 缓存目录，
;;; 区别是它不跑完就退出，而是把镜像留在 REPL 里，方便一边交互一边查。
;;;
;;;   ./climacs-repl-up.sh
;;;   echo '(start-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
;;;
;;; 定义了三个调试入口：
;;;   (start-climacs)  在本镜像里开一个 climacs 窗口，返回 frame
;;;   (stop-climacs)   关掉它
;;;   (on-frame fn)    在 frame 的动态上下文里跑 fn（命令循环是同款绑定）
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

(ensure-directories-exist *fasl*)
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

;;; The SDL2 port logs an INFO line for every window event, so merely dragging
;;; the window buries the REPL transcript under hundreds of ":moved" lines.
;;; Raise that category to WARN; warnings and errors still come through.
;;; Undo with: (setf (log4cl:logger-log-level (log4cl:make-logger '(mcclim-sdl2))) nil)
(setf (log4cl:logger-log-level (log4cl:make-logger '(mcclim-sdl2))) :warn)

(defparameter *frame* nil
  "The default frame: the one the tools act on when none is named.")

(defparameter *frames* nil
  "Every frame this image made, oldest first.  climacs-2 is not a singleton:
eikonal.clim:make-application-frame works as many times as you like, each frame gets its
own pane and buffer, and one frame's editing does not touch another's.")

(defun make-climacs-frame ()
  "Make and run one more climacs frame, whatever *FRAME* already is.

**创建和运行必须在同一个进程里**：McCLIM 的 SDL2 后端要求「初始化 SDL2 的进程」和
「跑事件循环的进程」是同一个（utilities.lisp：SDL2 is expected to run in the main
thread；还有 ASSERT-SDL2-THREAD）。以前创建在一个 process、命令循环在另一个 process，
于是窗口画得很好、**真实键盘与鼠标事件从来送不到**——所有交互验证都白做。

也不能图省事放回 REPL 的主线程：那样 SDL2 的事件循环就挂在 REPL 上，REPL 一忙
（比如掉进调试器）窗口立刻冻住——看得出来，因为屏幕上的画面一动不动。

所以：**一个专用进程，创建完就地运行**。REPL 主线程保持空闲，窗口的事件循环也一直活着。
（要真正交互测试就用它；这也是 dev/repl/x-test-input.py 能生效的前提。）"
  (let ((frame nil))
    (eikonal.clim.sys:make-process
     (lambda ()
       (setf frame (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
       (eikonal.clim:run-frame-top-level frame)))
    (loop repeat 120 until (typep frame 'eikonal.clim:application-frame) do (sleep 0.5))
    (unless (typep frame 'eikonal.clim:application-frame)
      (error "frame 未能在 60 秒内创建"))
    (sleep 4)
    (push frame *frames*)
    (setf *frame* frame)
    frame))

(defun start-climacs ()
  "确保有一个可用的 *FRAME* 并返回它；已经有一个就复用它。
要多开一个窗口就显式调 (MAKE-CLIMACS-FRAME)。"
  (when (and *frame*
             (eikonal.clim:application-frame-p *frame*)
             ;; 关掉的窗口留下 :DISOWNED 的 frame，必须重开一个，
             ;; 否则拿到的是已经没有镜像的僵尸对象。
             (not (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :disowned)))
    (return-from start-climacs *frame*))
  (setf *frame* nil)
  (make-climacs-frame))

(defun stop-climacs (&optional frame)
  "关闭 FRAME（默认 *FRAME*）并等端口真正拆完。

**不要**在 REPL 线程里调 (eikonal.clim:FRAME-EXIT FRAME)：它对 standard-application-frame
只是 (SIGNAL 'FRAME-EXIT)。这个 condition 是给 frame 自己的顶层循环接的，别的线程
里没有 handler，于是 SIGNAL 等于什么都没做——frame 一直是 ENABLED，窗口留在屏幕上
没人处理它的事件，也就是一个关不掉的窗口。

正确做法是走「窗口管理器要求关窗」这条路：往顶层 sheet 送一个
WINDOW-MANAGER-DELETE-EVENT，frame 的事件循环会像用户点了关闭按钮一样在它自己的
线程里 signal FRAME-EXIT，再照常 disown、销毁窗口（SDL2 那边也就不会踩到
free-sdl2-resource 的 assert-sdl2-thread）。"
  (let ((frame (or frame *frame*)))
  (setf frame (or frame *frame*))
  (when (and frame (eikonal.clim:application-frame-p frame))
      (eikonal.clim:distribute-event
       (eikonal.clim:find-port)
       (make-instance 'eikonal.clim:window-manager-delete-event
                      :sheet (eikonal.clim:frame-top-level-sheet frame)
                      :timestamp 0))
      ;; 等它真的被 disown，确认端口拆干净了
      (loop repeat 100
            until (eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
            do (sleep 0.1))
      (cond ((eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
             (setf *frames* (remove frame *frames*))
             (when (eq frame *frame*) (setf *frame* nil)))
            (t
             ;; 留着 *FRAME*，还能再试一次；别把僵尸对象当成没有 frame。
             (format *error-output*
                     "~&!!! stop-climacs: frame 10 秒内没有 disown，窗口可能还留在屏幕上~%")
             (finish-output *error-output*))))))

(defun on-frame (thunk &optional frame)
  "在 FRAME（默认 *FRAME*）的动态上下文里执行 THUNK，用在 REPL 里驱动编辑器。"
  (let ((frame (or frame *frame*))
        (done nil) (error nil))
    (eikonal.clim.sys:make-process
     (lambda ()
       (let ((eikonal.clim:*application-frame* frame)
             (eikonal.esclados.frame:*esclados-instance* frame))
         (handler-case (funcall thunk)
           (error (c) (setf error c))))
       (setf done t)))
    (loop repeat 400 until done do (sleep 0.05))
    (cond (error (error error))
          ((not done) (error "on-frame 超时")))))

(format t "~&;;; climacs-init: 镜像就绪，frame 用 (start-climacs) 启动~%")
