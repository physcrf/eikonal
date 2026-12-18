;;; check-math-mnsymbol-optical.lisp -- MF1: 9/8/6 optical designs by stream size.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-math-mnsymbol-optical.lisp
;;;
;;; A stream-following MnSymbol formula retargets its box to the effective text
;;; size's optical design (5-10pt); CM and explicit-scale formulas stay as-is.
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun formula-metrics (mnsymbol-p style-size &key (source "x+y"))
  (let (result)
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 200 :height 200)
      (eikonal.clim:with-drawing-options
          (stream :text-style
                  (eikonal.clim:make-text-style :fix :roman style-size))
        (let ((formula (eikonal.math:make-math-formula
                        (eikonal.math:latex-string->node source)
                        :mnsymbol-p mnsymbol-p)))
          (multiple-value-bind (width ascent descent)
              (eikonal.math:formula-size formula stream)
            (setf result
                  (multiple-value-list
                   (values width ascent descent
                           (eikonal.math::formula-mnsymbol-design-size formula)
                           formula)))))))
    (values-list result)))

(check "(10 7 5) 基准设计"
       (equal (eikonal.math::mnsymbol-optical-sizes-for-base 10) '(10 7 5)))
(check "9pt 设计为 (9 6 5)"
       (equal (eikonal.math::mnsymbol-optical-sizes-for-base 9) '(9 6 5)))
(check "8pt 设计为 (8 6 5)"
       (equal (eikonal.math::mnsymbol-optical-sizes-for-base 8) '(8 6 5)))
(check "6pt 设计为 (6 5 5)"
       (equal (eikonal.math::mnsymbol-optical-sizes-for-base 6) '(6 5 5)))
(check "变体字体向量与默认向量分开缓存"
       (not (eq (eikonal.math::mnsymbol-fonts :optical-sizes '(9 6 5))
                (eikonal.math::mnsymbol-fonts))))

(multiple-value-bind (w10 a10 d10 design10 formula10)
    (formula-metrics t 10)
  (declare (ignore a10 d10))
  (check "10pt 流使用 10 设计"
         (eql design10 10)
         (format nil "design=~s" design10))
  (multiple-value-bind (w9 a9 d9 design9 formula9)
      (formula-metrics t 9)
    (declare (ignore a9 d9))
    (check "9pt 流把 MnSymbol 公式重排到 9 设计"
           (eql design9 9)
           (format nil "design=~s" design9))
    (check "9 设计的盒度量不同于 10 设计"
           (not (= w9 w10))
           (format nil "w9=~,3f w10=~,3f" w9 w10))
    ;; The same formula can retarget again when the stream changes.
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 200 :height 200)
      (eikonal.clim:with-drawing-options
          (stream :text-style
                  (eikonal.clim:make-text-style :fix :roman 10))
        (eikonal.math:formula-size formula9 stream)
        (check "同一公式在 10pt 流上退回 10 设计"
               (eql (eikonal.math::formula-mnsymbol-design-size formula9) 10))))))

(multiple-value-bind (w10 a10 d10 design10 formula10)
    (formula-metrics nil 10 :source "x+y")
  (declare (ignore a10 d10))
  (multiple-value-bind (w9 a9 d9 design9 formula9)
      (formula-metrics nil 9 :source "x+y")
    (declare (ignore a9 d9))
    (declare (ignore formula9))
    (check "CM 公式在 9pt 流上仍用默认设计"
           (and (eql design9 10)
                (eql design10 10)
                (not (= w9 w10)))
           (format nil "design9=~s design10=~s w9=~,3f w10=~,3f"
                   design9 design10 w9 w10))))

(check "9/8/6 设计的公式与上下标可绘制"
       (let ((ok t))
         (dolist (size '(9 8 6) ok)
           (handler-case
               (eikonal.clim.raster-image:with-output-to-rgba-pattern
                   (stream :width 300 :height 200)
                 (eikonal.clim:with-drawing-options
                     (stream :text-style
                             (eikonal.clim:make-text-style :fix :roman size))
                   (let ((formula (eikonal.math:make-math-formula
                                   (eikonal.math:latex-string->node
                                    "\\sum_{i=1}^n a_i^2 + \\frac{a}{b} + \\left(\\frac{a}{b}\\right) + \\sqrt{\\frac{a}{b}} + \\mathcal{A} + a \\neq b + \\iint f")
                                   :mnsymbol-p t)))
                     (eikonal.editor.api:draw-inline-object
                      formula stream 10 100 10))))
             (error (condition)
               (setf ok nil)
               (format t "~&draw ~a failed: ~a~%" size condition))))))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
