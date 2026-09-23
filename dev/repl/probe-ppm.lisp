;;; 常驻 REPL 探针：直接从 frame 顶层 sheet 的 mirror 取像素数组，交给 climacs-tools
;;; 的 WRITE-PPM 落一张 PPM —— 绕开 snapshot-frame 那条依赖 X 抓图的路。
;;;   ./repl-eval.sh probe-ppm.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(on-frame-result
 (lambda ()
   (let* ((mirror (eikonal.clim:sheet-direct-mirror
                   (eikonal.clim:frame-top-level-sheet *frame*)))
          (image (eikonal.mcclim.render:image-mirror-image mirror))
          (path #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))
     (format t "~&@@@ image 类型 = ~a，~ax~a~%" (type-of image)
             (climi::pattern-width image) (climi::pattern-height image))
     (write-ppm image path))))
