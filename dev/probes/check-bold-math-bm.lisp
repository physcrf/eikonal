;;; check-bold-math-bm.lisp --- 粗体数学字母一律按 LaTeX \bm 画成 CMMIB 粗斜体。
;;;
;;; 用户 2026-12-28：derivations.eikon 的 𝒟[ā, 𝐚] 里 𝐚（U+1D41A，数学粗体小写 a）
;;; "黑体没有用数学字体" / "这个对应 latex 的 bm 命令"。原因：页面里的是 b-up-*
;;; （U+1D400 块里的粗直立体），BOLD-MATH-GLYPH-NAME 按度量目标 (:CMBX . 97) 选了
;;; cm-cmbx-a（粗直立），看起来像文本黑体。修复：粗体数学字母一律先取 CMMIB 粗斜体
;;; 轮廓，CMMIB 没有的槽位（数字）才退回 CMBX。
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

(let* ((fonts (eikonal.math::cm-fonts))
       (cmr (aref fonts 0))
       (cm-glyph-name (find-symbol "CM-GLYPH-NAME" "EIKONAL.MATH.TYPESETTING"))
       (paths eikonal.math.typesetting::*math-glyph-paths*))
  (flet ((glyph (code) (and cm-glyph-name (fboundp cm-glyph-name)
                            (funcall cm-glyph-name cmr code))))
    (check "𝐚（#x1D41A）走 CMMIB 粗斜体轮廓（\\bm），不是 cm-cmbx-a 粗直立"
           (equal (glyph #x1D41A) "cm-cmmib-a")
           (format nil "~s" (glyph #x1D41A)))
    (check "粗体大写 #x1D400 也是 cm-cmmib-A"
           (equal (glyph #x1D400) "cm-cmmib-A")
           (format nil "~s" (glyph #x1D400)))
    (check "CMMIB 没有的槽位（粗体数字 #x1D7CE）仍退回 cm-cmbx-zero"
           (equal (glyph #x1D7CE) "cm-cmbx-zero")
           (format nil "~s" (glyph #x1D7CE)))
    (check "cm-cmmib-a / cm-cmmib-A 轮廓在 glyph-paths 里"
           (and (assoc "cm-cmmib-a" paths :test #'string=)
                (assoc "cm-cmmib-A" paths :test #'string=)))))
(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
