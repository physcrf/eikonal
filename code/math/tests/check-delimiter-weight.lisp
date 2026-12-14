;;; 审计：长大的角括号按**比例**放大，不是换成“只长高不加粗”的 CM 大设计。
;;;
;;;   sbcl --non-interactive --load check-delimiter-weight.lisp
;;;
;; 用户 2026-12-04 报「(5) 的尖括号比 (3,4) 的粗」：mnd.eikon 里 (3)(4) 的
;;; `⟨T b₁b₂†⟩` 因内容更高，定界符跳到 cmex 的 18pt 设计（CM 的大设计只长高不加粗，
;;; 画的是 LM Math 的轮廓）；而 (5) `⟨T X₁X₂⟩` 停在 10pt，那个 10pt 字形以前用
;;; **文本字体**的 U+27E8——比 LM Math 重一档。实测墨点密度 0.14（大设计）vs 0.35
;;; （文本字体）。两个方向都不对：把大设计改成“按比例放大”会让 (3,4) 太粗（用户
;;; 2026-12-04 第二轮反馈），正确做法是让 10pt 也走 LM Math 的轮廓（CMSY-GLYPH-NAMES
;;; 里的 104/105），两边同一套笔画。
;;;
;;; 用离屏光栅量密度：墨点数 / (字形宽 × 墨高)，阈值见 DARK-P。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math"))

(defun render (expression &key (width 700) (height 300))
  (let ((object (eikonal.math:make-math-formula expression)))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width width :height height)
      (multiple-value-bind (w ascent descent)
          (eikonal.math:formula-size object)
        (declare (ignore w descent))
        (eikonal.editor.api:draw-inline-object object canvas 20 180 ascent)))))

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun ink-density (expression)
  "Expression 最左边那个字形（一个定界符）的墨点密度：墨点数 / (宽 × 墨高)。"
  (let* ((image (render expression))
         (array (climi::pattern-array image))
         (width (climi::pattern-width image))
         (height (climi::pattern-height image))
         (cols (make-array width :initial-element 0))
         (rows (make-array height :initial-element 0)))
    (dotimes (y height)
      (dotimes (x width)
        (when (dark-p (aref array y x))
          (incf (aref cols x))
          (incf (aref rows y)))))
    (let* ((first (position-if #'plusp cols))
           (last (and first (or (position 0 cols :start first) width)))
           (ink 0) (ymin height) (ymax -1))
      (when first
        (loop for x from first below last do (incf ink (aref cols x)))
        (dotimes (y height)
          (when (plusp (aref rows y)) (setf ymin (min ymin y) ymax (max ymax y))))
        (/ ink (float (* (- last first) (1+ (- ymax ymin)))))))))

(defun langle-formula (content)
  (eikonal.math:delim "langle" content "rangle"))

(let* ((small (ink-density
               (langle-formula
                (eikonal.math:seq #\T
                                  (eikonal.math:sub #\X 1)
                                  (eikonal.math:sub #\X 2)))))
       (grown (ink-density
               (langle-formula
                (eikonal.math:seq #\T
                                  (eikonal.math:sub #\b 1)
                                  (eikonal.math:sup (eikonal.math:sub #\b 2) #\†)))))
       (ratio (/ small grown)))
  (check "10pt 的 ⟨ 有墨" (and small (plusp small)) (format nil "density=~a" small))
  (check "长大的 ⟨ 有墨" (and grown (plusp grown)) (format nil "density=~a" grown))
  ;; 0.25 是分界线：文本字体的 10pt 字形 0.35、按比例放大的大设计 0.40，LM Math 的
  ;; 设计是 0.11–0.18。两条都要细，而且彼此不能差出一倍。
  (check "10pt 的 ⟨ 是 LM Math 的细笔画"
         (and small (<= small 0.25))
         (format nil "density=~,3f" small))
  (check "长大的 ⟨ 仍然是 CM 大设计的细笔画"
         (and grown (<= grown 0.25))
         (format nil "density=~,3f" grown))
  (check "两档 ⟨ 的笔画粗细一致（差不超过一倍）"
         (and small grown (<= 0.6 ratio 1.6))
         (format nil "10pt=~,3f grown=~,3f ratio=~,2f" small grown ratio)))

(report-audit :label "角括号笔画检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
