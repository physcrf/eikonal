;;; demo-formulas.lisp — 把公式扩展现在画得出的东西铺进缓冲区，用眼睛看效果。
;;;
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh demo-formulas.lisp
;;;
;;; 十节，覆盖 `math-objects.lisp` 文件头那张形式表里的每一种写法：
;;;   1. 数字、比例、字母（含 :X 大写）；
;;;   2. 算术与关系（写成形式 / 当元素写，含 ASCII 拼法 `<=` `>=` `!=`）；
;;;   3. 上下标、根号（含 n 次根与套根号）、二项式、上/下横；
;;;   4. 十个重音，各在字母上，外加套分数/根号；
;;;   5. 括号各套一个两行矩阵（圆/方/花/尖/取整/竖线，左右要**包住矩阵**），
;;;      另附符号拼法与竖线引用拼法对照；只由可扩展件拼的冷门括号**尚未画得出**，
;;;      行内注明了；
;;;   6. 大运算符：sum/prod/coprod/cup/cap/oplus/otimes 的上下限**叠在算子上下**，
;;;      积分（nolimits）的上下限**在右边**；
;;;   7. 矩阵、方程组、行列式；
;;;   8. 函数名、带上下限的函数（lim/max/min/sup/inf）、二元函数（div/mod）；
;;;   9. 希腊字母与符号表（关系/集合/箭头/杂符/二元运算符/省略号）；
;;;   10. 几个真式子（判别式、Euler、Gauss、Taylor、平方和、二项式定理）。
;;;
;;; 内容用 `(math …)` 宏写（= MAKE-MATH-FORMULA），缩放跟着窗格字号走。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t))

(defun formulas-document ()
  ;; 标签一律写**英文**：窗格用的文本字体没有 CJK 字形，写中文在窗口里是一排空框。
  (list
   "1. numbers, ratios, letters:"
   '(:line)
   "   " (eikonal.math:math 42) "  " (eikonal.math:math 3.5) "  "
   (eikonal.math:math 1/2) "  " (eikonal.math:math (+ 1/2 1/3)) "  "
   (eikonal.math:math (frac 1/2 3.5)) "  "
   (eikonal.math:math x) "  " (eikonal.math:math :X) "  "
   (eikonal.math:math (list a b c))
   '(:line) ""
   '(:line) "2. arithmetic and relations (form / as elements):"
   '(:line)
   "   " (eikonal.math:math (+ a b)) "  " (eikonal.math:math (- a b)) "  "
   (eikonal.math:math (- b)) "  " (eikonal.math:math (* a b)) "  "
   (eikonal.math:math (/ a b)) "  " (eikonal.math:math (frac a b))
   '(:line)
   "   " (eikonal.math:math (= a b)) "  " (eikonal.math:math (< a b)) "  "
   (eikonal.math:math (> a b)) "  " (eikonal.math:math (<= a b)) "  "
   (eikonal.math:math (>= a b)) "  " (eikonal.math:math (neq a b)) "  "
   (eikonal.math:math (in x A))
   '(:line)
   "   as elements " (eikonal.math:math (list a <= b)) "  "
   (eikonal.math:math (list a >= b)) "  " (eikonal.math:math (list a != b)) "  "
   (eikonal.math:math (list a leq b)) "  " (eikonal.math:math (list a geq b)) "  "
   (eikonal.math:math (list a neq b))
   '(:line) ""
   '(:line) "3. scripts, roots, binomials, bars:"
   '(:line)
   "   " (eikonal.math:math (^ x 2)) "  " (eikonal.math:math (_ x i)) "  "
   (eikonal.math:math (^ x (frac 1 2))) "  " (eikonal.math:math (^ (_ x i) 2)) "  "
   (eikonal.math:math (_ (^ x 2) j)) "  " (eikonal.math:math (^ (^ x 2) 3))
   '(:line)
   "   " (eikonal.math:math (sqrt x)) "  " (eikonal.math:math (sqrt x 3)) "  "
   (eikonal.math:math (sqrt (frac a b))) "  "
   (eikonal.math:math (sqrt (+ (^ a 2) (^ b 2)))) "  "
   (eikonal.math:math (sqrt (+ 1 (sqrt (+ 1 (sqrt 2))))))
   '(:line)
   "   " (eikonal.math:math (binom a b)) "  "
   (eikonal.math:math (binom (binom a b) c)) "  "
   (eikonal.math:math (over x)) "  " (eikonal.math:math (under x)) "  "
   (eikonal.math:math (over (frac a b)))
   '(:line) ""
   '(:line) "4. the ten accents, on letters and on fractions/roots:"
   '(:line)
   "   " (eikonal.math:math (accent hat x)) " " (eikonal.math:math (accent check x)) " "
   (eikonal.math:math (accent breve x)) " " (eikonal.math:math (accent acute x)) " "
   (eikonal.math:math (accent grave x)) " " (eikonal.math:math (accent tilde x))
   '(:line)
   "   " (eikonal.math:math (accent bar x)) " " (eikonal.math:math (accent dot x)) " "
   (eikonal.math:math (accent ddot x)) " " (eikonal.math:math (accent vec x)) "   "
   (eikonal.math:math (accent hat (frac a b))) " " (eikonal.math:math (accent vec (sqrt x)))
   '(:line) ""
   '(:line) "5. every fence, grown around a two row matrix:"
   '(:line)
   "   ( ) " (eikonal.math:math (delim |(| (matrix (row a b) (row c d)) |)|))
   "  [ ] " (eikonal.math:math (delim |[| (matrix (row a b) (row c d)) |]|))
   "  { } " (eikonal.math:math (delim lbrace (matrix (row a b) (row c d)) rbrace))
   '(:line)
   "   < > " (eikonal.math:math (delim langle (matrix (row a b) (row c d)) rangle))
   "  floor " (eikonal.math:math (delim lfloor (matrix (row a b) (row c d)) rfloor))
   "  ceil " (eikonal.math:math (delim lceil (matrix (row a b) (row c d)) rceil))
   '(:line)
   "   | | " (eikonal.math:math (delim vert (matrix (row a b) (row c d)) vert))
   '(:line)
   ;; 这几个括号**只有可扩展件、没有整档设计**（cmex 里没有对照的变形），件字形
   ;; 还没做，画出来是 ASCII 乱码，所以先不铺：双竖线、上下箭头、lgroup、
   ;; lmoustache、bracevert。普通括号/方括号/花括号/取整/尖括号用的是**整档设计**
   ;; （12/18/24/30pt），不受影响。
   "   not drawn yet: double bars, up/down arrows, lgroup, lmoustache, bracevert"
   '(:line)
   "   same fence, symbol spelling vs pipe quoted: " (eikonal.math:math (delim lbrace x rbrace))
   " " (eikonal.math:math (delim |lbrace| x |rbrace|)) "  "
   (eikonal.math:math (delim lfloor x rfloor)) " "
   (eikonal.math:math (delim |lfloor| x |rfloor|))
   '(:line) ""
   '(:line) "6. big operators: limits stacked vs to the side:"
   '(:line)
   "   " (eikonal.math:math (big sum (= i 1) n (frac 1 (^ i 2))))
   "  " (eikonal.math:math (big prod (= i 1) n (^ x i)))
   "  " (eikonal.math:math (big coprod (= i 1) n (^ x i)))
   '(:line)
   "   " (eikonal.math:math (big cup (= i 1) n (^ A i)))
   "  " (eikonal.math:math (big cap (= i 1) n (^ A i)))
   "  " (eikonal.math:math (big oplus (= i 1) n (^ X i)))
   "  " (eikonal.math:math (big otimes (= i 1) n (^ X i)))
   '(:line)
   "   integrals (nolimits) " (eikonal.math:math (big int a b (frac (sin x) x)))
   "  " (eikonal.math:math (big int (- infty) infty (^ (exp (- (^ x 2))) 1)))
   "  " (eikonal.math:math (big oint 0 1 (frac 1 z)))
   "  " (eikonal.math:math (big iint 0 1 (frac 1 z)))
   '(:line) ""
   '(:line) "7. matrices, systems, determinants:"
   '(:line)
   "   " (eikonal.math:math (= (matrix (row a b) (row c d)) 0))
   "  det " (eikonal.math:math (delim vert (matrix (row a b) (row c d)) vert))
   "  " (eikonal.math:math (= (delim |(| (matrix (row a b) (row c d)) |)|) 1))
   '(:line)
   "   " (eikonal.math:math (delim lbrace
                                  (matrix (row (= x (+ y z)))
                                          (row (= y (- z x))))
                                  |.|))
   "   " (eikonal.math:math (delim |(| (matrix (row (= x (+ y z)))
                                             (row (= y (- z x))))
                                    |)|))
   '(:line) ""
   '(:line) "8. function names, limit operators, binary operators:"
   '(:line)
   "   " (eikonal.math:math (sin x)) "  " (eikonal.math:math (cos x)) "  "
   (eikonal.math:math (tan x)) "  " (eikonal.math:math (exp x)) "  "
   (eikonal.math:math (ln x)) "  " (eikonal.math:math (log x)) "  "
   (eikonal.math:math (det A)) "  " (eikonal.math:math (dim V))
   '(:line)
   "   " (eikonal.math:math (lim (to x 0) (frac (sin x) x))) "  "
   (eikonal.math:math (max (in x A) x)) "  " (eikonal.math:math (min (in x A) x)) "  "
   (eikonal.math:math (sup (in x A) x)) "  " (eikonal.math:math (inf (in x A) x))
   '(:line)
   "   " (eikonal.math:math (div a b)) "  " (eikonal.math:math (mod a b))
   '(:line) ""
   '(:line) "9. Greek and the symbol tables:"
   '(:line)
   "   " (eikonal.math:math (list alpha beta gamma delta epsilon zeta eta theta))
   "  " (eikonal.math:math (list :Gamma :Delta :Theta :Lambda :Xi :Pi :Sigma :Phi :Psi :Omega))
   '(:line)
   "   relations " (eikonal.math:math (list a approx b)) " " (eikonal.math:math (list a equiv b))
   " " (eikonal.math:math (list a sim b)) " " (eikonal.math:math (list a propto b)) " "
   (eikonal.math:math (list a ll b)) " " (eikonal.math:math (list a gg b))
   '(:line)
   "   sets " (eikonal.math:math (list a subset b)) " " (eikonal.math:math (list a supset b))
   " " (eikonal.math:math (list a subseteq b)) " " (eikonal.math:math (list a supseteq b)) " "
   (eikonal.math:math (cup A B)) " " (eikonal.math:math (cap A B)) " "
   (eikonal.math:math (setminus A B)) " " (eikonal.math:math (emptyset))
   '(:line)
   "   arrows " (eikonal.math:math (list a to b)) " " (eikonal.math:math (list a rightarrow b))
   " " (eikonal.math:math (list a leftarrow b)) " "
   (eikonal.math:math (list a leftrightarrow b)) " "
   (eikonal.math:math (list a :Rightarrow b)) " " (eikonal.math:math (list a :Leftrightarrow b))
   '(:line)
   "   misc " (eikonal.math:math (infty)) " " (eikonal.math:math (partial)) " "
   (eikonal.math:math (nabla)) " " (eikonal.math:math (forall x)) " "
   (eikonal.math:math (exists x)) " " (eikonal.math:math (neg p)) " "
   (eikonal.math:math (prime)) " " (eikonal.math:math (ell)) " " (eikonal.math:math (wp)) " "
   (eikonal.math:math (aleph)) " " (eikonal.math:math (top)) " " (eikonal.math:math (bot))
   '(:line)
   "   binops " (eikonal.math:math (list a pm b)) " " (eikonal.math:math (list a mp b)) " "
   (eikonal.math:math (list a times b)) " " (eikonal.math:math (list a cdot b)) " "
   (eikonal.math:math (list a circ b)) " " (eikonal.math:math (list a ast b)) " "
   (eikonal.math:math (list a star b)) " " (eikonal.math:math (list a bullet b)) " "
   (eikonal.math:math (list a vee b)) " " (eikonal.math:math (list a wedge b))
   '(:line)
   "   dots " (eikonal.math:math (list a cdots b)) " " (eikonal.math:math (list a ldots b)) " "
   (eikonal.math:math (list a mathellipsis b))
   '(:line) ""
   '(:line) "10. real formulas:"
   '(:line)
   "   quadratic " (eikonal.math:math (= x (frac (+ (- b) (sqrt (- (^ b 2) (list 4 a c))))
                                                    (list 2 a))))
   '(:line)
   "   discriminant " (eikonal.math:math (= D (- (^ b 2) (* 4 a c)))) "   Euler "
   (eikonal.math:math (= (^ (exp (list (* i pi))) 1) (- 1)))
   '(:line)
   "   Gaussian " (eikonal.math:math (= (big int (- infty) infty (^ (exp (- (^ x 2))) 1)) (sqrt pi)))
   '(:line)
   "   Taylor " (eikonal.math:math (= (exp x) (big sum (= n 0) infty
                                              (frac (^ x n) (list n !)))))
   '(:line)
   "   sum of squares " (eikonal.math:math (= (big sum (= i 1) n (^ i 2))
                                            (frac (list n (delim |(| (+ n 1) |)|)
                                                        (delim |(| (- (* 2 n) 1) |)|))
                                                  6)))
   '(:line)
   "   binomial " (eikonal.math:math (= (^ (delim |(| (+ a b) |)|) n)
                                      (big sum (= k 0) n (binom n k) (^ a k) (^ b (- n k)))))
   '(:line) ""))

;;; ---------------------------------------------------------------------------

(defun current-view ()
  (eikonal.editor.base:eikonal.view
   (eikonal.clim:stream-default-view (find-text-pane *frame*))))

(defun current-clim-view ()
  "窗格上那个 CLIM 那层的 view。VIEW-LINE-HEIGHT / VIEW-LINE-WIDTH 这些量的方法
特化在**它**身上（不是解包出来的语法 view），传错了报 NO-APPLICABLE-METHOD。"
  (eikonal.clim:stream-default-view (find-text-pane *frame*)))

;; 重开一个 frame：干净的 scratch 缓冲区（也是停掉上一个窗口的机会）。
(when (and (boundp '*frame*) *frame*)
  (ignore-errors (stop-eikonal *frame*)))
(start-eikonal)
(sleep 2)

(on-frame-result
 (lambda ()
   (let* ((view (current-view))
          (buffer (eikonal.base:buffer (eikonal.base:analyzer view))))
     (eikonal.editor.base:insert-document buffer (formulas-document))
     (setf (eikonal.esclados.utils:name buffer) "formulas")
     (format t "~&@@@ 缓冲区里铺了 ~a 行，其中非字符对象 ~a 个~%"
             (eikonal.cluffer:line-count buffer)
             (loop for line from 0 below (eikonal.cluffer:line-count buffer)
                   sum (count-if-not #'characterp
                                     (eikonal.cluffer:items
                                      (eikonal.cluffer:find-line buffer line))))))))

;; 推一次按键让窗格重画（这也是让分析器的布局跟上、内容真的画到屏幕上的那条路）。
(push-key #\l eikonal.clim:+control-key+ *frame*)
(sleep 3)

;; 行高：证明分析器真的按这些式子算过（括号会跟着矩阵长高，所以那些行更高）。
(format t "~&@@@ 各行行高 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((clim-view (current-clim-view))
                  (view (eikonal.editor.base:eikonal.view clim-view))
                  (buffer (eikonal.base:buffer (eikonal.base:analyzer view))))
             (loop for n from 0 below (eikonal.cluffer:line-count buffer)
                   collect (round (eikonal.editor.base:view-line-height clim-view n)))))))
(format t "~&@@@ 窗口里应当是：数字与比例 / 算术与关系（含 ASCII 拼法）/ 上下标·根号·二项式 / ~
十个重音 / 六种括号各套矩阵（都包住矩阵）/ 大运算符（上下限叠放，显示器变体不是乱码）/ ~
矩阵·方程组·行列式 / 函数名·lim·div·mod / 希腊字母与符号表 / 六个真式子~%")
(finish-output)
