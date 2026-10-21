;;; 常驻 REPL 探针：打印 frame 状态，并在 frame 上下文里抓一张最终快照
;;; （dev/rich-text-demo.ppm）。先装上 eikonal-tools.lisp。
;;;   ./repl-eval.sh final-snap.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(format t "~&@@@ frame 状态 = ~a~%" (eikonal.clim:frame-state *frame*))
(format t "~&@@@ 最终快照 = ~s~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))))
