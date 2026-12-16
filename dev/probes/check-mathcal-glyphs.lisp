;;; check-mathcal-glyphs.lisp --- \mathcal letters must draw as glyphs, not names.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-mathcal-glyphs.lisp
;;;
;;; On a machine with FreeSerif installed, CLIM registers :FREE-SERIF in the
;;; FreeType family table (*FREETYPE-FAMILIES/FACES*), not in the zpb-ttf
;;; *FAMILIES/FACES*.  The math layer used to look only in the latter, decide
;;; the family was missing, and typeset "cal-D" (equation (4) of main_v2) as
;;; the literal text "cal-D" instead of U+1D49F.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let* ((free (probe-file "/usr/share/fonts/opentype/freefont/FreeSerif.otf"))
       (fallback (and free (eikonal.math::fallback-font-available-p))))
  (check "系统装了 FreeSerif，:free-serif 字体族应被识别"
         (and free (eikonal.math::fallback-font-available-p))
         (format nil "free=~a available=~a" (and free t) fallback))
  (let* ((noads (eikonal.math::symbol-noads "cal-D"))
         (printed (format nil "~s" noads)))
    (check "cal-D 排成字形（#x1D49F），不是文字 \"cal-D\""
           (and (search "119967" printed) (not (search "\"cal-D\"" printed)))
           (subseq printed 0 (min 120 (length printed))))
    (check "公式校验：cal-C 也是字形"
           (let ((p (format nil "~s" (eikonal.math::symbol-noads "cal-C"))))
             (and (search "119966" p) (not (search "\"cal-C\"" p))))
           nil)
    (when fallback
      (check "绘制字体族记成 :free-serif"
             (eq (gethash (cons "cmr" #x1D49F) eikonal.math::*glyph-family*)
                 :free-serif)
             (format nil "~s"
                     (gethash (cons "cmr" #x1D49F)
                              eikonal.math::*glyph-family*))))))

(format t "~&@@@ ~a/~a checks passed~%" (- *checks* *failures*) *checks*)
(uiop:quit (if (zerop *failures*) 0 1))
