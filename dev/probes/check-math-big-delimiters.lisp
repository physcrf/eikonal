;;; check-math-big-delimiters.lisp --- TeX \big / \Big fixed-size delimiters.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-math-big-delimiters.lisp
;;;
;;; At the 26pt probe size, TeX's \big@size is 1.2 times the math font size;
;;; \big, \Big, \bigg and \Bigg select the 12/18/24/30pt delimiter variants.
;;; The ratios below are relative to the ordinary 10pt delimiter.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(defclass probe-stream () ())
(defmethod eikonal.clim:medium-text-style ((stream probe-stream))
  (declare (ignore stream))
  (eikonal.clim:make-text-style :prose :roman 26))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun formula-total (stream source)
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:latex-string->node source) :style :display)))
    (multiple-value-bind (width ascent descent)
        (eikonal.math:formula-size formula stream)
      (declare (ignore width))
      (+ ascent descent))))

(let* ((stream (make-instance 'probe-stream))
       (normal (formula-total stream "\\left(x\\right)")))
  (dolist (case '(("\\bigl(x\\bigr)" . 1.2)
                  ("\\Bigl(x\\Bigr)" . 1.8)
                  ("\\biggl(x\\biggr)" . 2.4)
                  ("\\Biggl(x\\Biggr)" . 3.0)))
    (let ((ratio (/ (formula-total stream (car case)) normal)))
      (check (format nil "~a 定界符比例" (car case))
             (<= (abs (- ratio (cdr case))) 0.01)
             (format nil "~,3f（期望 ~,1f）" ratio (cdr case))))))

(format t "~&@@@ big delimiter：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
