;;; 审计 12：公式的**形式表**（用户能写出来的每一种写法）与盒的几何不变量。
;;;
;;;   sbcl --non-interactive --load check-math-forms.lisp
;;;
;;; check-math-objects.lisp 盯的是「对象 API 与符号表」；这一份盯
;;; code/builtin-packages/math/math-objects.lisp 文件头那张形式表，以及几条几何不变量：
;;;   * 每一种形式都排得出（宽与 asc 为正），FORMULA-EXPRESSION 拿得回原式；
;;;   * 上下标/关系/横线的几何差别（^ 抬 asc、_ 加 desc、关系号带间距）；
;;;   * 嵌套只会更高或更宽（分数套分数、根号套分数、上标套根号……）；
;;;   * **墨迹不越出盒**（宽与高都不越界）—— 最能抓住度量/排版 bug 的一条；
;;;   * 度量是纯函数（同一式子量两次给同样的数）、:scale 线性放大；
;;;   * 已知缺口：(accent …) 文件头写着支持，FORM-NOADS 里没有这个分支。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defparameter *formula-scale* 2/65536)          ; 2px/pt

(defun formula (expression &key ink (scale *formula-scale*))
  (eikonal.math:make-math-formula expression :scale scale :ink ink))

(defun size (expression)
  "公式的 (width ascent descent)，单位像素。"
  (multiple-value-list (eikonal.math:formula-size (formula expression))))

(defun width (expression) (first (size expression)))
(defun ascent (expression) (second (size expression)))
(defun descent (expression) (third (size expression)))
(defun height (expression) (+ (ascent expression) (descent expression)))

(defun fmt (expression)
  "把盒子量出来打成一串，写进 detail 里看。"
  (format nil "~s -> ~s" expression (size expression)))

;;; 一个够复杂的式子：五种形式套在一起，拿来测纯函数性与 :scale 线性。
(defparameter *quadratic*
  '(= x (frac (+ (- b) (sqrt (- (^ b 2) (list 4 a c)))) (list 2 a))))

;;; ---------------------------------------------------------------------------
;;; 墨迹：把公式画在离屏画布上，量暗像素的外接矩形
;;; ---------------------------------------------------------------------------

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun ink-rect (image)
  "(left right top bottom count)：暗像素的外接矩形；一点墨迹都没有时 NIL。"
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (left nil) (right nil) (top nil) (bottom nil) (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (dark-p (aref array y x))
          (incf count)
          (setf left (if left (min left x) x)
                right (if right (max right x) x)
                top (if top (min top y) y)
                bottom (if bottom (max bottom y) y)))))
    (when (plusp count) (list left right top bottom count))))

(defparameter *canvas-width* 700)
(defparameter *canvas-height* 500)
(defparameter *origin-x* 40)
(defparameter *baseline* 250)
(defparameter *ink-tolerance* 2
  "盒与墨迹允许的出入（像素）。TeX 的盒高/深是涵盖墨迹的，但个别字形的墨迹会
探出报告值一两个像素，所以不钉死到 0。")

(defun draw-and-measure-ink (expression)
  "把 EXPRESSION 画在离屏画布上（盒左端在 *ORIGIN-X*、基线在 *BASELINE*），
返回墨迹外接矩形 (left right top bottom count)。"
  (let ((object (formula expression)))
    (multiple-value-bind (w asc desc) (eikonal.math:formula-size object)
      (declare (ignore w desc))
      (ink-rect
       (eikonal.clim.raster-image:with-output-to-rgba-pattern
           (canvas :width *canvas-width* :height *canvas-height*)
         (eikonal.editor.base:draw-inline-object object canvas *origin-x* *baseline* asc))))))

(defun check-ink-inside-box (label expression &key (tolerance *ink-tolerance*))
  "画出来，断言墨迹落在盒内（容差 TOLERANCE，默认 *INK-TOLERANCE*）。
**先断言盒自己落在画布内** —— 否则墨迹是被裁掉的，这条就白测了。
括号那几条传 1：它们画的要是 CM 自己的轮廓，墨迹就真的等于盒，而借来的字形做不到。"
  (let ((object (formula expression)))
    (multiple-value-bind (w asc desc) (eikonal.math:formula-size object)
      (let ((box-left *origin-x*)
            (box-right (+ *origin-x* w))
            (box-top (- *baseline* asc))
            (box-bottom (+ *baseline* desc)))
        (if (or (< box-top 0)
                (> box-bottom *canvas-height*)
                (> box-right *canvas-width*))
            (check (format nil "墨迹不越出盒：~a" label) nil
                   (format nil "盒子本身超出画布（会被裁掉，这条测不了）：~s" (size expression)))
            (let ((ink (draw-and-measure-ink expression)))
              (if (null ink)
                  (check (format nil "墨迹不越出盒：~a" label) nil "一点墨迹都没有")
                  (destructuring-bind (left right top bottom count) ink
                    (check (format nil "墨迹不越出盒：~a" label)
                           (and (>= left (- box-left tolerance))
                                (<= right (+ box-right tolerance))
                                (>= top (- box-top tolerance))
                                (<= bottom (+ box-bottom tolerance)))
                           (format nil "盒 x ~a..~a y ~a..~a；墨迹 x ~a..~a y ~a..~a（~a 个像素）"
                                   box-left box-right box-top box-bottom
                                   left right top bottom count))))))))))

;;; ---------------------------------------------------------------------------
;;; 1. 形式表：每一种写法都排得出
;;; ---------------------------------------------------------------------------

(defparameter *forms*
  '(("数字 42"                       42)
    ("小数 3.5"                     3.5)
    ("比例 1/2（Lisp 的比例就是分数）" 1/2)
    ("字符串 \"if\"（直立文本）"      "if")
    ("表里的名字 alpha"             alpha)
    ("单个字母 x（斜体变量）"        x)
    ("关键字 :X（大写字母）"         :X)
    ("加法 (+ a b)"                 (+ a b))
    ("减法 (- a b)"                 (- a b))
    ("一元负号 (- b)"               (- b))
    ("乘法 (* a b)"                 (* a b))
    ("除号 (/ a b)"                 (/ a b))
    ("分数 (frac a b)"              (frac a b))
    ("关系 (= a b)"                 (= a b))
    ("关系 (< a b)"                 (< a b))
    ("关系 (> a b)"                 (> a b))
    ("关系 (<= a b)"                (<= a b))
    ("关系 (>= a b)"                (>= a b))
    ("关系 (neq a b)"               (neq a b))
    ("关系 (!= a b)（ASCII 拼法）"  (!= a b))
    ("属于 (in a b)"                (in a b))
    ("上标 (^ a b)"                 (^ a b))
    ("上标 (sup a b)"               (sup a b))
    ("下标 (_ a b)"                 (_ a b))
    ("下标 (sub a b)"               (sub a b))
    ("根号 (sqrt x)"                (sqrt x))
    ("n 次根 (sqrt x 3)"            (sqrt x 3))
    ("二项式系数 (binom a b)"       (binom a b))
    ("上横 (over x)"                (over x))
    ("下横 (under x)"               (under x))
    ("重音 (accent hat x)"          (accent hat x))
    ("重音 (accent bar x)"          (accent bar x))
    ("重音 (accent vec x)"          (accent vec x))
    ("括号 (delim |(| (frac 1 2) |)|)" (delim |(| (frac 1 2) |)|))
    ("大运算符 (big sum i n (frac 1 (^ n 2)))"
     (big sum i n (frac 1 (^ n 2))))
    ("矩阵 (matrix (row a b) (row c d))" (matrix (row a b) (row c d)))
    ("函数 (sin x)"                 (sin x))
    ("函数无限号 (sin)"             (sin))
    ("带上下限的函数 (lim (to x 0) (frac (sin x) x))"
     (lim (to x 0) (frac (sin x) x)))
    ("二元函数 (div a b)"           (div a b))
    ("序列 (list a b)"              (list a b))
    ("名字当形式 (subset A B)"      (subset A B))
    ("别名当形式 (to x 0)"          (to x 0))
    ("文本 (text \"if\")"          (text "if"))
    ("直立 (upright \"d\")"        (upright "d"))
    ("自定义算子 (operator \"argmax\" x)" (operator "argmax" x))
    ("带上下限算子 (operator-limits ...)"
     (operator-limits "argmax" (to x 0) nil (frac 1 2)))
    ("围栏 (fence :paren ...)"      (fence :paren (frac 1 2)))
    ("花括号矩阵 (fence :brace ...)"
     (fence :brace (matrix (row 1 2) (row 3 4))))
    ))

(dolist (entry *forms*)
  (destructuring-bind (label expression) entry
    (handler-case
        (let* ((object (formula expression))
               (sizes (multiple-value-list (eikonal.math:formula-size object))))
          (check (format nil "形式 ~a：排得出（宽与 asc 为正），式子拿得回来" label)
                 (and (plusp (first sizes))
                      (plusp (second sizes))
                      (equal (eikonal.math:formula-expression object) expression))
                 (fmt expression)))
      (error (c)
        (check (format nil "形式 ~a：排得出" label) nil
               (format nil "报错：~a" c))))))

;;; ---------------------------------------------------------------------------
;;; 2. 几何差别：上下标、关系号的间距、横线
;;; ---------------------------------------------------------------------------

(check "上标抬 asc：(^ x 2) 的 asc > x 的 asc"
       (> (ascent '(^ x 2)) (ascent 'x))
       (format nil "~a > ~a" (ascent '(^ x 2)) (ascent 'x)))
(check "下标加 desc：(_ x 2) 的 desc > x 的 desc"
       (> (descent '(_ x 2)) (descent 'x))
       (format nil "~a > ~a" (descent '(_ x 2)) (descent 'x)))
(check "同义词 (sup a b) 与 (^ a b) 逐位相同"
       (equal (size '(sup a b)) (size '(^ a b)))
       (format nil "~s vs ~s" (size '(sup a b)) (size '(^ a b))))
(check "同义词 (sub a b) 与 (_ a b) 逐位相同"
       (equal (size '(sub a b)) (size '(_ a b)))
       (format nil "~s vs ~s" (size '(sub a b)) (size '(_ a b))))
(check "同义词 (/ a b) 与 (frac a b) 逐位相同"
       (equal (size '(/ a b)) (size '(frac a b)))
       (format nil "~s vs ~s" (size '(/ a b)) (size '(frac a b))))
(check "乘法 (* a b) 比两个字母并排 (list a b) 宽（Bin 的间距）"
       (> (width '(* a b)) (width '(list a b)))
       (format nil "~a > ~a" (width '(* a b)) (width '(list a b))))
;;; 关系号：间距不来自「写成形式」这件事，而来自符号自己在表里的**类别**（`=` 是 Rel），
;;; 而 `(list a = b)` 中间那个符号也是同一个类别 —— 两种写法走同一条路，逐位相同。
;;; `<=` / `>=` / `!=` 这三条**曾经不是**：TeXmacs 的表里只有规范名 leq/geq/neq，
;;; 键盘上打出来的 ASCII 拼法既不在表里、也没有 Unicode 退化，于是单独写会退化成
;;; 直立文本（`(list a <= b)` 量成 "<=" 两个字）。修法是给 NOADS.LISP 加一张
;;; `*ASCII-NAME-ALIASES*` 把三种拼法映到规范名（`<=` → leq），所以现在也逐位相同。
(defparameter *relations*
  '(("="   (= a b)   (list a = b))
    ("<"   (< a b)   (list a < b))
    (">"   (> a b)   (list a > b))
    ("<="  (<= a b)  (list a <= b))
    (">="  (>= a b)  (list a >= b))
    ("neq" (neq a b) (list a neq b))
    ("!="  (!= a b)  (list a != b))
    ("in"  (in a b)  (list a in b))))

(check "关系号：写成形式与并排写法逐位相同（间距由符号类别决定，不随写法变）"
       (loop for (name relation juxtaposed) in *relations*
             always (equal (size relation) (size juxtaposed)))
       (format nil "~{~a=~a/~a ~}"
               (loop for (name relation juxtaposed) in *relations*
                     collect name collect (width relation) collect (width juxtaposed))))
;;; **间距**这件事要这么测：同一字形当**普通文本**写（ord 类别、零间距）时更窄。
;;; 只跟「两个字母并排」比是不够的 —— 字形本身宽就混过去了。`neq` 就是这么漏掉的：
;;; 它只走 Unicode 退化那条路，而那条路一度把类别写成 :ord，于是 `a≠b` 两侧没有间距
;;; （b 紧贴着 ≠，用户看窗口时发现的），可「比两个字母宽」照样成立。
;;; 主表里的 = < > 当文本写也会拿到 Rel（plain.tex 的 \mathcode 如此），所以只有
;;; **兜底**关系号能被这条区分出来。
(check "`neq`/`!=` 的类别是 Rel：比同一字形当 ord 文本写更宽"
       (and (> (width '(neq a b)) (width (list 'list 'a "≠" 'b)))
            (> (width '(!= a b)) (width (list 'list 'a "≠" 'b))))
       (format nil "(neq a b) ~a vs (list a \"≠\" b) ~a"
               (width '(neq a b)) (width (list 'list 'a "≠" 'b))))

(check "关系号两侧真的有间距：比「两个字母并排」宽"
       (loop for (name relation nil) in *relations*
             always (> (width relation) (width '(list a b))))
       (format nil "~{~a=~a ~}（两个字母并排是 ~a）"
               (loop for (name relation nil) in *relations*
                     collect name collect (width relation))
               (width '(list a b))))
;;; 关系号**两侧的间隙**要对称。度量是借来的那些符号（`≠` 只走 Unicode 退化表）原先
;;; 布局按借来的宽度、画的是显示字体自己的字形，两者不一致时墨迹就偏向一边 —— 用户
;;; 看到的是「不等号离 a、b 的距离不一样」：11px / 7px。修法是在 DRAW-CHAR 里把这种
;;; 字形按实测字宽居中（只对码位 >= #x80 且**不是**缩放进盒的那些），现在是 10 / 8，
;;; 与 CM 自己的 `≤`（10 / 12）同一水平。阈值 2px：CM 字形自身的边距就不完全对称，
;;; TeX 排出来也如此，钉 0 会假红。
(defun ink-columns (image)
  "有墨迹的列区间列表 ((x1 x2) …)。"
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (runs '()) (start nil))
    (dotimes (x width)
      (let ((ink (loop for y from 0 below height thereis (dark-p (aref array y x)))))
        (cond (ink (unless start (setf start x)))
              (start (push (list start (1- x)) runs) (setf start nil)))))
    (when start (push (list start (1- width)) runs))
    (nreverse runs)))

(defun side-gaps (expression)
  "（左间隙 右间隙）：最后三个墨迹块之间的两个空隙，列数。"
  (let* ((runs (ink-columns (draw-image expression)))
         (gaps (loop for (run1 run2) on runs while run2
                     collect (- (first run2) (second run1) 1))))
    (last gaps 2)))

;;; （这条检查放在 §4.5 后面：它要用那边的 DRAW-IMAGE。）
(check "ASCII 拼法走的是规范名：`<=`/`>=`/`!=` 与 `leq`/`geq`/`neq` 逐位相同"
       (and (equal (size '(<= a b)) (size '(list a leq b)))
            (equal (size '(>= a b)) (size '(list a geq b)))
            (equal (size '(!= a b)) (size '(list a neq b))))
       (format nil "(<= a b) ~s vs (list a leq b) ~s"
               (size '(<= a b)) (size '(list a leq b))))
(check "根号把 asc 抬起来（横杠在上面）：(sqrt x) 的 asc > x 的 asc"
       (> (ascent '(sqrt x)) (ascent 'x))
       (format nil "~a > ~a" (ascent '(sqrt x)) (ascent 'x)))
(check "n 次根比平方根宽（指数占地方）：(sqrt x 3) 比 (sqrt x) 宽"
       (> (width '(sqrt x 3)) (width '(sqrt x)))
       (format nil "~a > ~a" (width '(sqrt x 3)) (width '(sqrt x))))
(check "二项式系数是摞起来的：(binom a b) 比 (list a b) 高"
       (> (height '(binom a b)) (height '(list a b)))
       (format nil "~a > ~a" (height '(binom a b)) (height '(list a b))))
;;; 大运算符的上下限**叠在算子上下**，不是排到右边。`(big sum i n B)` 的 n 是上限
;;; （叠在上面）；把它写进 body（`(big sum i nil n B)`）才是"排到右边"的行为。两条
;;; 断言把这两种分得开：叠在上会**抬高 asc 且不加宽**，排到右边会**加宽**。用户报
;;; 的"n 不在 sum 上面"其实是 demo 把上限写漏了（`(big sum i 1 n B)` 里 1 是上限、
;;; n 掉进了 body），引擎的叠放一直是对的。
(check "大运算符的上限叠在上面：`(big sum i n B)` 的 asc 比把 n 放进 body 更高"
       (> (ascent '(big sum i n (frac 1 (^ 2 i))))
          (ascent '(big sum i nil n (frac 1 (^ 2 i)))))
       (format nil "叠在上 ~a > 排到右边 ~a"
               (ascent '(big sum i n (frac 1 (^ 2 i))))
               (ascent '(big sum i nil n (frac 1 (^ 2 i))))))
(check "大运算符的上限叠在上面：叠放**不加宽**（排到右边会加宽）"
       (< (width '(big sum i n (frac 1 (^ 2 i))))
          (width '(big sum i nil n (frac 1 (^ 2 i)))))
       (format nil "叠在上 ~a < 排到右边 ~a"
               (width '(big sum i n (frac 1 (^ 2 i))))
               (width '(big sum i nil n (frac 1 (^ 2 i))))))
;;; 大运算符在 display style 会沿 cmex10 的 NEXTLARGER 链换成**另一档槽位**（\sum
;;; 80→88、\bigcup 83→91），盒子里带的就是那一档。这些槽位不在符号表里，修之前它们
;;; 退到排版引擎那张预览表：cup(91) 画成积分、cap(92) 画成求和，而表里没有的
;;; （\oint 73、\odot 75、\oplus 77、\otimes 79、\coprod 97）按码位当 ASCII 画，
;;; 出来是 'I' 'K' 'M' 'O' 'a'。现在整条链都答基座的字形。
(check "大运算符的显示器变体与它的基座同一个字形，而且不是 ASCII"
       (let ((cmex (aref (eikonal.math::cm-fonts) 3)))
         (loop for (name class family code limits multiplicity)
                 in eikonal.math::*big-operators*
               always (let ((base (eikonal.math::glyph-unicode cmex code)))
                        (and (integerp base) (>= base #x80)
                             (loop for slot in (eikonal.math::cmex-larger-chain code)
                                   always (= (eikonal.math::glyph-unicode cmex slot)
                                             base))))))
       (let ((cmex (aref (eikonal.math::cm-fonts) 3)))
         (format nil "cup 91=~s cap 92=~s coprod 97=~s oplus 77=~s otimes 79=~s oint 73=~s"
                 (eikonal.math::glyph-unicode cmex 91)
                 (eikonal.math::glyph-unicode cmex 92)
                 (eikonal.math::glyph-unicode cmex 97)
                 (eikonal.math::glyph-unicode cmex 77)
                 (eikonal.math::glyph-unicode cmex 79)
                 (eikonal.math::glyph-unicode cmex 73))))
(check "上横 (over x) 抬高 asc"
       (> (ascent '(over x)) (ascent 'x))
       (format nil "~a > ~a" (ascent '(over x)) (ascent 'x)))
(check "下横 (under x) 加深 desc"
       (> (descent '(under x)) (descent 'x))
       (format nil "~a > ~a" (descent '(under x)) (descent 'x)))
;;; 重音：字形搁在核的上方，**不加宽**（引擎自己的重音测试的注释就是这么写的），
;;; 但 asc 会变大。容差 1px 是给亚像素取整留的。
(check "重音抬高 asc 但不加宽：(accent hat x) 与 x 同宽、更高"
       (and (> (ascent '(accent hat x)) (ascent 'x))
            (<= (abs (- (width '(accent hat x)) (width 'x))) 1))
       (format nil "(accent hat x) ~s vs x ~s" (size '(accent hat x)) (size 'x)))
(check "十种重音都排得出，且都比裸字母高"
       (loop for name in '(hat check breve acute grave tilde bar dot ddot vec)
             always (let ((sizes (ignore-errors (size (list 'accent name 'x)))))
                      (and sizes (> (second sizes) (ascent 'x)))))
       (format nil "~{~a=~a ~}"
               (loop for name in '(hat check breve acute grave tilde bar dot ddot vec)
                     collect name
                     collect (second (ignore-errors (size (list 'accent name 'x)))))))
(check "重音套在分数上（核是 sub-mlist 而不是单个字符）也排得出且更高"
       (> (ascent '(accent hat (frac a b))) (ascent '(frac a b)))
       (format nil "(accent hat (frac a b)) ~s" (size '(accent hat (frac a b)))))
(check "大运算符的上下限在上下（display 风格）：(big sum i n) 比 sum 高"
       (> (height '(big sum i n)) (height 'sum))
       (format nil "~a > ~a" (height '(big sum i n)) (height 'sum)))

;;; ---------------------------------------------------------------------------
;;; 3. 嵌套：只会更高或更宽
;;; ---------------------------------------------------------------------------

(check "分数套分数更高：(frac (frac a b) c) 比 (frac a b) 高"
       (> (height '(frac (frac a b) c)) (height '(frac a b)))
       (format nil "~a > ~a" (height '(frac (frac a b) c)) (height '(frac a b))))
(check "根号套分数更高：(sqrt (frac a b)) 比 (sqrt x) 高"
       (> (height '(sqrt (frac a b))) (height '(sqrt x)))
       (format nil "~a > ~a" (height '(sqrt (frac a b))) (height '(sqrt x))))
(check "上标套根号：asc 比单独的根号更高"
       (> (ascent '(^ (sqrt x) 2)) (ascent '(sqrt x)))
       (format nil "~a > ~a" (ascent '(^ (sqrt x) 2)) (ascent '(sqrt x))))
(check "下标套分数：desc 比逗号还深"
       (> (descent '(_ x (frac a b))) (descent '(_ x 2)))
       (format nil "~a > ~a" (descent '(_ x (frac a b))) (descent '(_ x 2))))
(check "矩阵里放分数会更高"
       (> (height '(matrix (row (frac a b) c) (row d e)))
          (height '(matrix (row a b) (row c d))))
       (format nil "~a > ~a"
               (height '(matrix (row (frac a b) c) (row d e)))
               (height '(matrix (row a b) (row c d)))))
(check "大运算符后面接 body：更宽"
       (> (width '(big sum i n (frac 1 (^ n 2)))) (width '(big sum i n)))
       (format nil "~a > ~a" (width '(big sum i n (frac 1 (^ n 2)))) (width '(big sum i n))))
(check "括号包住矩阵更宽：(delim |(| (matrix …) |)|) 比矩阵本体宽"
       (> (width '(delim |(| (matrix (row a b) (row c d)) |)|))
          (width '(matrix (row a b) (row c d))))
       (format nil "~a > ~a"
               (width '(delim |(| (matrix (row a b) (row c d)) |)|))
               (width '(matrix (row a b) (row c d)))))

;;; ---------------------------------------------------------------------------
;;; 4. 墨迹不越出盒（宽与高都不越界）
;;; ---------------------------------------------------------------------------

(check-ink-inside-box "字母 x" 'x)
(check-ink-inside-box "上标 (^ x 2)" '(^ x 2))
(check-ink-inside-box "下标 (_ x 2)" '(_ x 2))
(check-ink-inside-box "分数 (frac a b)" '(frac a b))
(check-ink-inside-box "根号 (sqrt x)" '(sqrt x))
(check-ink-inside-box "n 次根 (sqrt x 3)" '(sqrt x 3))
(check-ink-inside-box "二项式系数 (binom a b)" '(binom a b))
(check-ink-inside-box "上横 (over x)" '(over x))
(check-ink-inside-box "下横 (under x)" '(under x))
(check-ink-inside-box "重音 (accent hat x)" '(accent hat x))
(check-ink-inside-box "重音在分数上 (accent vec (frac a b))" '(accent vec (frac a b)))
(check-ink-inside-box "大运算符 (big sum i (^ n 2))" '(big sum i (^ n 2)))
(check-ink-inside-box "矩阵 (matrix (row a b) (row c d))" '(matrix (row a b) (row c d)))
(check-ink-inside-box "括号里的分数 (delim |(| (frac 1 2) |)|)" '(delim |(| (frac 1 2) |)|))
(check-ink-inside-box "关系式 (= x (frac a b))" '(= x (frac a b)))
(check-ink-inside-box "深嵌套 (frac (sqrt (^ x 2)) (binom a b))"
                      '(frac (sqrt (^ x 2)) (binom a b)))
(check-ink-inside-box "函数 (sin x)" '(sin x))
(check-ink-inside-box "序列 (list a (+ b c))" '(list a (+ b c)))

;;; ---------------------------------------------------------------------------
;;; 4.5 重音的**记号**本身：不是空框（.notdef）
;;; ---------------------------------------------------------------------------
;;;
;;; 起因：第一版把 cmr 的 18..23 这些重音槽位**按码位当字符**去画，而 18..23 是 ASCII
;;; 控制符 —— 五个重音在屏幕上全是**空框**（.notdef），92/95 还画成了 `\` 与 `_`。
;;; 而第 2 节与第 4 节的断言**全过**：空框也有度量、也不越出盒。所以在屏幕上看一眼
;;; 才发现（抓图肉眼比对）。
;;;
;;; 这条是能抓住它的：把「裸字母」与「带重音的字母」各画一次，取**高于裸字母墨迹顶边**
;;; 那部分墨迹 —— 真重音是一小撇/一小点（比字母窄），.notdef 空框是一个约 1em 宽的方框。
(defun draw-image (expression)
  (let ((object (formula expression)))
    (multiple-value-bind (w asc desc) (eikonal.math:formula-size object)
      (declare (ignore w desc))
      (eikonal.clim.raster-image:with-output-to-rgba-pattern
          (canvas :width *canvas-width* :height *canvas-height*)
        (eikonal.editor.base:draw-inline-object object canvas *origin-x* *baseline* asc)))))

(defun ink-above (image y-limit)
  "(left right count)：Y-LIMIT 之上（y < Y-LIMIT）的暗像素外接范围；没有就是 NIL。"
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (left nil) (right nil) (count 0))
    (dotimes (y (min y-limit *canvas-height*))
      (dotimes (x width)
        (when (dark-p (aref array y x))
          (incf count)
          (setf left (if left (min left x) x)
                right (if right (max right x) x)))))
    (when (plusp count) (list left right count))))

(defun check-accent-mark (name &key (width-factor 2))
  "NAME 的记号要浮在字母上方，而且是「一小撇」：墨迹宽度不超过裸字母墨迹宽度的
WIDTH-FACTOR 倍。空框（.notdef）约 1em，是字母的五倍以上，所以 2 或 3 都拦得住它。
VEC 用 3：那是个**箭头**，本来就横跨大概一个字母宽（TeX 的 \\vec 也是这样）。"
  (let* ((plain-ink (ink-rect (draw-image 'x)))
         (plain-top (third plain-ink))            ; (left right top bottom count)
         (plain-width (- (second plain-ink) (first plain-ink)))
         (mark (ink-above (draw-image (list 'accent name 'x)) plain-top)))
    (if (null mark)
        (check (format nil "重音 ~a 的记号画出来了（不是空框）" name) nil
               "字母上方的位置一点墨迹都没有")
        (destructuring-bind (left right count) mark
          (check (format nil "重音 ~a 的记号画出来了，而且是**小记号**不是空框" name)
                 (< (- right left) (* width-factor plain-width))
                 (format nil "记号墨迹 x ~a..~a（~a 个像素，宽 ~a，上限 ~a）；裸字母墨迹宽 ~a"
                         left right count (- right left) (* width-factor plain-width)
                         plain-width))))))

;;; 十个重音的记号都浮在字母上方（VEC 曾经是例外：U+2192 没进 *INK-BOXES* 就没被缩放，
;;; 箭头落在字母高度上 —— 给它补了一对按结果挑的数值之后和别的九个一样浮上去了）。
(dolist (name '(hat check breve acute grave tilde bar dot ddot))
  (check-accent-mark name))
(check-accent-mark 'vec :width-factor 3)

;;; 关系号两侧的间隙对称（用 §4.5 的 DRAW-IMAGE 与上面的 INK-COLUMNS / SIDE-GAPS）。
(check "关系号两侧的间隙对称（`≠` 这类借来度量的字形曾经偏 4px）"
       (loop for expression in '((neq a b) (leq a b) (in a b))
             always (let ((gaps (side-gaps expression)))
                      (and gaps (= (length gaps) 2)
                           (<= (abs (- (first gaps) (second gaps))) 2))))
       (format nil "neq ~s；leq ~s；in ~s"
               (side-gaps '(neq a b)) (side-gaps '(leq a b)) (side-gaps '(in a b))))

;;; ---------------------------------------------------------------------------
;;; 4.6 括号（delim）：名字认得出来、字形画得对、跟着内容长高
;;; ---------------------------------------------------------------------------
;;;
;;; 起因是把语料铺进窗口试的时候：`{x}` 在屏幕上是 `f`，套矩阵的方括号是**空框**
;;; 而且墨迹探出盒外。三处毛病叠在一起，而它们一个也瞒不过「宽高」这类断言 ——
;;; 空框有度量、也在盒内，`f` 更是一撇不少。
;;;
;;;   1. FENCE 拿 (STRING NAME) 去查括号表。Lisp reader 把普通符号的名字**大写**，
;;;      表里却是 TeXmacs 的小写拼法：`(delim lbrace x rbrace)` 查的是 "LBRACE"，
;;;      查不到就按「空括号」处理 —— 两边的括号根本没画。只有 `|(|` 这种竖线引用
;;;      的写法碰巧能用（符号名就是 "("），所以一直没露出来。修法是按 NAME-KEY
;;;      归一化（与符号名同一条规矩：普通符号取小写、关键字取首字母大写）。
;;;   2. 画一个括号要一个 Unicode。cmex 里只有圆括号（0/16/18）在映射表里，别的槽位
;;;      退化成「码位就是字符」：2 是 `[` 而 0..15 全是**控制符**（空框）；cmsy 那边
;;;      98..110 退化成同号的 ASCII 字母（102 是 `f`，98 是 `b`）。两张表都补齐了。
;;;   3. 引擎自己的变体链只有圆括号 0→16→18；别的括号没有 18pt/24pt 那一档，套矩阵
;;;      时停在 12pt（内容 18.9pt）。现在从真 TFM 读 NEXTLARGER/VARCHAR 生成，
;;;      可扩展的竖线也能用「叠小条」搭出来。

(defparameter *fence-table*
  ;; (标签 自然拼法左 自然拼法右 竖线引用左 竖线引用右)。圆括号与方括号没有
  ;; 「自然」拼法 —— 它们的符号名就是字符本身，只能写成 |(|。
  '(("圆括号" |(| |)| |(| |)|)
    ("方括号" |[| |]| |[| |]|)
    ("花括号" lbrace rbrace |lbrace| |rbrace|)
    ("尖括号" langle rangle |langle| |rangle|)
    ("下取整" lfloor rfloor |lfloor| |rfloor|)
    ("上取整" lceil rceil |lceil| |rceil|)
    ("竖线"   vert vert |vert| |vert|)))

(check "每一种括号都画出来了（比裸内容宽），两种拼法都算"
       (loop for (label left right literal-left literal-right) in *fence-table*
             always (and (> (width (list 'delim left 'x right)) (width 'x))
                         (> (width (list 'delim literal-left 'x literal-right))
                            (width 'x))))
       (format nil "~{~a=~a ~}"
               (loop for (label left right) in *fence-table*
                     collect label
                     collect (- (width (list 'delim left 'x right)) (width 'x)))))

(check "括号名字的两种拼法是同一个括号（符号被 reader 大写了也要认得）"
       (loop for (label left right literal-left literal-right) in *fence-table*
             always (equal (size (list 'delim left 'x right))
                           (size (list 'delim literal-left 'x literal-right))))
       (format nil "花括号 lbrace ~s vs |lbrace| ~s"
               (size '(delim lbrace x rbrace))
               (size '(delim |lbrace| x |rbrace|))))

(defun fence-characters (name)
  "括号 NAME 的小号与大号字形画出来是哪些字符（空括号给 NIL）。"
  (let ((delimiter (eikonal.math::fence-delimiter name))
        (fonts (eikonal.math::cm-fonts)))
    (loop for (family code) in
          (list (list (eikonal.typesetting:delim-small-family delimiter)
                      (eikonal.typesetting:delim-small-char delimiter))
                (list (eikonal.typesetting:delim-large-family delimiter)
                      (eikonal.typesetting:delim-large-char delimiter)))
          collect (let ((font (eikonal.typesetting:math-font-for
                               fonts family eikonal.typesetting:text-size)))
                    (and font (code-char (eikonal.math::glyph-unicode font code)))))))

;;; 判据：括号画出来的得是**图形字符**。控制符（< #x20）是空框，字母数字则是
;;; 「码位当字符」退化出来的假货（cmsy 102 → `f`）。真括号是 `[ { ⌊ ⟨ |` 这类标点。
(check "括号的字形都是图形字符：不是空框（控制符），也不是字母数字（cmsy 的 f/b/h）"
       (loop for (label left right) in *fence-table*
             always (loop for character in (append (fence-characters left)
                                                   (fence-characters right))
                          always (and character
                                      (>= (char-code character) #x20)
                                      (not (alphanumericp character)))))
       (format nil "~{~a=~s ~}"
               (loop for (label left right) in *fence-table*
                     append (list label (append (fence-characters left)
                                                (fence-characters right))))))

(defparameter *fenced-content* '(matrix (row a b) (row c d))
  "套括号用的内容：两行矩阵，18.9pt 高，够逼出 18pt 那一档括号。")

(defun box-extent (expression)
  "EXPRESSION 排出来那个盒的（高+深），单位 sp。"
  (let ((box (eikonal.math::math-formula-box expression)))
    (+ (eikonal.typesetting:n-height box) (eikonal.typesetting:n-depth box))))

(defun delimiter-extent (left content right)
  "左边那个括号子盒的（高+深），单位 sp；盒结构不是预期的样子就给 NIL。"
  (let* ((box (eikonal.math::math-formula-box (list 'delim left content right)))
         (child (and (eq (eikonal.typesetting:n-type box) :hlist)
                     (eikonal.typesetting:n-list box))))
    (when (and child
               (member (eikonal.typesetting:n-type child) '(:hlist :vlist)))
      (+ (eikonal.typesetting:n-height child)
         (eikonal.typesetting:n-depth child)))))

(check "括号跟着内容长高：套两行矩阵时包住内容的 9 成以上"
       (loop for (label left right) in *fence-table*
             always (let ((delimiter (delimiter-extent left *fenced-content* right))
                          (content (box-extent *fenced-content*)))
                      (and delimiter (>= delimiter (round (* 9 content) 10)))))
       (format nil "~{~a=~,1fpt/~,1fpt ~}"
               (loop for (label left right) in *fence-table*
                     append (list label
                                  (/ (or (delimiter-extent left *fenced-content* right) 0)
                                     65536.0)
                                  (/ (box-extent *fenced-content*) 65536.0)))))

(check "括号套矩阵比套一个字母高（真的沿变体链长上去了，不是只有圆括号）"
       (loop for (label left right) in *fence-table*
             always (> (or (delimiter-extent left *fenced-content* right) 0)
                       (or (delimiter-extent left 'x right) 0)))
       (format nil "~{~a: ~a->~a ~}"
               (loop for (label left right) in *fence-table*
                     append (list label
                                  (delimiter-extent left 'x right)
                                  (delimiter-extent left *fenced-content* right)))))

;;; 长大的括号**画的是 CM 自己的轮廓**，不是拿文字字体的字形缩放（第 4 条毛病）：
;;; 上面那几条只测「墨迹不越出盒」（容差 2px），而缩放出来的花括号正好探出 2.7px
;;; —— 换成真轮廓之后宽度才真的等于盒宽（CM 的 24pt 花括号只有 7.5pt 宽，文字字体
;;; 的同高花括号是 23px 的**前进宽度**）。这几条把它钉住。
(defun cm-font (family)
  (eikonal.typesetting:math-font-for (eikonal.math::cm-fonts) family
                                     eikonal.typesetting:text-size))

(check "括号的轮廓名只对 cmex 生效（否则 `sin` 里的 i 会被画成方括号）"
       (and (null (eikonal.math::cmex-outline-name (cm-font 0) 105))
            (null (eikonal.math::cmex-outline-name (cm-font 0) 43))
            (null (eikonal.math::cmex-outline-name (cm-font 1) 110))
            (string= (eikonal.math::cmex-outline-name (cm-font 3) 105)
                     "bracketright.v4"))
       (format nil "cmr 105/43 -> ~s/~s；cmmi 110 -> ~s；cmex 105 -> ~s"
               (eikonal.math::cmex-outline-name (cm-font 0) 105)
               (eikonal.math::cmex-outline-name (cm-font 0) 43)
               (eikonal.math::cmex-outline-name (cm-font 1) 110)
               (eikonal.math::cmex-outline-name (cm-font 3) 105)))

(check "轮廓表里的每个名字在轮廓数据里都真的存在"
       (loop for (code . name) in eikonal.math::*cmex-outline-glyph-names*
             always (and (assoc name eikonal.typesetting::*math-glyph-paths*
                                :test #'string=) t))
       (format nil "~a 个槽位" (length eikonal.math::*cmex-outline-glyph-names*)))

;;; 关系箭头 `to` 与重音 `vec` 都是 U+2192：`vec` 要**缩进重音的小盒**（不然会盖在
;;; 字母上），`to` 是关系、按自己的大小画。原先那张墨迹盒表按**码位**索引，重音的缩放
;;; 就把关系箭头一起劫持了 —— 窗口里 `\to` 缩成 5px、看上去根本没画出来（用户报的
;;; "to 没显示"）。现在按 (字体 . 槽位) 分开，下面两条把它钉住。
(check "关系箭头 to 不被重音的缩放劫持（U+2192 既是 vec 也是 to）"
       (and (null (eikonal.math::glyph-ink-box (cm-font 2) 33 #x2192))
            (equal (eikonal.math::glyph-ink-box (cm-font 0) 23 #x2192) '(250 -750)))
       (format nil "cmsy 33 -> ~s；cmr 23 -> ~s"
               (eikonal.math::glyph-ink-box (cm-font 2) 33 #x2192)
               (eikonal.math::glyph-ink-box (cm-font 0) 23 #x2192)))
;;; 行为那一条：把 `(to x 0)` 与没有箭头的 `(list x 0)` 各画一遍，箭头得**真的画出
;;; 东西**。被劫持缩成 5px 时两者几乎一样（都 44 个暗像素），修完是 56。阈值 5px，
;;; 抗锯齿的抖动吃不掉它。
(check "关系箭头 to 真的画出来：`(to x 0)` 的墨迹比 `(list x 0)` 多"
       (let ((with (fifth (draw-and-measure-ink '(to x 0))))
             (without (fifth (draw-and-measure-ink '(list x 0)))))
         (and with without (> with (+ 5 without))))
       (format nil "(to x 0) ~a 像素 vs (list x 0) ~a 像素"
               (fifth (draw-and-measure-ink '(to x 0)))
               (fifth (draw-and-measure-ink '(list x 0)))))

;;; 直接把 24pt 花括号画在一个已知的盒上，量墨迹：它得**正好落在这个盒里**（容差
;;; 1px，比全局的 2px 紧）。缩放文字字形那条路给不出这个结果。
(defun drawn-fence-ink (code)
  "把 cmex 的 CODE 当括号画一遍，返回 (墨迹 盒)：盒是 (左 右 上 下)，单位像素。"
  (let* ((font (cm-font 3))
         (height (eikonal.typesetting:char-height-of font code))
         (depth (eikonal.typesetting:char-depth-of font code))
         (left *origin-x*)
         (top (- *baseline* (* *formula-scale* height)))
         (bottom (+ *baseline* (* *formula-scale* depth)))
         (ink (ink-rect
               (eikonal.clim.raster-image:with-output-to-rgba-pattern
                   (canvas :width *canvas-width* :height *canvas-height*)
                 (eikonal.math::draw-glyph-outline
                  canvas *origin-x* *baseline* font code *formula-scale*)))))
    (values ink (list left (+ left (* *formula-scale* (eikonal.typesetting:char-width-of
                                                      font code)))
                      (round top) (round bottom)))))

;;; 长大的根号同理 —— cmex 112..115 是 12/18/24/30pt 的 surd 设计，把显示字体的
;;; U+221A 缩进 24pt 的盒里笔画会变粗（用户报的"根号比较大的时候比较粗"）。这几条
;;; 在旧行为下会红：不走轮廓就没有墨迹。n-ary 算子（∪ ∩ ⊕ ⊗ ∐ ∮）的画法规格一样：
;;; 它们的 Unicode 在补充区，显示字体没有，第二字体又是 TTF 加载器读不了的 OTF，
;;; 所以也改画 LM 轮廓（基础档与显示器档各一条）。
(dolist (entry '(("24pt 花括号" 26) ("24pt 圆括号" 18) ("24pt 方括号" 20)
                 ("24pt 尖括号" 28) ("24pt 下取整" 22) ("24pt 上取整" 24)
                 ("18pt 花括号" 110) ("30pt 花括号的左括号" 32)
                 ("12pt 根号" 112) ("18pt 根号" 113)
                 ("24pt 根号" 114) ("30pt 根号" 115)
                 ("∪ 12pt" 83) ("∪ 24pt" 91) ("∩ 12pt" 84) ("∩ 24pt" 92)
                 ("⊕ 12pt" 76) ("⊕ 24pt" 77) ("⊗ 12pt" 78) ("⊗ 24pt" 79)
                 ("∐ 12pt" 96) ("∐ 24pt" 97) ("∮ 12pt" 72) ("∮ 24pt" 73)))
  (destructuring-bind (label code) entry
    (multiple-value-bind (ink box) (drawn-fence-ink code)
      (destructuring-bind (left right top bottom) box
        (if (null ink)
            (check (format nil "轮廓字形的墨迹正好落在盒里：~a" label) nil
                   "一点墨迹都没有（没走轮廓那条路）")
            (destructuring-bind (ink-left ink-right ink-top ink-bottom count) ink
              (check (format nil "轮廓字形的墨迹正好落在盒里：~a（容差 1px）" label)
                     (and (>= ink-left (1- left)) (<= ink-right (1+ right))
                          (>= ink-top (1- top)) (<= ink-bottom (1+ bottom)))
                     (format nil "盒 x~a..~a y~a..~a | 墨迹 x~a..~a y~a..~a（~a px）"
                             left right top bottom ink-left ink-right
                             ink-top ink-bottom count))))))))

;;; ⊕/⊗ 是「圆环 + 十字」的**多轮廓**字形（5 条轮廓）。轮廓代码原先把每条轮廓**各画
;;; 一遍再填充**，圆环的外圈一填就是实心圆 —— 用户看到的「大黑圈」。中间那版把整字形
;;; 拼成一个多边形按奇偶规则逐行填，孔是挖对了，但逐行 draw-rectangle* 的边缘是**硬边**
;;; （用户又报「圆圈有点锯齿」）。现在改成对轮廓区域求**对称差**（= 偶奇），交给光栅器
;;; 填充。两条判据：覆盖率证明孔还在（实心圆约 0.78，⊕/⊗ 是 0.36/0.30），部分覆盖像素
;;; 证明边缘有抗锯齿（老的逐行填充实测 0 个，见下一条）。
(defun outline-coverage (code)
  "把 cmex 的 CODE 画一遍，返回墨迹在前述外接矩形里的覆盖率。"
  (multiple-value-bind (ink box) (drawn-fence-ink code)
    (declare (ignore box))
    (if ink
        (destructuring-bind (l r top bottom count) ink
          (/ count (* (- r l -1) (- bottom top -1))))
        0)))

(check "⊕/⊗ 的圆环是空心的（多轮廓一起填充，不是大黑圈）"
       (and (< (outline-coverage 77) 0.6) (< (outline-coverage 79) 0.6))
       (format nil "⊕=~,2f ⊗=~,2f（实心圆约 0.78）"
               (outline-coverage 77) (outline-coverage 79)))

(defun outline-partial-pixels (code)
  "把 cmex 的 CODE 画一遍，返回既非全黑也非底色的像素数 —— 即光栅器抗锯齿留下的
部分覆盖像素。老的逐行 draw-rectangle* 填充一个都没有（边缘是整数行上的硬边）。"
  (let* ((font (cm-font 3))
         (array (climi::pattern-array
                 (eikonal.clim.raster-image:with-output-to-rgba-pattern
                     (canvas :width *canvas-width* :height *canvas-height*)
                   (eikonal.math::draw-glyph-outline
                    canvas *origin-x* *baseline* font code *formula-scale*))))
         (bg (ldb (byte 8 16) (aref array 0 0)))
         (count 0))
    (dotimes (y *canvas-height*)
      (dotimes (x *canvas-width*)
        (let ((g (ldb (byte 8 16) (aref array y x))))
          (when (and (> g 0) (< g bg)) (incf count)))))
    count))

(let ((oplus (outline-partial-pixels 77))
      (otimes (outline-partial-pixels 79)))
  (check "⊕/⊗ 的边缘有抗锯齿（多轮廓走 region 对称差，光栅器填充）"
         (and (plusp oplus) (plusp otimes))
         (format nil "⊕=~a ⊗=~a 个部分覆盖像素（老的逐行填充实测是 0）"
                 oplus otimes)))

;;; 这五条给**容差 1px**：长大括号画的是 CM 自己的轮廓，墨迹就真的落在它的盒里。
;;; 注意它们**不能**区分轮廓与老路 —— 拿文字字体的字形缩放到盒高（再按实测字宽
;;; 居中）也缩得进盒里，差的是**形状**：CM 的 24pt 花括号只有 7.5pt 宽、笔画细，
;;; 而文字字体同高的花括号是 23px 前进宽度的一砣。形状那件事的凭据是渲染对照图
;;; （见 local-progress §8），这里钉的是「轮廓贴合它的盒」。上面那 8 条才在旧行为
;;; 下真的变红（没走轮廓就没墨迹）。
(check-ink-inside-box "花括号里的矩阵 (delim lbrace (matrix …) rbrace)"
                      '(delim lbrace (matrix (row a b) (row c d)) rbrace)
                      :tolerance 1)
(check-ink-inside-box "花括号里的嵌套分数" '(delim lbrace (frac (frac a b) c) rbrace)
                      :tolerance 1)
(check-ink-inside-box "方括号里的两行矩阵" '(delim |[| (matrix (row a b) (row c d)) |]|)
                      :tolerance 1)
(check-ink-inside-box "尖括号里的嵌套分数"
                      '(delim langle (frac (frac a b) c) rangle)
                      :tolerance 1)
(check-ink-inside-box "上取整里的两行矩阵" '(delim lceil (matrix (row a b) (row c d)) rceil)
                      :tolerance 1)
;;; 大根号那一条的整式版本：嵌套分数的根号从轮廓画出来之后，墨迹（含横杠）仍然要
;;; 落在整式盒里。
(check-ink-inside-box "嵌套分数的根号（走轮廓）" '(sqrt (frac (frac a b) c)) :tolerance 1)
;;; n-ary 算子的整式版本：带上限的 \bigcup / \bigoplus 走轮廓之后，算子与上下限的墨迹
;;; 都要落在整式盒里（∮ 的 LM 设计比 CM 盒宽，是横向贴合那条路的用例）。
(check-ink-inside-box "大运算符 \\bigcup 带上限（走轮廓）"
                      '(big cup (= i 1) n (^ A i)) :tolerance 1)
(check-ink-inside-box "大运算符 \\bigoplus 带上限（走轮廓）"
                      '(big oplus (= i 1) n (^ X i)) :tolerance 1)
(check-ink-inside-box "大运算符 \\oint（LM 比 CM 盒宽，横向贴合）"
                      '(big oint 0 1 (frac 1 z)) :tolerance 1)
;;; 竖线和小号花括号不走轮廓（见 §4.6 开头的说明），所以还是 2px 那档。
(check-ink-inside-box "竖线里的嵌套分数" '(delim vert (frac (frac a b) c) vert))
(check-ink-inside-box "花括号（小号变体）里的一个字母" '(delim lbrace x rbrace))

;;; ---------------------------------------------------------------------------
;;; 5. 度量是纯函数、:scale 线性、math 宏与函数等价
;;; ---------------------------------------------------------------------------

(check "同一个式子量两次给同样的数（度量是纯函数，没有全局状态）"
       (equal (size *quadratic*) (size *quadratic*))
       (format nil "~s" (size *quadratic*)))
(check "量过的式子不被改动：量完还能拿回原式"
       (let ((object (formula *quadratic*)))
         (eikonal.math:formula-size object)
         (equal (eikonal.math:formula-expression object) *quadratic*)))
(check ":scale 加倍，宽高都大约加倍"
       (let* ((one (multiple-value-list
                    (eikonal.math:formula-size (formula *quadratic* :scale *formula-scale*))))
              (two (multiple-value-list
                    (eikonal.math:formula-size (formula *quadratic* :scale (* 2 *formula-scale*))))))
         (loop for a in one
               for b in two
               always (< (abs (- b (* 2 a))) (max 2 (* 1/100 (abs b))))))
       (format nil "1x ~s vs 2x ~s"
               (multiple-value-list
                (eikonal.math:formula-size (formula *quadratic* :scale *formula-scale*)))
               (multiple-value-list
                (eikonal.math:formula-size (formula *quadratic* :scale (* 2 *formula-scale*))))))
(check "(math …) 宏与 MAKE-MATH-FORMULA 排出同一个盒"
       (equal (multiple-value-list (eikonal.math:formula-size (eikonal.math:math (= x (frac a b)))))
              (size '(= x (frac a b))))
       (format nil "~s vs ~s"
               (multiple-value-list (eikonal.math:formula-size (eikonal.math:math (= x (frac a b)))))
               (size '(= x (frac a b)))))

;;; ---------------------------------------------------------------------------
;;; 6. 出错路径：名字写错要报错，而不是悄悄排成别的东西
;;; ---------------------------------------------------------------------------
;;;
;;; `(accent NAME x)` 的名字是**白名单**（hat check breve acute grave tilde bar dot
;;; ddot vec）。写错了必须报错 —— 静默退化成一个没有重音的东西会让人以为排对了。
;;; 这一节是这一轮加 `accent` 时一起补上的：原来文件头写着支持、FORM-NOADS 里没有
;;; 这个分支，调用直接报「不是公式形式」；现在名字不对才报错，且错误里把认得的列出来。
(check "(accent) 的名字写错会报错，错误里把认得的名字列出来"
       (handler-case (progn (formula '(accent nosuch x)) nil)
         (error (c) (and (search "not an accent I know" (format nil "~a" c)) t)))
       (format nil "~s"
               (handler-case (formula '(accent nosuch x))
                 (error (c) (format nil "~a" c)))))
(check "(accent) 少了核也报错（不是排出一个没有核的重音）"
       (handler-case (progn (formula '(accent hat)) nil)
         (error () t))
       (format nil "~s"
               (handler-case (formula '(accent hat))
                 (error (c) (format nil "~a" c)))))

;;; ---------------------------------------------------------------------------
;;; 7. n 元运算符与非 ASCII 字母
;;; ---------------------------------------------------------------------------
;;;
;;; 原来 (cup a b c) 只插了一个 ∪（排成 a ∪ b c），(mod a b c) 还把中间那个 b 丢了
;;; （同一个 operator 节点被 TEX:NL 重链）。数 noad 最直接：n 个参数 -> 2n-1 个 noad。
;;; 非 ASCII 字母原来按「字符码当 cmmi 槽位」走（α 是 945），FETCH 找不到度量、
;;; 整个字消失；字面 α 与名字 alpha 必须排出同一个盒。

(defun noad-count (expression)
  (length (eikonal.math::math-noads expression)))

(check "n 元运算符 cup：三个参数有两个 ∪"
       (= (noad-count '(cup a b c)) 5)
       (format nil "~a" (noad-count '(cup a b c))))
(check "n 元运算符 mod：三个参数不丢中间那个"
       (= (noad-count '(mod a b c)) 5)
       (format nil "~a" (noad-count '(mod a b c))))
(check "二元运算符的 noad 数不变"
       (and (= (noad-count '(cup a b)) 3)
            (= (noad-count '(mod a b)) 3))
       (format nil "cup=~a mod=~a" (noad-count '(cup a b)) (noad-count '(mod a b))))
(check "α（字面字符）与 alpha（名字）排出同一个盒子"
       (let ((by-character (width "α"))
             (by-name (width 'alpha)))
         (and (plusp by-character) (= by-character by-name)))
       (format nil "字面 ~s 名字 ~s" (size "α") (size 'alpha)))
(check "混在文本里的非 ASCII 字母也有宽度"
       (plusp (width '(list "hello α" x)))
       (fmt '(list "hello α" x)))

;;; ---------------------------------------------------------------------------
;;; 8. 缺参数 / 畸形结构要报错，不能悄悄排成别的样子
;;; ---------------------------------------------------------------------------
;;;
;;; 缺一个参数就是 NIL，而 NIL **是**符号：原来它会被 NAME-NOADS 排成正体的 "nil"，
;;; (frac x)、(^ a)、(sqrt)、(over) 都看起来像是"排好了"。(big) 的名字、matrix 的行
;;; 与畸形码位名 "#" 也会以别的面貌炸开（前者排成 nil，后两者是原始 type/subseq 错误）。

(check "缺参数的公式报错，而不是排出「NIL」"
       (loop for form in '((frac x) (^ a) (_ a) (sqrt) (over) (under))
             always (handler-case (progn (formula form) nil) (error () t)))
       (format nil "~s"
               (mapcar (lambda (form)
                         (handler-case (progn (formula form) :no-error)
                           (error () :error)))
                       '((frac x) (^ a) (_ a) (sqrt) (over) (under)))))
(check "直接量 NIL 也报错"
       (handler-case (progn (formula nil) nil) (error () t))
       (format nil "~s" (handler-case (formula nil)
                          (error (c) (format nil "~a" c)))))
(check "(big) 少了名字报错"
       (handler-case (progn (formula '(big)) nil) (error () t))
       (format nil "~s" (handler-case (formula '(big))
                          (error (c) (format nil "~a" c)))))
(check "(matrix a) 的行不是 (row ...) 时报错"
       (handler-case (progn (formula '(matrix a)) nil) (error () t))
       (format nil "~s" (handler-case (formula '(matrix a))
                          (error (c) (format nil "~a" c)))))
(check "畸形码位名 \"#\" 不再 SUBSEQ 越界（当普通字符排）"
       (plusp (width (intern "#" :keyword)))
       (fmt (intern "#" :keyword)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 各形式的 (宽 asc desc)：~%~{@@@   ~a~%~}"
        (loop for (label expression) in *forms*
              for sizes = (ignore-errors (size expression))
              collect (format nil "~a —— ~s" label sizes)))
(check "text 是直立文本且排得出"
       (plusp (width '(text "if"))))
(check "upright 字母排得出"
       (plusp (width '(upright "d"))))
(check "围栏比内容宽"
       (> (width '(fence :paren (frac 1 2))) (width '(frac 1 2))))
(check "middle delimiter 可排"
       (plusp (width '(fence :paren (list a (mid :bar) b))))
       (fmt '(fence :paren (list a (mid :bar) b))))
(check "left/right 显式定界符可排"
       (plusp (width '(left :paren (list a (mid :bar) b (right :paren)))))
       (fmt '(left :paren (list a (mid :bar) b (right :paren)))))
(check "neg 叠印可排"
       (plusp (width '(neg (= a b))))
       (fmt '(neg (= a b))))
(check "neg 真的画出墨迹"
       (let ((rect (draw-and-measure-ink '(neg (= a b)))))
         (and rect (plusp (fifth rect)))))
(check "lsub/lsup 左侧脚本可排"
       (and (plusp (width '(lsub i x)))
            (plusp (width '(lsup 2 x)))
            (let ((rect (draw-and-measure-ink '(lsub i x))))
              (and rect (plusp (fifth rect))))))
(check "lprime/rprime 可排"
       (and (plusp (width '(lprime f)))
            (plusp (width '(rprime f)))))
(check "lscripts 双左侧脚本可排"
       (plusp (width '(lscripts i 2 x)))
       (fmt '(lscripts i 2 x)))
(check "boxed 组合可排"
       (let ((rect (draw-and-measure-ink (eikonal.math:boxed 'x))))
         (and (plusp (width (eikonal.math:boxed 'x)))
              rect (plusp (fifth rect)))))
(check "cancel 的斜线真的增加墨迹"
       (let ((plain (draw-and-measure-ink 'x))
             (cancelled (draw-and-measure-ink (eikonal.math:cancel 'x))))
         (and plain cancelled (> (fifth cancelled) (fifth plain)))))
(check "not 对关系做语义否定"
       (and (plusp (width '(not (= a b))))
            (plusp (width '(not (in a b))))
            (plusp (width '(not (<= a b))))))
(check "overbrace/underbrace 可排"
       (and (plusp (width '(overbrace (frac a b))))
            (plusp (width '(underbrace (frac a b))))))
(check "overbrace 真的加了墨迹"
       (let ((plain (draw-and-measure-ink '(frac a b)))
             (braced (draw-and-measure-ink '(overbrace (frac a b)))))
         (and plain braced (> (fifth braced) (fifth plain)))))
(check "局部 math style 可排"
       (plusp (width '(style :text (frac a b)))))
(check "局部颜色可排"
       (plusp (width '(color :red (frac a b)))))
(check "with 属性组合"
       (plusp (width '(with (:color :red :style :text) (frac a b)))))
(check "overline/underline/pmod 函数"
       (and (plusp (width (eikonal.math:overline 'x)))
            (plusp (width (eikonal.math:underline 'x)))
            (plusp (width (eikonal.math:pmod 'n)))))
(check "wide 任意符号名也能拉宽"
       (let ((plain (draw-and-measure-ink '(frac a b)))
             (wide (draw-and-measure-ink '(wide rightarrow (frac a b)))))
         (and plain wide (> (fifth wide) (fifth plain)))))
(check "wide accent 真的画出宽字形"
       (let ((plain (draw-and-measure-ink '(frac a b)))
             (wide (draw-and-measure-ink '(wide hat (frac a b)))))
         (and plain wide (> (fifth wide) (fifth plain)))))
(check "wide brace 走 overbrace"
       (and (plusp (width '(wide brace (frac a b))))
            (plusp (width '(wide underbrace (frac a b))))
            (plusp (width '(wide hat (frac a b))))
            (plusp (width '(wide bar x)))
            (plusp (width '(wide* tilde x)))))
(check "空白有正宽度"
       (plusp (width '(spacing :thin))))
(check "自定义算子排得出"
       (plusp (width '(operator "argmax" x))))
(check "带上下限算子排得出"
       (plusp (width '(operator-limits "argmax" (to x 0) nil (frac 1 2)))))
(check "未知围栏报错"
       (handler-case (progn (formula '(fence :unknown x)) nil)
         (error () t)))
(check "构造函数可以直接拼公式"
       (plusp (width (eikonal.math:fence
                      :paren
                      (list 'frac (eikonal.math:text "d")
                            (eikonal.math:text "x"))))))
(check "above/below 叠放排得出"
       (and (plusp (width '(above (text "top") x)))
            (plusp (width '(below (text "bottom") x)))))
(check "overset/underset/stackrel 构造函数"
       (and (plusp (width (eikonal.math:overset
                           (eikonal.math:text "def") '=)))
            (plusp (width (eikonal.math:underset
                           (eikonal.math:text "x") '=)))
            (plusp (width (eikonal.math:stackrel
                           (eikonal.math:text "!" ) '=)))))
(check "pmatrix/bmatrix/vmatrix/bmatrix* 构造函数"
       (and (plusp (width (eikonal.math:pmatrix '(row a b) '(row c d))))
            (plusp (width (eikonal.math:bmatrix '(row a b) '(row c d))))
            (plusp (width (eikonal.math:vmatrix '(row a b) '(row c d))))
            (plusp (width (eikonal.math:bmatrix* '(row a b) '(row c d))))))
(check "矩阵构造函数用对分隔符"
       (equal (mapcar #'second
                      (list (eikonal.math:pmatrix '(row a b))
                            (eikonal.math:bmatrix '(row a b))
                            (eikonal.math:vmatrix '(row a b))
                            (eikonal.math:bmatrix* '(row a b))))
              '(:paren :bracket :bar :brace)))
(check "array/cases/aligned 排得出"
       (and (plusp (width '(array (:left :right) (row a b) (row c d))))
            (plusp (width (eikonal.math:cases
                           '(row x (> x 0))
                           '(row (- x) (<= x 0)))))
            (plusp (width (eikonal.math:aligned
                           '(row (= a b) (+ c d))
                           '(row (= e f) (+ g h)))))))
(check "grid 构造函数返回对齐矩阵"
       (plusp (width (eikonal.math:grid '(:left :right)
                                       '(row a b)
                                       '(row c d)))))
(check "inline/display style 可分别构造"
       (let ((display (eikonal.math:make-math-formula
                       '(big sum 1 n x) :style :display))
             (inline (eikonal.math:make-math-formula
                      '(big sum 1 n x) :style :inline)))
         (and (eq (eikonal.math:formula-style display) :display)
              (eq (eikonal.math:formula-style inline) :inline)
              (not (equal (multiple-value-list
                           (eikonal.math:formula-size display))
                          (multiple-value-list
                           (eikonal.math:formula-size inline)))))))
(check "text/operator 构造函数返回数据形式"
       (and (equal (eikonal.math:text "if")
                   (list 'eikonal.math:text "if"))
            (equal (eikonal.math:operator "argmax" 'x)
                   (list 'eikonal.math:operator "argmax" 'x))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
