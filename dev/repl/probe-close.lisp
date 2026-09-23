;;; 试验：用「窗口管理器删除事件」让 frame 自己的事件循环去退出，而不是在 REPL 线程
;;; 里 signal FRAME-EXIT（那个 condition 只在 frame 线程里有人接）。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(let ((frame (start-climacs)))
  (format t "~&@@@ frame = ~a 状态 ~a~%" frame (eikonal.clim:frame-state frame))
  (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
    (eikonal.clim:distribute-event
     (eikonal.clim:find-port)
     (make-instance 'eikonal.clim:window-manager-delete-event :sheet sheet :timestamp 0)))
  (loop repeat 60
        until (eq (ignore-errors (eikonal.clim:frame-state frame)) :disowned)
        do (sleep 0.5))
  (format t "~&@@@ 5 秒后状态 = ~a~%" (ignore-errors (eikonal.clim:frame-state frame))))
