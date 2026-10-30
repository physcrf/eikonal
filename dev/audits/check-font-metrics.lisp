;;; 审计 5：底层字体栈到底支不支持"不等宽 / 不等高"。
;;;
;;; 用 RasterImage 后端（和 SDL2 软件后端共用 eikonal.clim.render + eikonal.clim.fonts/truetype
;;; 这套 TTF 字体机制）在**不开窗**的情况下量真实字体度量：
;;;   * :fix / :serif / :sans-serif 的 advance 是否不同；
;;;   * 同一字体下 "iiii" 与 "MMMM" 的宽度是否不同（比例字体的判据）；
;;;   * roman / bold 是否改变宽度；
;;;   * 不同字号的高度/ascent/descent。
;;;
;;;   sbcl --non-interactive --load check-font-metrics.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t))
(format t "~&@@@ raster-image 后端可用~%")

(defun measure (stream text-style)
  (eikonal.clim:with-drawing-options (stream :text-style text-style)
    ;; 拆成两次 format 只是为了满足 120 列上限（同一次输出，顺序不变）。
    (format t "~&@@@ ~a~%   text-style-width=~a height=~a ascent=~a descent=~a~%"
            text-style
            (ignore-errors (eikonal.clim:text-style-width text-style stream))
            (ignore-errors (eikonal.clim:text-style-height text-style stream))
            (ignore-errors (eikonal.clim:text-style-ascent text-style stream))
            (ignore-errors (eikonal.clim:text-style-descent text-style stream)))
    (format t "   \"M\"=~a \"MMMM\"=~a \"iiii\"=~a \"Wi\"=~a~%"
            (ignore-errors (eikonal.clim:stream-string-width stream "M"))
            (ignore-errors (eikonal.clim:stream-string-width stream "MMMM"))
            (ignore-errors (eikonal.clim:stream-string-width stream "iiii"))
            (ignore-errors (eikonal.clim:stream-string-width stream "Wi")))
    (format t "   全角 \"中\"=~a \"中中\"=~a \"a中b\"=~a~%"
            (ignore-errors (eikonal.clim:stream-string-width stream "中"))
            (ignore-errors (eikonal.clim:stream-string-width stream "中中"))
            (ignore-errors (eikonal.clim:stream-string-width stream "a中b")))))

(handler-case
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 100 :height 100)
      (dolist (family '(:fix :serif :sans-serif))
        (dolist (face '(:roman :bold))
          (measure stream (eikonal.clim:make-text-style family face 26))))
      (dolist (size '(18 26 31))
        (measure stream (eikonal.clim:make-text-style :fix :roman size))))
  (error (c) (format t "~&@@@ 出错: ~a ~a~%" (type-of c) c)))

(format t "~&@@@ DONE~%")
(finish-output)
;; 这条审计只有打印、没有断言；显式成功退出，满足审计契约。
(uiop:quit 0)
