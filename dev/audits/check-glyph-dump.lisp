;;; 审计 7：字形到底画出来了没有 —— 把 "M" / "中" 渲染成位图，打印 ASCII 点阵。
;;; 用 RasterImage 后端（与 SDL2 软件后端同一套 eikonal.clim.render + TTF 字体机制），
;;; 不需要开窗。
;;;
;;;   sbcl --non-interactive --load check-glyph-dump.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *glyph-pixels* '())

(defun dump-glyph (string text-style label)
  (let ((image (eikonal.clim.raster-image:with-output-to-rgba-pattern
                   (stream :width 40 :height 40)
                 (eikonal.clim:draw-text* stream string 2 32 :text-style text-style))))
    (let ((arr (climi::pattern-array image))
          (w (climi::pattern-width image))
          (h (climi::pattern-height image))
          (pixels 0))
      (format t "~&@@@ ===== ~a  (~ax~a) =====" label w h)
      (dotimes (y h)
        (let ((line (make-string w :initial-element #\space)))
          (dotimes (x w)
            (let ((v (aref arr y x)))
              (when (and (> (ldb (byte 8 24) v) 128)      ; alpha
                         (< (ldb (byte 8 16) v) 128)      ; r
                         (< (ldb (byte 8 8) v) 128)       ; g
                         (< (ldb (byte 8 0) v) 128))      ; b
                (incf pixels)
                (setf (char line x) #\#))))
          (format t "~&@@@ |~a|" line)))
      (push (cons label pixels) *glyph-pixels*))))

(dump-glyph "M" (eikonal.clim:make-text-style :fix :roman 26) "fix 26 的 M")
(dump-glyph "中" (eikonal.clim:make-text-style :fix :roman 26) "fix 26 的中")
(dump-glyph "中" (eikonal.clim:make-text-style :sans-serif :roman 26) "sans-serif 26 的中")

;;; 显式指定一个含 CJK 的字体族（family 用字符串）会怎样？
(defun measure-cjk (text-style)
  (let (w1 w2)
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 60 :height 40)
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

(check "每个被 dump 的字形都至少画出一个像素"
       (and *glyph-pixels*
            (every (lambda (entry) (plusp (cdr entry))) *glyph-pixels*))
       (format nil "~s" *glyph-pixels*))

(format t "~&@@@ DONE~%")
(finish-output)
(report-audit :label "字形 dump")
(if (zerop *failures*)
    (progn (format t "~&@@@ GLYPH-DUMP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ GLYPH-DUMP-FAILED~%") (uiop:quit 1)))
