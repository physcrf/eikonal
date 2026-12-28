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
    (check "SVG 路径：cmsy 的 112 是 CM cmsy 小根号（cm-cmsy-radical）"
           (and cm-glyph-name (fboundp cm-glyph-name)
                (equal (funcall cm-glyph-name cmsy 112) "cm-cmsy-radical"))
           (format nil "~s" (and cm-glyph-name (fboundp cm-glyph-name)
                                 (funcall cm-glyph-name cmsy 112))))
    (check "SVG 路径：cmsy 关系符/减号已全量走 CM（0 = cm-cmsy-minus，20 = cm-cmsy-lessequal）"
           (and cm-glyph-name (fboundp cm-glyph-name)
                (equal (funcall cm-glyph-name cmsy 0) "cm-cmsy-minus")
                (equal (funcall cm-glyph-name cmsy 20) "cm-cmsy-lessequal"))
           (format nil "~s ~s"
                   (funcall cm-glyph-name cmsy 0)
                   (funcall cm-glyph-name cmsy 20)))
    (let ((cmex10 (aref fonts 3))
          (cmex7 (aref fonts 7))
          (cmex7-at-5pt (aref fonts 11)))
      (check "SVG 路径：cmex 全量走 CM（cmex10 80 = cm-cmex-summationtext）"
             (equal (funcall cm-glyph-name cmex10 80)
                    "cm-cmex-summationtext")
             (format nil "~s" (funcall cm-glyph-name cmex10 80)))
      (check "cmex script 用 cmex7 设计（后缀 7）"
             (equal (funcall cm-glyph-name cmex7 80)
                    "cm-cmex-summationtext7")
             (format nil "~s" (funcall cm-glyph-name cmex7 80)))
      (check "cmex scriptscript 仍是 cmex7@5pt 的轮廓（没有 cmex5，后缀仍是 7）"
             (equal (funcall cm-glyph-name cmex7-at-5pt 80)
                    "cm-cmex-summationtext7")
             (format nil "~s" (funcall cm-glyph-name cmex7-at-5pt 80))))
    (let ((cmr7 (aref fonts 4)))
      (check "\bm 粗体 b-* 走 CM 的 CMMIB 轮廓（U+1D400 也画粗斜体，数字仍 CMBX）"
             (and (equal (funcall cm-glyph-name cmr #x1D468) "cm-cmmib-A")
                  (equal (funcall cm-glyph-name cmr #x1D736)
                         "cm-cmmib-alpha")
                  (equal (funcall cm-glyph-name cmr #x1D400) "cm-cmmib-A")
                  (equal (funcall cm-glyph-name cmr #x1D41A) "cm-cmmib-a")
                  (equal (funcall cm-glyph-name cmr #x1D7CE) "cm-cmbx-zero")
                  (assoc "cm-cmmib-A" paths :test #'string=)
                  (assoc "cm-cmbx-zero" paths :test #'string=))
             (format nil "b-A=~s b-alpha=~s b-up-A=~s b-0=~s"
                     (funcall cm-glyph-name cmr #x1D468)
                     (funcall cm-glyph-name cmr #x1D736)
                     (funcall cm-glyph-name cmr #x1D400)
                     (funcall cm-glyph-name cmr #x1D7CE)))
      (check "bold script 仍用独立 cmmib7 设计（后缀 7）"
             (equal (funcall cm-glyph-name cmr7 #x1D468) "cm-cmmib-A7")
             (format nil "~s" (funcall cm-glyph-name cmr7 #x1D468)))
      (check "普通 \\mathcal 花体仍是 cal-A（不被粗体路径抢走）"
             (equal (funcall cm-glyph-name cmr #x1D49C) "cal-A")
             (format nil "~s" (funcall cm-glyph-name cmr #x1D49C))))
    (check "CM 文本度量轮廓（cm-*/cal-*）不按盒高二次拉伸；cmex 悬挂设计仍按盒映射"
           (let ((fn (find-symbol "CM-METRIC-OUTLINE-NAME-P"
                                  "EIKONAL.MATH.TYPESETTING")))
             (and fn (fboundp fn)
                  (funcall fn "cm-cmmi-M")
                  (funcall fn "cm-cmsy-minus")
                  (funcall fn "cm-cmmib-A")
                  (not (funcall fn "cm-cmex-bracketleftBig"))
                  (not (funcall fn "summation")))))
    (check "轮廓设计缓存按 EQUAL 区分大小写（M/m 不互相命中）"
           (eq (hash-table-test eikonal.math::*outline-design-cache*)
               'equal)
           (format nil "~s" (hash-table-test eikonal.math::*outline-design-cache*)))
    (let ((fn (find-symbol "CM-OUTLINE-NATURAL-ORIGIN-P"
                           "EIKONAL.MATH.TYPESETTING"))
          (cmex10 (aref fonts 3)))
      (check "cmex 大运算符/宽重音（70–103）按基线原点，定界符/根号/装配件按盒映射"
             (and fn (fboundp fn)
                  (funcall fn cmex10 88 "cm-cmex-summationdisplay")
                  (funcall fn cmex10 98 "cm-cmex-hatwide")
                  (not (funcall fn cmex10 104 "cm-cmex-bracketleftBig"))
                  (not (funcall fn cmex10 112 "cm-cmex-radicalbig"))
                  (not (funcall fn cmex10 48 "cm-cmex-parenlefttp")))))
    (check "CLIM 绘制：cmr 的 #x1D49F 用 cal-D 轮廓"
           (equal (eikonal.math::cmex-outline-name cmr #x1D49F) "cal-D")
           (format nil "~s" (eikonal.math::cmex-outline-name cmr #x1D49F)))
    (check "CLIM 绘制：粗体 b-A 也用 cm-cmmib-A 轮廓"
           (equal (eikonal.math::cmex-outline-name cmr #x1D468)
                  "cm-cmmib-A")
           (format nil "~s" (eikonal.math::cmex-outline-name cmr #x1D468)))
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
