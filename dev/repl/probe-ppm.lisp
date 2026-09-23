;;; 常驻 REPL 探针：直接从 frame 顶层 sheet 的 mirror 取像素数组，手写一张 PPM ——
;;; 绕开 snapshot-frame 那条依赖 X 抓图的路。
;;;   ./repl-eval.sh probe-ppm.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(on-frame-result
 (lambda ()
   (let* ((mirror (eikonal.clim:sheet-direct-mirror (eikonal.clim:frame-top-level-sheet *frame*)))
          (image (eikonal.mcclim.render:image-mirror-image mirror))
          (array (climi::pattern-array image))
          (width (climi::pattern-width image))
          (height (climi::pattern-height image))
          (path #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))
     (format t "~&@@@ image 类型 = ~a，~ax~a~%" (type-of image) width height)
     (with-open-file (out path :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
       (flet ((put (string) (map nil (lambda (c) (write-byte (char-code c) out)) string)))
         (put (format nil "P6~%~a ~a~%255~%" width height))
         (dotimes (y height)
           (dotimes (x width)
             (let ((pixel (aref array y x)))
               (write-byte (ldb (byte 8 16) pixel) out)
               (write-byte (ldb (byte 8 8) pixel) out)
               (write-byte (ldb (byte 8 0) pixel) out))))))
     (list :path (namestring path) :bytes (* width height 3)))))
