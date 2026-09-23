;;; 常驻 REPL 探针：打印 frame 状态并抓一张快照（dev/rich-text-demo.ppm）。
;;;   ./repl-eval.sh snap.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(format t "~&@@@ 状态 = ~a~%" (eikonal.clim:frame-state *frame*))
(format t "~&@@@ 快照 = ~a~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))))
