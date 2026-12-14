;;; 对象 API 的审计：公式是 Lisp 对象，present 到屏幕上。
;;;
;;;   sbcl --non-interactive --load check-math-objects.lisp
;;;
;;; 这些断言全部走 MATH-OBJECTS.LISP 那条路：公式用 Lisp 表达式写
;;; （(make-math-formula ...)），文档是对象序列；
;;; 没有任何标记文本参与。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
;; 本仓 tests/ 只放测试；bootstrap 与审计小工具仍来自同级的 eikonal checkout。
(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))

;; 显式登记本仓的 .asd，再按系统名加载；不走 eikonal.package:load-package。
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math"))



;; TeX 引擎已收编进本仓：用私有包。核心现在也有 eikonal.typesetting（T4 文本
;; 排版），那是另一个系统/包；这里确认 math 引擎不是它。
(check "TeX 引擎是 math 私有包，不是核心的 eikonal.typesetting"
       (let ((math (find-package '#:eikonal.math.typesetting))
             (core (find-package '#:eikonal.typesetting)))
         (and math (not (eq math core)))))

(defparameter *formula-scale* 2/65536)          ; 2px/pt

(defun formula (expression &key ink)
  (eikonal.math:make-math-formula expression :scale *formula-scale*
                                                      :ink ink))

(defun size (expression)
  "公式的 (width ascent descent)，单位像素。"
  (multiple-value-list (eikonal.math:formula-size (formula expression))))

(defun width (expression) (first (size expression)))
(defun total-height (size) (+ (second size) (third size)))

;;; ---------------------------------------------------------------------------
;;; 画东西：把公式直接画在一张图上（留出上边余量，才有得量）
;;; ---------------------------------------------------------------------------

(defun draw-formula-alone (expression &key (x 20) (baseline 120)
                                         (width 400) (height 200) ink)
  (let ((object (formula expression :ink ink)))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width width :height height)
      (multiple-value-bind (w ascent descent)
          (eikonal.math:formula-size object)
        (declare (ignore w descent))
        (eikonal.editor.api:draw-inline-object
         object canvas x baseline ascent)))))

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun count-dark (image)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (dark-p (aref array y x)) (incf count))))
    count))

(defun count-red (image)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (let ((pixel (aref array y x)))
          (when (and (> (ldb (byte 8 16) pixel) 128)
                     (< (ldb (byte 8 8) pixel) 100)
                     (< (ldb (byte 8 0) pixel) 100))
            (incf count)))))
    count))

(defun longest-run-row (image)
  "最长的一段横向墨迹所在的行（根号的横杠）。"
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (best-row nil) (best-run 0))
    (dotimes (y height)
      (let ((run 0))
        (dotimes (x width)
          (if (dark-p (aref array y x)) (incf run) (setf run 0))
          (when (> run best-run) (setf best-run run best-row y)))))
    (values best-row best-run)))

(defun ink-top-in-band (image x1 x2)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image)))
    (loop for y from 0 below height
          when (loop for x from (max 0 (min x1 width)) below (min x2 width)
                     thereis (dark-p (aref array y x)))
            return y)))

(defun ink-bottom-in-band (image x1 x2)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (last nil))
    (loop for y from 0 below height
          when (loop for x from (max 0 (min x1 width)) below (min x2 width)
                     thereis (dark-p (aref array y x)))
            do (setf last y))
    last))

;;; ---------------------------------------------------------------------------
;;; 1. 对象与 present
;;; ---------------------------------------------------------------------------

(defparameter *quadratic*
  (eikonal.math:seq #\x #\=
                    (eikonal.math:frac
                     (eikonal.math:plus
                      (eikonal.math:minus #\b)
                      (eikonal.math:radical
                       (eikonal.math:minus (eikonal.math:sup #\b 2)
                                           (eikonal.math:seq 4 #\a #\c))))
                     (eikonal.math:seq 2 #\a))))

(defparameter *object* (formula *quadratic*))
(defparameter *fraction* (formula (eikonal.math:frac 1 2)))

(format t "~&@@@ 对象：~s~%@@@ 度量：~s~%" *object* (size *quadratic*))

(check "公式是 Lisp 对象（inline-object-p）"
       (eikonal.editor.api:inline-object-p *object*))
(check "它的 presentation 类型是 MATH-FORMULA"
       (eq (eikonal.editor.api:inline-object-presentation-type *object*)
           'eikonal.math::math-formula)
       (format nil "~s" (eikonal.editor.api:inline-object-presentation-type
                         *object*)))

;; 画进 recording stream：应当记下一个 presentation，而且东西真的画出来了
(defparameter *recorded* nil)
(defparameter *record-ink* nil)
(eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 200)
  (let ((record (eikonal.clim:with-output-to-output-record (canvas)
                  (eikonal.editor.api:present-inline-object
                   *object* canvas 20 150
                   (second (multiple-value-list
                            (eikonal.editor.api:inline-object-metrics
                             *object* canvas)))))))
    (let ((presentations 0))
      (eikonal.clim:map-over-output-records
       (lambda (child)
         (when (typep child 'eikonal.clim:presentation)
           (incf presentations)
           (setf *recorded* (eikonal.clim:presentation-object child))))
       record)
      (setf *record-ink* presentations))))

(check "present-inline-object 记下了一个 presentation，而且就是那个公式对象"
       (and (= *record-ink* 1) (eq *recorded* *object*))
       (format nil "record ~a，对象 ~s" *record-ink* (eq *recorded* *object*)))

;; (eikonal.clim:present ...) 在光标处画，并把光标推过去
(defparameter *present-width* nil)
(eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 200)
  (let ((x0 (eikonal.clim:stream-cursor-position canvas)))
    (eikonal.clim:present *fraction* 'eikonal.math::math-formula :stream canvas)
    (setf *present-width* (- (eikonal.clim:stream-cursor-position canvas) x0))))
(check "(eikonal.clim:present formula 'math-formula) 画出公式并把光标推过它的宽度"
       (< (abs (- *present-width* (first (size (eikonal.math:frac 1 2))))) 1)
       (format nil "光标前进 ~a，公式宽 ~a" *present-width*
               (first (size (eikonal.math:frac 1 2)))))

;;; ---------------------------------------------------------------------------
;;; 2. 表语法：每个形式都排得出来，而且关系对
;;; ---------------------------------------------------------------------------

(check "(+ a b) 比 (list a b) 宽（Bin 的中缀间距）"
       (> (width (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))) (width (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))))
       (format nil "~a vs ~a" (width (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))) (width (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")))))
;; 间距本身：把操作数的宽度减掉，剩下的就是位置类带来的空隙。
(flet ((gap (expression operator)
         (- (width expression) (width 'a) (width operator) (width 'b))))
  (check "Rel 的间距比 Bin 大（plain.tex：5mu vs 4mu）"
         (> (gap (eikonal.math:seq (eikonal.math:var "a") #\< (eikonal.math:var "b")) "<") (gap (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) "+"))
         (format nil "Rel 空 ~a，Bin 空 ~a" (gap (eikonal.math:seq (eikonal.math:var "a") #\< (eikonal.math:var "b")) "<") (gap (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) "+")))
  (check "两个 Rel 的间距一样（= 和 < 都是 5mu）"
         (= (gap (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:var "b")) "=") (gap (eikonal.math:seq (eikonal.math:var "a") #\< (eikonal.math:var "b")) "<"))
         (format nil "~a vs ~a" (gap (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:var "b")) "=") (gap (eikonal.math:seq (eikonal.math:var "a") #\< (eikonal.math:var "b")) "<"))))
(check "局部 color 真的画出红色"
       (plusp (count-red (draw-formula-alone (eikonal.math:color :red (eikonal.math:var "x"))))))
(check "(frac a b) 有正的 depth（分数是立体摞起来的）"
       (plusp (third (size (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")))))
       (format nil "~s" (size (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")))))
(check "(^ x 2) 比 x 高（上标抬起来了）"
       (> (total-height (size (eikonal.math:sup (eikonal.math:var "x") 2))) (total-height (size 'x)))
       (format nil "~a vs ~a" (total-height (size (eikonal.math:sup (eikonal.math:var "x") 2)))
               (total-height (size 'x))))
(check "(sqrt x) 比 x 高（根号有自己的横杠）"
       (> (total-height (size (eikonal.math:radical (eikonal.math:var "x")))) (total-height (size 'x)))
       (format nil "~a vs ~a" (total-height (size (eikonal.math:radical (eikonal.math:var "x"))))
               (total-height (size 'x))))
(check "(big sum i n (frac 1 (^ n 2))) 排出盒（上下限在 display 里放上下）"
       (> (total-height (size (eikonal.math:seq (eikonal.math:big :sum (eikonal.math:var "i") (eikonal.math:var "n")) (eikonal.math:frac 1 (eikonal.math:sup (eikonal.math:var "n") 2)))))
          (total-height (size (eikonal.math:frac 1 (eikonal.math:sup (eikonal.math:var "n") 2)))))
       (format nil "~s" (size (eikonal.math:seq (eikonal.math:big :sum (eikonal.math:var "i") (eikonal.math:var "n")) (eikonal.math:frac 1 (eikonal.math:sup (eikonal.math:var "n") 2))))))
(check "(matrix (row a b) (row c d)) 比一行高"
       (> (total-height (size (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")) (eikonal.math:row (eikonal.math:var "c") (eikonal.math:var "d")))))
          (total-height (size (eikonal.math:matrix (eikonal.math:row (eikonal.math:var "a") (eikonal.math:var "b")))))))
(check "(delim |(| (frac 1 2) |)|) 比里面的分数宽"
       (> (width (eikonal.math:delim "(" (eikonal.math:frac 1 2) ")")) (width (eikonal.math:frac 1 2))))
(check "Lisp 比例 1/2 与 (frac 1 2) 逐位相同（比例就是分数）"
       (equal (size 1/2) (size (eikonal.math:frac 1 2)))
       (format nil "~s vs ~s" (size 1/2) (size (eikonal.math:frac 1 2))))
(check "数字 42 排得出，3.5 排得出"
       (and (plusp (width 42)) (plusp (width 3.5))))
(check "名字当形式用：(subset A B) 排出正宽度"
       (plusp (width (eikonal.math:application "subset" (eikonal.math:var "a") (eikonal.math:var "b"))))
       (format nil "~a" (width (eikonal.math:application "subset" (eikonal.math:var "a") (eikonal.math:var "b")))))
(check "没有参数的名字与裸名字一样：(forall) = forall"
       (equal (size (eikonal.math:application "forall")) (size 'forall))
       (format nil "~s vs ~s" (size (eikonal.math:application "forall")) (size 'forall)))
(check "(sin x) 是函数名加参数，比 x 宽"
       (> (width (eikonal.math:application "sin" (eikonal.math:var "x"))) (width 'x)))
(check "符号表不认识的名字退化成直立文本，而不是报错"
       (plusp (width 'zzz)))
(check "字符串是文本：排得出正宽度"
       (plusp (width "if")))

;; 单个字母的大小写：Lisp 读取器会把符号大写，所以约定是——普通符号小写、
;; 关键字大写、转义符号照写。
(check "普通符号 x 是小写数学变量（与转义写法 |x| 一致）"
       (equal (size 'x) (size '|x|))
       (format nil "~s vs ~s" (size 'x) (size '|x|)))
(check "关键字 :X 是大写字母（和大写 A/B 一样宽的那一套）"
       (not (equal (size :X) (size 'x)))
       (format nil ":X ~s vs x ~s" (size :X) (size 'x)))
(check "转义写法 |a| 也是同一个字母（名字里带小写就照写）"
       (equal (size '|a|) (size 'a))
       (format nil "|a| ~s vs a ~s" (size '|a|) (size 'a)))
(check "大写只能写成关键字：:A 与 a 不同"
       (not (equal (size :A) (size 'a)))
       (format nil ":A ~s vs a ~s" (size :A) (size 'a)))
(check "小写名字就是小写字形：gamma 是 γ，不是 Γ（表里两个都有）"
       (not (equal (size 'gamma) (size :Gamma)))
       (format nil "gamma ~s vs :Gamma ~s" (size 'gamma) (size :Gamma)))
(check "关键字都是大写那一套：:Gamma 与 :gamma 一样"
       (equal (size :Gamma) (size :gamma))
       (format nil ":Gamma ~s vs :gamma ~s" (size :Gamma) (size :gamma)))
(check "表里的名字大小写不敏感：bbb-N 与 BBB-N 同度量"
       (equal (size 'bbb-N) (size 'bbb-n))
       (format nil "~s vs ~s" (size 'bbb-N) (size 'bbb-n)))

;;; ---------------------------------------------------------------------------
;;; 2b. 数学函数名：sin cos exp 这类（分类来自 TeXmacs 的 std-symbols.scm）
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 函数名：直立 ~a 个，二元 ~a 个，带上下限 ~a 个~%"
        (length eikonal.math::*function-names*)
        (length eikonal.math::*binary-function-names*)
        (length eikonal.math::*limit-function-names*))

(check "三张函数名表都来自 TeXmacs 的分类，不是空的"
       (and (>= (length eikonal.math::*function-names*) 20)
            (= (length eikonal.math::*binary-function-names*) 2)
            (>= (length eikonal.math::*limit-function-names*) 12))
       (format nil "~a / ~a / ~a" (length eikonal.math::*function-names*)
               (length eikonal.math::*binary-function-names*)
               (length eikonal.math::*limit-function-names*)))
(check "sin cos exp log 是一元文本运算符，det 也是（\\det 不带上下限）"
       (every (lambda (name)
                (member name eikonal.math::*function-names*
                        :test #'string-equal))
              '("sin" "cos" "exp" "log" "tan" "det" "Pr"))
       (format nil "~s" (mapcar (lambda (n)
                                  (member n eikonal.math::*function-names*
                                          :test #'string-equal))
                                '("sin" "det" "lim"))))
(check "div mod 是二元；lim max min sup gcd 带上下限"
       (and (member "div" eikonal.math::*binary-function-names* :test #'string-equal)
            (member "mod" eikonal.math::*binary-function-names* :test #'string-equal)
            (every (lambda (name)
                     (member name eikonal.math::*limit-function-names*
                             :test #'string-equal))
                   '("lim" "max" "min" "sup" "gcd" "liminf"))))

;; 间距：把操作数减掉剩下的空隙。TeX 的 Op-Ord 是 thin(3mu)，
;; Bin 是 medium(4mu)，Rel 是 thick(5mu)。
(flet ((gap (expression operator)
         (- (width expression) (width operator) (width 'x))))
  (check "(sin x) 的 Op 间距是 thin：比 Bin 小、是正的"
         (and (plusp (gap (eikonal.math:application "sin" (eikonal.math:var "x")) "sin"))
              (< (gap (eikonal.math:application "sin" (eikonal.math:var "x")) "sin") (gap (eikonal.math:plus (eikonal.math:var "x") (eikonal.math:var "y")) "+")))
         (format nil "sin 空 ~a，+ 空 ~a" (gap (eikonal.math:application "sin" (eikonal.math:var "x")) "sin") (gap (eikonal.math:plus (eikonal.math:var "x") (eikonal.math:var "y")) "+"))))
(check "函数名是直立的：(sin) 与字符串 \"sin\" 同度量（不是斜体变量）"
       (equal (size (eikonal.math:application "sin")) (size "sin"))
       (format nil "~s vs ~s" (size (eikonal.math:application "sin")) (size "sin")))

(check "(exp x) 比 (sin x) 宽（e x p 三个字母比 s i n 宽）"
       (> (width (eikonal.math:application "exp" (eikonal.math:var "x"))) (width (eikonal.math:application "sin" (eikonal.math:var "x"))))
       (format nil "~a vs ~a" (width (eikonal.math:application "exp" (eikonal.math:var "x"))) (width (eikonal.math:application "sin" (eikonal.math:var "x")))))
;; 注意 div 这个名字有两个身份：TeXmacs 的符号表里 <div> 是除号 ÷，
;; 而它的二元运算符表里 div/mod 又是直立的 mod 那种名字。符号表先命中，
;; 所以 (div a b) 是 a ÷ b；(mod a b) 才走二元函数名那条路。
(check "(div a b) 是除号 ÷（符号表先命中），与 (list a div b) 一样"
       (equal (size (eikonal.math:application "div" (eikonal.math:var "a") (eikonal.math:var "b"))) (size (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "div") (eikonal.math:var "b"))))
       (format nil "~s vs ~s" (size (eikonal.math:application "div" (eikonal.math:var "a") (eikonal.math:var "b"))) (size (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "div") (eikonal.math:var "b")))))
(check "(mod) 是直立的（与字符串 mod 同度量，容差 1px：字距略有出入）"
       (< (abs (- (width (eikonal.math:application "mod")) (width "mod"))) 1)
       (format nil "~a vs ~a" (width (eikonal.math:application "mod")) (width "mod")))
(check "(mod a b) 比 (list a b) 宽（中间那个直立名字占地方）"
       (> (width (eikonal.math:application "mod" (eikonal.math:var "a") (eikonal.math:var "b"))) (width (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))))
       (format nil "~a vs ~a" (width (eikonal.math:application "mod" (eikonal.math:var "a") (eikonal.math:var "b"))) (width (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b")))))
(check "(sin) 没有参数时就是那个运算符本身"
       (equal (size (eikonal.math:application "sin")) (size "sin"))
       (format nil "~s vs ~s" (size (eikonal.math:application "sin")) (size "sin")))
(check "(sin (cos x)) 嵌套也排得出"
       (> (width (eikonal.math:application "sin" (eikonal.math:application "cos" (eikonal.math:var "x")))) (width (eikonal.math:application "sin" (eikonal.math:var "x")))))

;; 上下限：display 里 lim 的下限在运算符下面——墨迹要落到基线以下。
(defparameter *lim-image* (draw-formula-alone (eikonal.math:operator-limits "lim" (eikonal.math:application "to" (eikonal.math:var "x") 0) (eikonal.math:frac (eikonal.math:application "sin" (eikonal.math:var "x")) (eikonal.math:var "x")))
                                              :x 20 :baseline 90))
(defparameter *sin-image* (draw-formula-alone (eikonal.math:application "sin" (eikonal.math:var "x")) :x 20 :baseline 90))
(defparameter *baseline* 90)

(flet ((ink-bottom (image)
         (let ((array (climi::pattern-array image))
               (width (climi::pattern-width image))
               (height (climi::pattern-height image))
               (bottom nil))
           (dotimes (y height)
             (dotimes (x width)
               (when (dark-p (aref array y x)) (setf bottom y))))
           bottom)))
  (format t "~&@@@ lim 的墨迹底 ~a，sin 的墨迹底 ~a（基线 ~a）~%"
          (ink-bottom *lim-image*) (ink-bottom *sin-image*) *baseline*)
  (check "lim 的下限画在基线之下（显示态的 :limits）"
         (> (ink-bottom *lim-image*) (+ *baseline* 8))
         (format nil "lim 底 ~a，基线 ~a" (ink-bottom *lim-image*) *baseline*))
  (check "sin x 没有东西落到基线之下"
         (< (ink-bottom *sin-image*) (+ *baseline* 3))
         (format nil "sin 底 ~a，基线 ~a" (ink-bottom *sin-image*) *baseline*)))

;;; ---------------------------------------------------------------------------
;;; 3. 符号表与度量（数据来自 CM 的 TFM、fontmath 与 TeXmacs 的符号表）
;;; ---------------------------------------------------------------------------

(defparameter *leq* (assoc "leq" eikonal.math::*symbols* :test #'string=))
(check "leq 在符号表里，是 cmsy 的 Rel 20"
       (and *leq* (eq (third *leq*) :rel) (= (fourth *leq*) 2) (= (fifth *leq*) 20))
       (format nil "~s" *leq*))
(check "补进来的 cmsy 20 有真度量（509727sp）"
       (= (eikonal.math.typesetting:math-font-char-width
           (eikonal.math.typesetting:math-font-for (eikonal.math:cm-fonts) 2 0)
           20)
          509727)
       (format nil "~a" (eikonal.math.typesetting:math-font-char-width
                         (eikonal.math.typesetting:math-font-for (eikonal.math:cm-fonts) 2 0)
                         20)))
(check "alpha 是 cmmi 的 11 号（斜体字母槽位）"
       (let ((entry (assoc "alpha" eikonal.math::*symbols* :test #'string=)))
         (and entry (= (fourth entry) 1) (= (fifth entry) 11)))
       (format nil "~s" (assoc "alpha" eikonal.math::*symbols* :test #'string=)))
(check "frak-A 走第二字体（FreeSerif），宽度借用 cmr 的 A（没有 FreeSerif 时跳过）"
       (if (not eikonal.math::*fallback-font-available-p*)
           t
           (and (eq (nth-value 2 (eikonal.math::unicode-fallback "frak-A"))
                    eikonal.math::+fallback-family+)
                (< (width 'frak-A) 20)))
       (if (not eikonal.math::*fallback-font-available-p*)
           "FreeSerif 不在 CLIM 的字体表里；按名字文本回退是设计行为"
           (format nil "~a（名字文本会是 ~a）" (width 'frak-A) (width "frak-A"))))

;;; ---------------------------------------------------------------------------
;;; 4. 字形摆放：墨迹盒映射到 TeX 度量盒
;;; ---------------------------------------------------------------------------

(defparameter *radical-image*
  (draw-formula-alone (eikonal.math:radical (eikonal.math:minus (eikonal.math:sup (eikonal.math:var "b") 2) (eikonal.math:seq 4 (eikonal.math:var "a") (eikonal.math:var "c")))) :x 60))
(defparameter *radical-bar-row* (longest-run-row *radical-image*))
(defparameter *radical-hook-top* (ink-top-in-band *radical-image* 60 82))

(format t "~&@@@ 根号：横杠第 ~a 行，勾顶第 ~a 行~%"
        *radical-bar-row* *radical-hook-top*)

(check "根号的勾不高于横杠（顶端与横杠对齐，差值 <= 3px）"
       (and *radical-bar-row* *radical-hook-top*
            (<= (abs (- *radical-hook-top* *radical-bar-row*)) 3))
       (format nil "勾顶 ~a vs 杠 ~a" *radical-hook-top* *radical-bar-row*))

;; 分数里的根号：引擎挑的是 cmsy 的 radical（度量盒高正好等于设计尺寸），
;; 也不能退回「按 em 猜」那条路。
(defparameter *frac-radical-image*
  (draw-formula-alone (eikonal.math:frac (eikonal.math:radical (eikonal.math:minus (eikonal.math:sup (eikonal.math:var "b") 2) (eikonal.math:seq 4 (eikonal.math:var "a") (eikonal.math:var "c")))) (eikonal.math:seq 2 (eikonal.math:var "a"))) :x 20))
(defparameter *frac-hook-top* (ink-top-in-band *frac-radical-image* 20 38))
(defparameter *frac-hook-bottom* (ink-bottom-in-band *frac-radical-image* 20 38))
(defparameter *frac-top* (ink-top-in-band *frac-radical-image* 0 400))

(format t "~&@@@ 分数里的根号：墨迹 ~a..~a，公式顶端 ~a~%"
        *frac-hook-top* *frac-hook-bottom* *frac-top*)
(check "分数里的根号也画成高的字形，不是一个小勾"
       (and *frac-hook-top* *frac-hook-bottom*
            (> (- *frac-hook-bottom* *frac-hook-top*) 15))
       (format nil "墨迹 ~a..~a" *frac-hook-top* *frac-hook-bottom*))
(check "分数里的根号不探到公式顶端以上"
       (and *frac-hook-top* *frac-top* (>= *frac-hook-top* *frac-top*)))

(check "公式在图上真的画出墨迹"
       (plusp (count-dark (draw-formula-alone *quadratic*)))
       (format nil "~a 个暗像素" (count-dark (draw-formula-alone *quadratic*))))

;;; ---------------------------------------------------------------------------
;;; 5. 颜色是对象的属性
;;; ---------------------------------------------------------------------------

(defparameter *red-image* (draw-formula-alone (eikonal.math:frac 1 2) :ink eikonal.clim:+red+))
(check "(:ink eikonal.clim:+red+) 的公式画成红色（没有黑的）"
       (and (plusp (count-red *red-image*)) (zerop (count-dark *red-image*)))
       (format nil "红 ~a，黑 ~a" (count-red *red-image*) (count-dark *red-image*)))

(defun buffer-elements (buffer)
  "BUFFER 的页面元素：字符串、`:line` 与对象，按节点顺序（与 INSERT-DOCUMENT 同一套）。"
  (loop for index below (eikonal.document:document-node-count buffer)
        for node = (eikonal.document:document-node-at buffer index)
        for kind = (eikonal.document:node-kind node)
        collect (case kind
                  (:text (eikonal.document:node-text node))
                  (:line-break :line)
                  (:inline-object (eikonal.document:node-object node))
                  (t (eikonal.document:node-plain-text node)))))

;;; ---------------------------------------------------------------------------
;;; 6. 文档是对象序列
;;; ---------------------------------------------------------------------------

(defparameter *document*
  (list "text: " (formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))) '(:line) "more text"
        (formula (eikonal.math:frac 1 2))))

(defparameter *document-buffer*
  (eikonal.base:make-empty-text-buffer))
(eikonal.editor.api:insert-document *document-buffer* *document*)

(let ((elements (buffer-elements *document-buffer*)))
  (format t "~&@@@ 文档：~a 行，元素 ~a 个，其中公式 ~a~%"
          (1+ (count :line elements)) (length elements)
          (count-if (lambda (e) (typep e 'eikonal.math:formula)) elements))
  (check "insert-document：字符串变成文本元素，公式变成公式元素"
         (and (= 2 (1+ (count :line elements)))
              (= (length "text: more text")
                 (reduce #'+ (remove-if-not #'stringp elements) :key #'length))
              (= (count-if (lambda (e) (typep e 'eikonal.math:formula)) elements) 2))
         (format nil "字符 ~a，公式 ~a"
                 (reduce #'+ (remove-if-not #'stringp elements) :key #'length)
                 (count-if (lambda (e) (typep e 'eikonal.math:formula)) elements)))
  (check "文档里的公式还认识自己的表达式"
         (equal (eikonal.math:formula-expression
                 (find-if (lambda (e) (typep e 'eikonal.math:formula)) elements))
                '(+ a b))))

;;; ---------------------------------------------------------------------------
;;; 7. 页面写进 .eikon 再载入回来：公式写下来的是**表达式**，不是排好版的盒子
;;; ---------------------------------------------------------------------------
;;;
;;; 写法由 MAKE-LOAD-FORM 给出（MATH-OBJECTS.LISP 末尾那个方法）：文件里就是
;;; `(eikonal.math:math-formula '(list x = 1) :scale …)` —— 真构造函数名（带包名）加真
;;; 参数；载入就是跑它，Lisp 自己求值。写表达式而不是盒子的道理也在这里：盒子是这台
;;; 机器的字体排出来的，表达式才是那个公式。

(defun buffer-document-items (buffer)
  "BUFFER 的页面元素：字符串、`:LINE` 与对象（与 INSERT-DOCUMENT 同一套）。"
  (buffer-elements buffer))

(defun document-file-text (buffer)
  "BUFFER 写成 .eikon 的那串文本（走真流，但不开文件）。"
  (with-output-to-string (stream)
    (eikonal.editor.api:write-document-to-stream buffer stream)))

(defun load-document-text-into-buffer (text)
  "把一串 .eikon 文本**载入**成一块缓冲区（走真流，但不开文件）。"
  (let ((buffer (eikonal.base:make-empty-text-buffer)))
    (with-input-from-string (stream text)
      (eikonal.editor.api:insert-document
       buffer (eikonal.editor.api:document-elements
               (eikonal.editor.api:load-document-from-stream stream))))
    buffer))

(defparameter *document-file* (document-file-text *document-buffer*))

(check "写下来的是构造函数名加参数，不是对象的打印形式"
       ;; PF1 页面用短名 + `(preamble … :requires ("eikonal.math"))` 声明命名空间，
       ;; 不再是带包名的符号（2026-12-07 格式重写；RF1.0.3）。
       (and (search "(math-formula " *document-file*)
            (search ":requires (\"eikonal.math\")" *document-file*)
            (null (search "#<" *document-file*)))
       (format nil "~s" *document-file*))

(check "公式形式带格式版本"
       (search ":version 1" *document-file*)
       (format nil "~s" *document-file*))
(check "未来版本的公式形式被拒绝，而不是猜着排版"
       (handler-case
           (progn (eikonal.math:make-math-formula 'x :version 99) nil)
         (error () t)))

(defparameter *back-buffer* (load-document-text-into-buffer *document-file*))
(defparameter *back-formulas*
  (remove-if-not (lambda (item) (typep item 'eikonal.math:formula))
                 (buffer-document-items *back-buffer*)))

(check "载入回来还是两块缓冲区，两个公式"
       (and (= 2 (1+ (count :line (buffer-document-items *back-buffer*))))
            (= (length *back-formulas*) 2))
       (format nil "~a 行，公式 ~a 个"
               (1+ (count :line (buffer-document-items *back-buffer*)))
               (length *back-formulas*)))
(check "公式的版面形式一字不差（平坦序列）"
       (equal (mapcar (lambda (formula)
                        (eikonal.math:node->form
                         (eikonal.math:formula-node formula)))
                      *back-formulas*)
              '((eikonal.math:seq #\a #\+ #\b)
                (eikonal.math:frac 1 2)))
       (format nil "~s"
               (mapcar (lambda (formula)
                         (eikonal.math:node->form
                          (eikonal.math:formula-node formula)))
                       *back-formulas*)))
(check "公式的 scale 也带回来了"
       (every (lambda (object) (= (eikonal.math:formula-scale object) *formula-scale*))
              *back-formulas*))
(check "载入回来的公式还能排版（有宽度、有高度）"
       (multiple-value-bind (width ascent descent)
           (eikonal.math:formula-size (first *back-formulas*))
         (and (plusp width) (plusp (+ ascent descent))))
       (format nil "~s" (multiple-value-list
                         (eikonal.math:formula-size (first *back-formulas*)))))
(check "正文（字符那些 item）也一模一样"
       (equal (remove-if (lambda (item) (typep item 'eikonal.math:formula))
                         (buffer-elements *document-buffer*))
              (remove-if (lambda (item) (typep item 'eikonal.math:formula))
                         (buffer-elements *back-buffer*))))

;; 颜色是 CLIM 的对象（不是普通数据），写它的是 **CLIM 自己的 MAKE-LOAD-FORM**
;; （命名颜色连名字一起保住：`(climi::make-named-color '"red" …)`），我们这边一句都不用
;; 写。分量照样对得上。
(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.editor.api:insert-document
   buffer (list (formula (eikonal.math:frac 1 2) :ink eikonal.clim:+red+)))
  (let ((text (document-file-text buffer)))
    (check "颜色是它自己的构造形式，不是对象的打印形式"
           (and (search "make-named-color" text)
                (null (search "#<" text)))
           (format nil "~s" text))
    (let* ((back (eikonal.editor.api:document-elements
                  (eikonal.editor.api:load-document-from-stream
                   (make-string-input-stream text))))
           (object (find-if (lambda (item) (typep item 'eikonal.math:formula)) back)))
      (check "载入回来的公式还是红的（三个分量都是那个红）"
             (equalp (multiple-value-list
                      (eikonal.clim:color-rgb (eikonal.math:formula-ink object)))
                     (multiple-value-list (eikonal.clim:color-rgb eikonal.clim:+red+)))
             (format nil "~s"
                     (multiple-value-list
                      (eikonal.clim:color-rgb (eikonal.math:formula-ink object))))))))

(let ((object (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "x") #\= 1))))
  (eikonal.math:retypeset-formula object (eikonal.math:seq #\y #\= 2))
  (check "改公式表达式：对象身份不变、文档形式更新"
         (and (equal '(list y = 2) (eikonal.math:formula-expression object))
              ;; MC1：页面形式从 quoted list 换成构造器调用。
              (let ((form (prin1-to-string
                           (eikonal.editor.api:document-form (list object)))))
                ;; 方言 2026-12-04：变量写字符，不再有 (VAR "y")。
                (and (search "#\\y" form)
                     (search "#\\=" form))))
         (eikonal.editor.api:document-form (list object))))

(let* ((object (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "x") #\= 1)))
       (buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.editor.api:insert-document buffer (list "x " object))
  (check "光标处公式能被找到"
         (eq object (eikonal.math:formula-at-point buffer))))

(let ((too-few (handler-case
                   (progn (eikonal.math::math-noads '(frac a)) nil)
                 (error (condition) (princ-to-string condition)))))
  (check "quoted-list form 在排版前被拒绝（不再有测试专用读取）"
         (and too-few
              (search "只接受语义节点" too-few)
              (search "(FRAC A)" (string-upcase too-few)))
         too-few))
(check "matrix 的非 row 参数在排版前报路径"
       (handler-case
           (progn (eikonal.math:matrix (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))) nil)
         (error (condition)
           (search "row" (princ-to-string condition)))))
(check "with 的奇数 plist 在排版前被拒绝"
       (handler-case
           (progn (eikonal.math:with '(:color) #\x) nil)
         (error () t)))
(check "text 的非字符串参数在排版前被拒绝"
       (handler-case
           (progn (eikonal.math:text 3) nil)
         (error () t)))

(check "多给参数也会被拒绝，不会静默丢弃"
       (handler-case
           (progn (eikonal.math::math-noads '(sqrt a b c)) nil)
         (error () t)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)

;; T9a v6 盒协议：公式 TeX 盒 -> eikonal.typesetting:box。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:seq (eikonal.math:var "x") #\= 1) :style :inline))
       (box (eikonal.math:formula-typeset-box formula)))
  (check "公式能转成 v6 typeset 盒"
         (and (typep box 'eikonal.typesetting:box)
              (plusp (eikonal.typesetting:box-width box))
              (plusp (eikonal.typesetting:box-height box))))
  (check "v6 盒 depth 与公式 depth 一致"
         (= (eikonal.typesetting:box-depth box)
            (nth-value 2 (eikonal.math:formula-size formula)))))
