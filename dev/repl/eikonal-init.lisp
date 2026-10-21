;;; 常驻 REPL 的 climacs-2（Second-Climacs）调试镜像。
;;;
;;; 与 eikonal/run.lisp 用同一套 ASDF 设置和同一个 fasl 缓存目录，
;;; 区别是它不跑完就退出，而是把镜像留在 REPL 里，方便一边交互一边查。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;
;;; 定义了三个调试入口：
;;;   (start-eikonal)  在本镜像里开一个 eikonal 窗口，返回 frame
;;;   (stop-eikonal)   关掉它
;;;   (on-frame fn)    在 frame 的动态上下文里跑 fn（命令循环是同款绑定）
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; The SDL2 port logs an INFO line for every window event, so merely dragging
;;; the window buries the REPL transcript under hundreds of ":moved" lines.
;;; Raise that category to WARN; warnings and errors still come through.
;;; Undo with: (setf (log4cl:logger-log-level (log4cl:make-logger '(eikonal.clim.sdl2))) nil)
(setf (log4cl:logger-log-level (log4cl:make-logger '(eikonal.clim.sdl2))) :warn)

(defparameter *frame* nil
  "The default frame: the one the tools act on when none is named.")

(defparameter *frames* nil
  "Every frame this image made, oldest first.  climacs-2 is not a singleton:
eikonal.clim:make-application-frame works as many times as you like, each frame gets its
own pane and buffer, and one frame's editing does not touch another's.")

(defun make-eikonal-frame ()
  "Make and run one more eikonal frame, whatever *FRAME* already is.

**创建和运行必须在同一个进程里**：CLIM 的 SDL2 后端要求「初始化 SDL2 的进程」和
「跑事件循环的进程」是同一个（utilities.lisp：SDL2 is expected to run in the main
thread；还有 ASSERT-SDL2-THREAD）。以前创建在一个 process、命令循环在另一个 process，
于是窗口画得很好、**真实键盘与鼠标事件从来送不到**——所有交互验证都白做。

也不能图省事放回 REPL 的主线程：那样 SDL2 的事件循环就挂在 REPL 上，REPL 一忙
（比如掉进调试器）窗口立刻冻住——看得出来，因为屏幕上的画面一动不动。

所以：**一个专用进程，创建完就地运行**。REPL 主线程保持空闲，窗口的事件循环也一直活着。
（要真正交互测试就用它；这也是 dev/repl/x-test-input.py 能生效的前提。）

真编辑器在 EIKONAL.EDITOR.BASE:EIKONAL 里读用户初始化文件 ~/.eikonal.d/config.lisp（像 .emacs），这个
调试镜像绕过 EIKONAL 直接造 frame，所以这里补读一次，凭据等配置才和开窗时一致。"
  (eikonal.editor.base:load-init-file)
  (let ((frame nil))
    (eikonal.clim.sys:make-process
     (lambda ()
       (setf frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
       (eikonal.clim:run-frame-top-level frame)))
    (loop repeat 120 until (typep frame 'eikonal.clim:application-frame) do (sleep 0.5))
    (unless (typep frame 'eikonal.clim:application-frame)
      (error "frame 未能在 60 秒内创建"))
    (sleep 4)
    (push frame *frames*)
    (setf *frame* frame)
    frame))

(defun start-eikonal ()
  "确保有一个可用的 *FRAME* 并返回它；已经有一个就复用它。
要多开一个窗口就显式调 (MAKE-EIKONAL-FRAME)。"
  (when (and *frame*
             (eikonal.clim:application-frame-p *frame*)
             ;; 关掉的窗口留下 :DISOWNED 的 frame，必须重开一个，
             ;; 否则拿到的是已经没有镜像的僵尸对象。
             (not (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :disowned)))
    (return-from start-eikonal *frame*))
  (setf *frame* nil)
  (make-eikonal-frame))

(defun stop-eikonal (&optional frame)
  "关闭 FRAME（默认 *FRAME*）并等端口真正拆完。

**不要**在 REPL 线程里调 (eikonal.clim:FRAME-EXIT FRAME)：它对 standard-application-frame
只是 (SIGNAL 'FRAME-EXIT)。这个 condition 是给 frame 自己的顶层循环接的，别的线程
里没有 handler，于是 SIGNAL 等于什么都没做——frame 一直是 ENABLED，窗口留在屏幕上
没人处理它的事件，也就是一个关不掉的窗口。

正确做法是走「窗口管理器要求关窗」这条路：往顶层 sheet 送一个
WINDOW-MANAGER-DELETE-EVENT，frame 的事件循环会像用户点了关闭按钮一样在它自己的
线程里 signal FRAME-EXIT，再照常 disown、销毁窗口（SDL2 那边也就不会踩到
free-sdl2-resource 的 assert-sdl2-thread）。

**但这条路本身也会失效**（2026-09-24 查过）：一个 frame 的**所有 pane 共用同一个
事件队列**，而把这个队列读出来并调 HANDLE-EVENT 的**只有命令循环**里 minibuffer 的
STREAM-INPUT-WAIT（见 dev/README「窗口的生命周期」）。命令循环没停在那处等待上
（正跑着命令、卡在某个嵌套输入里、或 SDL 那侧的同步拆除挂住）时，这个 delete 事件
就永远躺在队列里没人处理：frame 停在 ENABLED，窗口关不掉，而且**再试多少次都一样**。
所以超时后**兜底**直接从调用线程 DISOWN-FRAME。实测安全：不踩 SDL2 线程断言，窗口
照常消失，端口之后还能再开窗口；frame 自己的循环稍后收尾时，因为 DISOWN-FRAME 已经把
frame-manager 置成 NIL，那个 (WHEN-LET ...) 会跳过二次 disown，不会报错。"
  (let ((frame (or frame *frame*)))
    (when (and frame (eikonal.clim:application-frame-p frame))
      (unless (eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
        (eikonal.clim:distribute-event
         (eikonal.clim:find-port)
         (make-instance 'eikonal.clim:window-manager-delete-event
                        :sheet (eikonal.clim:frame-top-level-sheet frame)
                        :timestamp 0))
        ;; 健康时这一步是毫秒级：命令循环在 0.01 秒粒度的轮询上等输入。
        (loop repeat 50
              until (eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
              do (sleep 0.1)))
      (unless (eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
        ;; 命令循环显然不在读那个队列 —— 别再干等，直接拆。
        (format *error-output*
                "~&!!! stop-eikonal: 关窗事件 5 秒内没有被处理（命令循环多半没停在等输入上），改从当前线程直接 disown~%")
        (finish-output *error-output*)
        (ignore-errors
         (eikonal.clim:disown-frame (eikonal.clim:frame-manager frame) frame)))
      (cond ((eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
             (setf *frames* (remove frame *frames*))
             (when (eq frame *frame*) (setf *frame* nil)))
            (t
             ;; 留着 *FRAME*，还能再试一次；别把僵尸对象当成没有 frame。
             (format *error-output*
                     "~&!!! stop-eikonal: frame 没能 disown（连直接 disown 都失败），窗口可能还留在屏幕上~%")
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

(format t "~&;;; eikonal-init: 镜像就绪，frame 用 (start-eikonal) 启动~%")
