;;; test-menu-clicks.lisp — 后端路径的鼠标点击测试（不需要真人）
;;;
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh test-menu-clicks.lisp
;;;
;;; 为什么要写成文件：REPL 的输入通道是**逐行**读的，长表达式会被截断 ✗（静默失败 ✗）。
;;;
;;; 这里**完全按后端的做法**合成点击：SDL2 后端的 process-pointer-button-event 把事件的
;;; :SHEET 设成窗口的顶层 sheet ✗，然后靠 CLIM 的 distribute-event 做命中测试 ✓
;;; （ports.lisp 的注释：「Events are delivered to the innermost child of the sheet」✓）。
;;; 所以这里也用顶层 sheet + 绝对坐标，并且每个条目点**两次** ✓ —— SDL2 后端里留着一条
;;; FIXME ✗：刚获得焦点时会吞掉第一次 MOUSEBUTTONDOWN ✗。
;;;
;;; 判据：点某个「缓冲区条目」之后，当前缓冲区应当变成那个条目对应的缓冲区 ✓。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun menu-bar ()
  "frame 的菜单栏窗格（HMENU-PANE 在 CLIM-INTERNALS 里，没导出）。"
  (let* ((top (eikonal.clim:frame-top-level-sheet *frame*))
         (outer (first (eikonal.clim:sheet-children top))))
    (find-if (lambda (s) (typep s 'eikonal.clim.internals::hmenu-pane))
             (eikonal.clim:sheet-children outer))))

(defun click-at (x y &key (times 2))
  "在顶层 sheet 的绝对坐标 (X, Y) 上合成 TIMES 次左键点击。

**先送一次 pointer-motion** ✓：菜单靠它决定「指针下现在是哪个条目」——没有 motion，
press 到了也没人认领（这一轮先漏了它 ✗，逐个条目点了两次都没反应 ✗）。"
  (let ((port (eikonal.clim:find-port))
        (top (eikonal.clim:frame-top-level-sheet *frame*)))
    (flet ((send (class &key button)
             ;; MOTION 事件不接受 :BUTTON（只有 press/release 有按钮）。
             (eikonal.clim:distribute-event
              port
              (if button
                  (make-instance class :sheet top
                                       :pointer (eikonal.clim:port-pointer port)
                                       :x x :y y
                                       :button button
                                       :modifier-state 0)
                  (make-instance class :sheet top
                                       :pointer (eikonal.clim:port-pointer port)
                                       :x x :y y
                                       :modifier-state 0)))))
      ;; 让菜单自己高亮到 (X, Y) 这个条目
      (send 'eikonal.clim:pointer-motion-event)
      (sleep 0.2)
      (dotimes (i times)
        (declare (ignore i))
        (send 'eikonal.clim:pointer-button-press-event :button eikonal.clim:+pointer-left-button+)
        (send 'eikonal.clim:pointer-button-release-event :button eikonal.clim:+pointer-left-button+)
        (sleep 0.3)))))

(defun current-name ()
  (eikonal.esclados.utils:name
   (eikonal.editor.base::buffer-of-pane (eikonal.esclados.frame:present-window *frame*))))

(start-eikonal)
(sleep 2)

;; 造第二个缓冲区并起个能认出来的名字，然后切回原来的那个
(on-frame-result
 (lambda ()
   (eikonal.editor.base::show-buffer
    (eikonal.base::make-empty-standard-buffer) *frame*))
 *frame*)
(on-frame-result
 (lambda () (setf (eikonal.esclados.utils:name
                   (eikonal.editor.base::buffer-of-pane
                    (eikonal.esclados.frame:present-window *frame*)))
                  "TWO"))
 *frame*)
(on-frame-result
 (lambda () (eikonal.editor.base::show-buffer
             (first (eikonal.esclados.frame:buffers *frame*)) *frame*))
 *frame*)
(eikonal.editor.base::refresh-buffer-menu *frame*)
(sleep 1)

(let ((bar (menu-bar)))
  (format t "~&@@@BAR 菜单栏 ~s，条目 ~a 个，current=~a~%"
          (type-of bar) (length (eikonal.clim:sheet-children bar)) (current-name))
  (loop for item in (eikonal.clim:sheet-children bar)
        for i from 0
        do (multiple-value-bind (x y w h) (abs-region item)
             (format t "~&@@@  条目 ~a ~s  x=~a y=~a w=~a h=~a~%"
                     i (type-of item) x y w h)
             (click-at (+ x (floor w 2)) (+ y (floor h 2)))
             (sleep 0.5)
             (format t "~&@@@  点完条目 ~a 后 current=~a~%" i (current-name)))))

(format t "~&@@@DONE~%")
(finish-output)
