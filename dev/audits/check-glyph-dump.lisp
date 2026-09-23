;;; 审计 7：字形到底画出来了没有 —— 把 "M" / "中" 渲染成位图，打印 ASCII 点阵。
;;; 用 RasterImage 后端（与 SDL2 软件后端同一套 mcclim-render + TTF 字体机制），
;;; 不需要开窗。
;;;
;;;   sbcl --non-interactive --load check-glyph-dump.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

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
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))

(defun dump-glyph (string text-style label)
  (let ((image (eikonal.mcclim.raster.image:with-output-to-rgba-pattern
                   (stream :width 40 :height 40)
                 (eikonal.clim:draw-text* stream string 2 32 :text-style text-style))))
    (let ((arr (climi::pattern-array image))
          (w (climi::pattern-width image))
          (h (climi::pattern-height image)))
      (format t "~&@@@ ===== ~a  (~ax~a) =====" label w h)
      (dotimes (y h)
        (let ((line (make-string w :initial-element #\space)))
          (dotimes (x w)
            (let ((v (aref arr y x)))
              (when (and (> (ldb (byte 8 24) v) 128)      ; alpha
                         (< (ldb (byte 8 16) v) 128)      ; r
                         (< (ldb (byte 8 8) v) 128)       ; g
                         (< (ldb (byte 8 0) v) 128))      ; b
                (setf (char line x) #\#))))
          (format t "~&@@@ |~a|" line))))))

(dump-glyph "M" (eikonal.clim:make-text-style :fix :roman 26) "fix 26 的 M")
(dump-glyph "中" (eikonal.clim:make-text-style :fix :roman 26) "fix 26 的中")
(dump-glyph "中" (eikonal.clim:make-text-style :sans-serif :roman 26) "sans-serif 26 的中")

;;; 显式指定一个含 CJK 的字体族（family 用字符串）会怎样？
(defun measure-cjk (text-style)
  (let (w1 w2)
    (eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 60 :height 40)
      (eikonal.clim:with-drawing-options (stream :text-style text-style)
        (setf w1 (eikonal.clim:stream-string-width stream "中")
              w2 (eikonal.clim:stream-string-width stream "中中"))))
    (list w1 w2)))

(dolist (family '("AR PL UMing CN" "Noto Sans Mono CJK SC" "WenQuanYi Zen Hei"))
  (let ((text-style (handler-case (eikonal.clim:make-text-style family :roman 26)
                      (error (c) (format t "~&@@@ 字体族 ~s 建不出来: ~a~%" family (type-of c))))))
    (when text-style
      (format t "~&@@@ 字体族 ~s: 中/中中 宽度 = ~a~%"
              family (handler-case (measure-cjk text-style)
                       (error (c) (list :error (type-of c)))))
      (handler-case (dump-glyph "中" text-style (format nil "~a 26 的中" family))
        (error (c) (format t "~&@@@ 字体族 ~s 渲染失败: ~a~%" family (type-of c)))))))

(format t "~&@@@ DONE~%")
(finish-output)
