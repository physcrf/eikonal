;;; 审计：公式算子 source box（CP3c）与行内绘制。
;;;
;;;   sbcl --non-interactive --load check-formula-presentation.lisp
;;;
;;; 用户 2026-11-24：在行内公式里键入 `f(x)=1`，屏幕上只留下 `f(x)`，光标不见了，
;;; 离开数学模式后再也进不去。原因是绘制时收集算子 presentation 的盒树遍历在最后
;;; 一个孩子之后还对 NIL 调 FORMULA-BOX-WIDTH；一次 TYPE-ERROR 让整次重画中止，
;;; 屏幕停在 `f(x)`，光标和后续重画都没了。
;;;
;;; 这里直接调 `INLINE-OBJECT-EXTRA-PRESENTATION-BOXES`，也就是绘制路径调用的那条
;;; 接口：`=`、`+`、`sin` 都必须返回几何有效的算子盒，结构 form 不投影算子，并且
;;; 遍历不能因为盒树走完而报错。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math"))


(defparameter *scale* 2/65536)

(defun operator-boxes (expression)
  "The :FORMULA-OPERATOR presentations of EXPRESSION, or the signalled condition."
  (handler-case
      (eikonal.presentation:inline-object-extra-presentation-boxes
       (eikonal.math:make-math-formula expression :scale *scale*)
       :stream nil)
    (error (condition) condition)))

(defun operator-box (boxes head)
  (find head boxes
        :key (lambda (entry)
               (getf (getf entry :parameters) :operator))
        :test #'string=))

(defun box-width (entry)
  (eikonal.editor.api:box-width (getf entry :box)))

;;; 用户的原式：`f(x)=1`。旧代码在 `=` 的盒树遍历里对 NIL 取宽，整次绘制直接中止。
(let ((boxes (operator-boxes (eikonal.math:seq
                                 (eikonal.math:seq (eikonal.math:var "f")
                                                   (eikonal.math:fence :paren (eikonal.math:var "x")))
                                 #\= 1))))
  (check "f(x)=1 收集算子盒不报错" (listp boxes) (format nil "~s" boxes))
  (when (listp boxes)
    (let ((equals (operator-box boxes "=")))
      (check "f(x)=1 找到等号算子盒" (not (null equals))
             (format nil "~s" boxes))
      (when equals
        (check "等号算子盒宽度为正" (plusp (box-width equals))
               (format nil "width=~s" (box-width equals)))
        (check "等号位于左操作数右侧" (plusp (eikonal.typesetting:box-x (getf equals :box)))
               (format nil "x=~s" (eikonal.typesetting:box-x (getf equals :box))))))))

;;; 其它常见算子走同一条遍历。
(let ((boxes (operator-boxes (eikonal.math:plus #\a #\b))))
  (check "a+b 收集算子盒不报错" (listp boxes) (format nil "~s" boxes))
  (when (listp boxes)
    (let ((plus (operator-box boxes "+")))
      (check "a+b 找到加号算子盒" (not (null plus)) (format nil "~s" boxes))
      (when plus
        (check "加号算子盒宽度为正" (plusp (box-width plus))
               (format nil "width=~s" (box-width plus)))))))

;;; 函数名字形是一条连续 CHAR 的 hlist；这里只要求找到它本身，不涉及参数里的
;;; 结构标注（`sin` 的参数盒没有 source，嵌套算子不在本层保证）。
(let ((boxes (operator-boxes (eikonal.math:application "sin"
                                                       (eikonal.math:var "x")))))
  (check "sin x 收集函数名算子盒" (listp boxes) (format nil "~s" boxes))
  (when (listp boxes)
    (check "sin 的算子盒宽度为正"
           (plusp (box-width (operator-box boxes "sin")))
           (format nil "~s" boxes))))

;;; 结构 form 没有算子字形可投影：这仍必须是空表而不是错误。
(dolist (expression (list (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:fence :paren (eikonal.math:var "x")) (eikonal.math:radical #\x)))
  (let ((boxes (operator-boxes expression)))
    (check (format nil "结构 form ~s 不投影算子盒" expression)
           (equal boxes '())
           (format nil "~s" boxes))))

;;; 用户 2026-11-24：截图里 f(x)=1 的 baseline 有一条横杠，下面一行 `sin x=1` 的
;;; 底缘整行消失。presentation 的背景色描边原来画在公式之后：深度为 0 的公式
;;; （`sin (= x 1)`）描边正好落在 baseline，把最后一行字擦掉；深度非 0 的公式
;;; 也会丢掉边缘抗锯齿像素。这里逐行比较「只画公式」和「记录 presentation + 画
;;; 公式」的墨迹，两者必须逐行相同。
(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun ink-row-counts (expression present-p)
  "Rows of dark pixels for EXPRESSION, drawn plain or through PRESENT-INLINE-OBJECT."
  (let* ((formula (eikonal.math:make-math-formula
                   expression :scale (* 9/10 1/32768)))
         (width 220)
         (height 100)
         (x0 20)
         (baseline 50))
    (multiple-value-bind (formula-width ascent descent)
        (eikonal.math:formula-size formula)
      (declare (ignore formula-width descent))
      (let ((image
              (eikonal.clim.raster-image:with-output-to-rgba-pattern
                  (canvas :width width :height height)
                (if present-p
                    (eikonal.editor.api:present-inline-object
                     formula canvas x0 baseline ascent)
                    (eikonal.editor.api:draw-inline-object
                     formula canvas x0 baseline ascent)))))
        (let ((array (climi::pattern-array image))
              (rows '()))
          (dotimes (y height)
            (let ((count 0))
              (dotimes (x width)
                (when (dark-p (aref array y x)) (incf count)))
              (when (plusp count)
                (push (cons y count) rows))))
          (nreverse rows))))))

(dolist (expression (list (eikonal.math:application "sin" (eikonal.math:seq (eikonal.math:var "x") #\= 1))
                          (eikonal.math:seq (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:ldelim ")")) #\= 1)))
  (let ((plain (ink-row-counts expression nil))
        (present (ink-row-counts expression t)))
    (check (format nil "presentation 记录不改变公式像素：~s" expression)
           (equal plain present)
           (format nil "plain=~s present=~s" plain present))))

;;; 公式子式盒的高度/深度。:CHAR 节点把高度/深度存在字体里，不能直接读
;;; TEX:N-HEIGHT/DEPTH —— 否则每个叶子盒都是 0x0，presentation 描边退化成 baseline
;;; 上的一条横线，把公式底行擦掉（用户 2026-11-24 又报）。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:ldelim ")")) #\= 1)
                 :scale (* 9/10 1/32768)))
       (boxes (eikonal.math:formula-sub-boxes formula)))
  (check "公式子式盒都有实际高度或深度"
         (every (lambda (entry)
                  (let ((box (cdr entry)))
                    (or (plusp (eikonal.typesetting:box-height box))
                        (plusp (eikonal.typesetting:box-depth box)))))
                boxes)
         (format nil "~s"
                 (loop for (path . box) in boxes
                       collect (list path
                                     (eikonal.typesetting:box-height box)
                                     (eikonal.typesetting:box-depth box)))))
  (let ((f-box (cdr (assoc '(0 0) boxes :test #'equal)))
        (paren-box (cdr (assoc '(0 1) boxes :test #'equal))))
    (check "f 子式盒带 descender"
           (and f-box (plusp (eikonal.typesetting:box-depth f-box)))
           (format nil "~s" f-box))
    (check "括号子式盒带 depth"
           (and paren-box (plusp (eikonal.typesetting:box-depth paren-box)))
           (format nil "~s" paren-box))))

;;; 整页重绘：presentation 记录（根盒 + 子式/算子盒的背景色描边）不能改变公式
;;; 墨迹。旧顺序/旧几何会在 baseline 上多出白线，逐行比较即可抓到。
(defun page-ink-row-counts (presentation-p)
  (let* ((formula-1 (eikonal.math:make-math-formula
                     (eikonal.math:seq (eikonal.math:seq (eikonal.math:var "f") (eikonal.math:ldelim "(") (eikonal.math:var "x") (eikonal.math:ldelim ")")) #\= 1)
                     :scale nil :ink nil :style :inline :version 1))
         (formula-2 (eikonal.math:make-math-formula
                     (eikonal.math:application "sin" (eikonal.math:seq (eikonal.math:var "x") #\= 1))
                     :scale nil :ink nil :style :inline :version 1))
         (page (eikonal.base:document formula-1 :line formula-2 :line))
         (document (eikonal.base:document-from-page page))
         (pattern
           (eikonal.clim.extensions:with-output-to-drawing-stream
               (stream :raster :pattern :width 400 :height 160 :recording-p t)
             (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                    (eikonal.editor.surface:*document-surface-style-stream* stream))
               (let ((layout
                       (eikonal.typesetting:typeset-document
                        document metrics :width 376
                        :style-context
                        #'eikonal.editor.surface:document-surface-style-context)))
                 (let ((eikonal.editor.base::*presentation-document*
                         (and presentation-p document)))
                   (eikonal.editor.base:paint-typeset-layout
                    layout stream :x 12 :y 20)))))))
    (let ((array (climi::pattern-array pattern))
          (rows '()))
      (dotimes (y (array-dimension array 0))
        (let ((count 0))
          (dotimes (x (array-dimension array 1))
            (when (dark-p (aref array y x)) (incf count)))
          (when (plusp count)
            (push (cons y count) rows))))
      (nreverse rows))))

(let ((plain (page-ink-row-counts nil))
      (recorded (page-ink-row-counts t)))
  (check "整页 presentation 记录不改变公式墨迹行"
         (equal plain recorded)
         (format nil "plain=~s recorded=~s" plain recorded)))

;;; display 公式独占一行并居中；inline 公式仍随文字流。
(let* ((inline (eikonal.math:make-math-formula
                (eikonal.math:seq (eikonal.math:var "x") #\= 1) :scale nil :ink nil :style :inline :version 1))
       (display (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) :scale nil :ink nil :style :display :version 1)))
  (let* ((document (eikonal.base:document-from-page
                    (eikonal.base:document "abc" inline display "def")))
         (layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics)
                  :width 400 :style-context (constantly nil)
                  :paragraph-style
                  #'eikonal.editor.surface:document-surface-default-paragraph-style))
         (lines (eikonal.typesetting:layout-lines layout))
         (display-line (find 2 lines
                             :key #'eikonal.typesetting:line-box-node-first)))
    (check "display 公式独占一行"
           (= (length lines) 3)
           (format nil "lines=~d" (length lines)))
    (check "display 公式居中"
           (and display-line
                (< (abs (- (eikonal.typesetting:box-x display-line)
                           (/ (- 400
                                 (eikonal.typesetting:box-width display-line))
                              2)))
                   0.01))
           (format nil "line=~s" display-line)))
  (let* ((document (eikonal.base:document-from-page
                    (eikonal.base:document "abc" inline "def")))
         (layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics)
                  :width 400 :style-context (constantly nil)
                  :paragraph-style
                  #'eikonal.editor.surface:document-surface-default-paragraph-style)))
    (check "inline 公式不强制断行"
           (= (length (eikonal.typesetting:layout-lines layout)) 1)
           (format nil "lines=~d"
                   (length (eikonal.typesetting:layout-lines layout))))))

(report-audit :label "公式算子 presentation 检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
