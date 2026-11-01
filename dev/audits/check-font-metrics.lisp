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
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t))
(format t "~&@@@ raster-image 后端可用~%")

(defvar *measurements* '())

(defun measure (stream text-style)
  (eikonal.clim:with-drawing-options (stream :text-style text-style)
    ;; 拆成两次 format 只是为了满足 120 列上限（同一次输出，顺序不变）。
    (let ((width (ignore-errors (eikonal.clim:text-style-width text-style stream)))
          (height (ignore-errors (eikonal.clim:text-style-height text-style stream)))
          (ascent (ignore-errors (eikonal.clim:text-style-ascent text-style stream)))
          (descent (ignore-errors (eikonal.clim:text-style-descent text-style stream)))
          (m (ignore-errors (eikonal.clim:stream-string-width stream "M")))
          (mmmm (ignore-errors (eikonal.clim:stream-string-width stream "MMMM")))
          (iiii (ignore-errors (eikonal.clim:stream-string-width stream "iiii")))
          (wi (ignore-errors (eikonal.clim:stream-string-width stream "Wi")))
          (cjk (ignore-errors (eikonal.clim:stream-string-width stream "中")))
          (cjk2 (ignore-errors (eikonal.clim:stream-string-width stream "中中")))
          (cjk-mix (ignore-errors (eikonal.clim:stream-string-width stream "a中b"))))
      (format t "~&@@@ ~a~%   text-style-width=~a height=~a ascent=~a descent=~a~%"
              text-style width height ascent descent)
      (format t "   \"M\"=~a \"MMMM\"=~a \"iiii\"=~a \"Wi\"=~a~%"
              m mmmm iiii wi)
      (format t "   全角 \"中\"=~a \"中中\"=~a \"a中b\"=~a~%"
              cjk cjk2 cjk-mix)
      (push (list :style text-style :width width :height height
                  :ascent ascent :descent descent :m m :mmmm mmmm
                  :iiii iiii :wi wi :cjk cjk :cjk2 cjk2 :cjk-mix cjk-mix)
            *measurements*))))

(handler-case
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 100 :height 100)
      (dolist (family '(:fix :serif :sans-serif))
        (dolist (face '(:roman :bold))
          (measure stream (eikonal.clim:make-text-style family face 26))))
      (dolist (size '(18 26 31))
        (measure stream (eikonal.clim:make-text-style :fix :roman size))))
  (error (c)
    (check "raster-image 字体后端可用" nil (format nil "~a ~a" (type-of c) c))))

(check "每个字体组合都量出了正的宽/高/ascent/descent"
       (and *measurements*
            (every (lambda (m)
                     (and (plusp (getf m :width))
                          (plusp (getf m :height))
                          (plusp (getf m :ascent))
                          (plusp (getf m :descent))))
                   *measurements*)))
(check "比例字体里 MMMM 比 M 宽"
       (every (lambda (m)
                (and (plusp (getf m :m))
                     (> (getf m :mmmm) (getf m :m))))
              *measurements*))
(check "CJK 两字比一字宽"
       (every (lambda (m)
                (and (plusp (getf m :cjk))
                     (> (getf m :cjk2) (getf m :cjk))))
              *measurements*))

(format t "~&@@@ DONE~%")
(finish-output)
(report-audit :label "字体度量")
(if (zerop *failures*)
    (progn (format t "~&@@@ FONT-METRICS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FONT-METRICS-FAILED~%") (uiop:quit 1)))
