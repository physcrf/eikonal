;;; check-mathcal-cm-outline.lisp --- \mathcal 用 Computer Modern cmsy10 的花体字形。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-mathcal-cm-outline.lisp
;;;
;;; 用户 2026-12-17：eikonal 的 \mathcal{I} 更像 J，main_v1.pdf（LaTeX + CM）里是
;;; 上下两个横杠。原因是 \mathcal 大写走 Latin Modern Math 的 Unicode script 码位
;;; （U+2110 ℐ 是草写带钩的 I），而 LaTeX 默认字体画的是 cmsy10 的花体字母（上下
;;; 两条横杠）。修复：把 cmsy10 的 26 个花体大写抽成轮廓（glyph-paths.lisp 的
;;; cal-A..cal-Z），\mathcal 大写按轮廓画；盒度量也改成 cmsy 槽位（TeX 实际用的）。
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

(let* ((paths eikonal.math.typesetting::*math-glyph-paths*)
       (names (loop for letter across "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
                    collect (format nil "cal-~C" letter)))
       (cal-entries (loop for name in names
                          collect (assoc name paths :test #'string=))))
  (check "cmsy10 轮廓：glyph-paths 里有 cal-A..cal-Z 共 26 条"
         (and (= (length cal-entries) 26)
              (every (lambda (e) (and e (stringp (cdddr e)) (> (length (cdddr e)) 20)))
                     cal-entries))
         (format nil "有 ~d/26 条"
                 (count-if (lambda (e) (and e (stringp (cdddr e)))) cal-entries)))
  (let ((i (assoc "cal-I" paths :test #'string=)))
    ;; cmsy10 的 I 是上下两条宽横杠：墨迹宽 ~659、高 683（per mille em）；
    ;; Latin Modern Math 的 U+2110（带钩的草写 I）不是这个形状。
    (check "cal-I 轮廓是 CM 的双横杠 I（墨迹宽 > 600、高 ~683）"
           (and i
                (destructuring-bind (x0 y0 x1 y1) (third i)
                  (and (> (- x1 x0) 600)
                       (<= 660 (- y1 y0) 700))))
           (format nil "~s" (and i (third i)))))
  (flet ((entry (unicode)
           (let ((fn (find-symbol "SCRIPT-CAPITAL-GLYPH-NAME" "EIKONAL.MATH.TYPESETTING")))
             (and fn (fboundp fn) (funcall fn unicode)))))
    (check "cal-D（#x1D49F）的轮廓名是 cal-D"
           (equal (entry #x1D49F) "cal-D")
           (format nil "~s" (entry #x1D49F)))
    (check "cal-I（#x2110）的轮廓名是 cal-I"
           (equal (entry #x2110) "cal-I")
           (format nil "~s" (entry #x2110)))
    (check "普通符号不映射成 cal 轮廓（#x2605 → NIL）"
           (null (entry #x2605))
           (format nil "~s" (entry #x2605)))
    (check "粗花体 b-cal-A 仍走 Unicode 文本路线，不套 cmsy 轮廓"
           (null (entry #x1D4D0))
           (format nil "~s" (entry #x1D4D0))))
  (let* ((fonts (eikonal.math::cm-fonts))
         (cmr (aref fonts 0))
         (cmsy (aref fonts 2))
         (cm-glyph-name (find-symbol "CM-GLYPH-NAME" "EIKONAL.MATH.TYPESETTING")))
    (check "SVG 路径：cmr 的 #x1D49F 选出 cal-D 轮廓"
           (and cm-glyph-name (fboundp cm-glyph-name)
                (equal (funcall cm-glyph-name cmr #x1D49F) "cal-D"))
           (format nil "~s" (and cm-glyph-name (fboundp cm-glyph-name)
                                 (funcall cm-glyph-name cmr #x1D49F))))
    (check "SVG 路径：cmsy 的 112 仍是 radical（回归）"
           (and cm-glyph-name (fboundp cm-glyph-name)
                (equal (funcall cm-glyph-name cmsy 112) "radical")))
    (check "CLIM 绘制：cmr 的 #x1D49F 用 cal-D 轮廓"
           (equal (eikonal.math::cmex-outline-name cmr #x1D49F) "cal-D")
           (format nil "~s" (eikonal.math::cmex-outline-name cmr #x1D49F)))
    (flet ((w (font code)
             (eikonal.math.typesetting:math-font-char-width font code)))
      ;; TeX 用 cmsy10 的槽位排 \mathcal：I 是 0.545em，而 cmr 的 I 只有 0.361em。
      (check "cal-I 的盒宽取 cmsy10 的 I（0.545em），不是 cmr I（0.361em）"
             (and (= (w cmr #x2110) (w cmsy (char-code #\I)))
                  (> (w cmr #x2110) (w cmr (char-code #\I)))))
      (check "cal-A 的盒宽取 cmsy10 的 A（0.798em）"
             (= (w cmr #x1D49C) (w cmsy 65))
             (format nil "cal-A=~a cmsy-A=~a cmr-A=~a"
                     (w cmr #x1D49C) (w cmsy 65) (w cmr 65))))))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
