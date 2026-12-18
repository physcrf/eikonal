;;; check-math-operator-scale.lisp -- 流公式 + 的绘制字号与数字一致。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-math-operator-scale.lisp
;;;
;;; MF1 §2.2：*OPERATOR-GLYPH-SIZE-FACTOR* 原先定义在 FORMULA-DRAW.LISP，
;;; 晚于 FORMULA.LISP；FORMULA.LISP 的 LET 因此编译成词法绑定，DRAW-CHAR
;;; 读不到，100px 流正文里 + 是 120、数字 112。把这个 defparameter 移到
;;; METRICS.LISP 后，+ 应该降到与数字同高（当前 *MATH-OPERATOR-SCALE* 14/15）。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defclass probe-stream () ())
(defmethod eikonal.clim:medium-text-style ((stream probe-stream))
  (declare (ignore stream))
  (eikonal.clim:make-text-style :prose :roman 100))

(defun traced-size (expression)
  "Draw EXPRESSION on the probe stream and read the first DRAW-CHAR size.
The real medium method is absent after the trace, so the draw is expected to
signal; the trace has already recorded the size."
  (let* ((stream (make-instance 'probe-stream))
         (formula (eikonal.math:make-math-formula expression))
         (out (with-output-to-string (s)
                (let ((*standard-output* s)
                      (eikonal.math::*draw-trace* t))
                  (handler-case
                      (eikonal.typesetting.clim:draw-inline-object
                       formula stream 0 0 0)
                    (error () nil))))))
    (let ((pos (search "size=" out)))
      (and pos (parse-integer out :start (+ pos 5) :junk-allowed t)))))

(let ((plus (traced-size (eikonal.math:seq #\+ (eikonal.math:num 1))))
      (digit (traced-size (eikonal.math:num 1))))
  (check "流公式 + 的绘制字号等于数字（MF1 §2.2 绑定修复）"
         (and plus digit (= plus digit))
         (format nil "+ ~a, digit ~a" plus digit)))

(check "*operator-glyph-size-factor* 是 special（LET 在 FORMULA.LISP 里动态）"
       (eq (sb-cltl2:variable-information
            'eikonal.math::*operator-glyph-size-factor*)
           :special))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
