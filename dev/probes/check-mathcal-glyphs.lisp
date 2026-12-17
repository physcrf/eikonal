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
  (flet ((noad-code (name)
           (let* ((n (first (eikonal.math::symbol-noads name)))
                  (f (and n (eikonal.math.typesetting::n-nucleus n)))
                  (mc (and f (eikonal.math.typesetting::field-math-char f))))
             (and mc (eikonal.math.typesetting::mc-code mc)))))
    (check "cal-D 排成字形（#x1D49F），不是文字 \"cal-D\""
           (eql (noad-code "cal-D") #x1D49F)
           (format nil "~s" (noad-code "cal-D")))
    (check "公式校验：cal-C 也是字形"
           (eql (noad-code "cal-C") #x1D49E)
           (format nil "~s" (noad-code "cal-C"))))
  (when fallback
      (check "\\mathcal 大写字母用 Latin Modern Math 画，不走 :free-serif"
             (null (gethash (cons "cmr" #x1D49F) eikonal.math::*glyph-family*))
             (format nil "~s"
                     (gethash (cons "cmr" #x1D49F)
                              eikonal.math::*glyph-family*)))
      (check "FreeSerif 专属符号仍走 :free-serif"
             (eq (gethash (cons "cmr" #x2605) eikonal.math::*glyph-family*)
                 :free-serif)
             (format nil "~s"
                     (gethash (cons "cmr" #x2605)
                              eikonal.math::*glyph-family*)))
      (let ((svg-fn (find-symbol "SCRIPT-CAPITAL-UNICODE-P"
                                 "EIKONAL.MATH.TYPESETTING")))
        (check "SVG 对 \\mathcal 指定 Latin Modern Math 字体"
               (and svg-fn (fboundp svg-fn) (funcall svg-fn #x1D49F))
               nil)
        (check "SVG 对普通符号不改成 Latin Modern Math"
               (and svg-fn (fboundp svg-fn) (not (funcall svg-fn #x2605)))
               nil))))

(format t "~&@@@ ~a/~a checks passed~%" (- *checks* *failures*) *checks*)
(uiop:quit (if (zerop *failures*) 0 1))
