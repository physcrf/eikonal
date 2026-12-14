;;; 审计：\left...\right 定界符按**自己那一组**的内容定大小。
;;;
;;;   sbcl --non-interactive --load check-fence-sizing.lisp
;;;
;;; tex.web 的 mlist_to_hlist 在 pass 1 里按「\left 到 \right 之间」记 max_h/max_d，
;;; 所以 `(x) + a/b` 的圆括号只围住 x，**不**跟着分式长高。这里以前用的是整条
;;; mlist 的最大高度/深度，于是同一公式里任何一处更高的东西都会把每一对定界符
;;; 一起撑大。
;;;
;;; 用户 2026-12-04 报「(5) 的方括号比 (3,4) 的粗」：mnd.eikon 里 (3)(4) 是
;;; `G(t1,t2) = -i⟨T b1 b2†⟩` / `D(t1,t2) = -i⟨T a1 a2†⟩`，同一个 seq 里既有
;;; `(t1,t2)` 又有点更高的 `⟨…⟩`；整条公式取最大时，`(t1,t2)` 那对圆括号也被撑成
;;; 生长定界符（笔画细、极高），而 (5) `S(t1,t2) = ⟨T X1 X2⟩` 只到 10pt 字形
;;; （笔画粗），看上去就是「(5) 的更粗」。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.math"))

(defun ts (name) (find-symbol name "EIKONAL.MATH.TYPESETTING"))
(defun tn (box name) (funcall (ts name) box))

(defun left-fence-size (node)
  "NODE 排完后最左边那块盒子的 (values 宽 高 深)。

  盒子的 N-LIST 是 hlist 的第一个孩子：以 `\\left` 开头的公式，它就是左定界符。"
  (let* ((box (eikonal.math:math-formula-box node))
         (first (tn box "N-LIST")))
    (values (tn first "N-WIDTH")
            (tn first "N-HEIGHT")
            (tn first "N-DEPTH"))))

(defun same-size-p (a b)
  (and (= (tn a "N-WIDTH") (tn b "N-WIDTH"))
       (= (tn a "N-HEIGHT") (tn b "N-HEIGHT"))
       (= (tn a "N-DEPTH") (tn b "N-DEPTH"))))

(let* ((plain (eikonal.math:math-formula-box
               (eikonal.math:delim "(" (eikonal.math:seq #\x) ")")))
       (with-fraction
         (eikonal.math:math-formula-box
          (eikonal.math:seq (eikonal.math:delim "(" (eikonal.math:seq #\x) ")")
                            #\+
                            (eikonal.math:frac #\a #\b))))
       (tall
         (eikonal.math:math-formula-box
          (eikonal.math:delim "(" (eikonal.math:frac #\a #\b) ")")))
       (plain-paren (tn plain "N-LIST"))
       (with-fraction-paren (tn with-fraction "N-LIST"))
       (tall-paren (tn tall "N-LIST")))
  (multiple-value-bind (w h d) (left-fence-size
                                (eikonal.math:delim "(" (eikonal.math:seq #\x) ")"))
    (declare (ignore h d))
    (check "单独 (x) 的圆括号是普通大小（不是生长定界符）"
           (< w 300000)
           (format nil "w=~a" w)))

  (check "(x) 旁边有分式时，圆括号不跟着长高"
         (same-size-p plain-paren with-fraction-paren)
         (format nil "(x) w=~a； (x)+a/b 里的括号 w=~a"
                 (tn plain-paren "N-WIDTH")
                 (tn with-fraction-paren "N-WIDTH")))

  (check "(a/b) 的圆括号确实按分式长高"
         (not (same-size-p plain-paren tall-paren))
         (format nil "(x) w=~a； (a/b) 的括号 w=~a"
                 (tn plain-paren "N-WIDTH")
                 (tn tall-paren "N-WIDTH"))))

(report-audit :label "定界符尺寸检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
