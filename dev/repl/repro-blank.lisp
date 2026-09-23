;;; 复现/验证「窗口变白」：内容画好之后再让 pane 自己 repaint 一次。
;;; 先跑 demo-rich-text.lisp（它会铺内容），再跑这个。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(format t "~&@@@ repaint 前 = ~s~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/repro-before.ppm"))))
(format t "~&@@@ 手动 repaint = ~s~%"
        (on-frame-result
         (lambda ()
           (eikonal.clim:dispatch-repaint (find-text-pane) eikonal.clim:+everywhere+)
           :ok)))
(sleep 3)
(format t "~&@@@ repaint 后 = ~s~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/repro-after.ppm"))))
