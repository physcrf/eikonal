;;; 审计：希腊字母一律换成 LM Math 的数学斜体码点再画（µ 的码点在希腊区外）。
;;;
;;;   sbcl --non-interactive --load check-greek-italic-codepoints.lisp
;;;
;;; 来路（2026-12-05）：用户报 mnd.eikon 里 µ 的字形和其它希腊字母不是一套。原因有两层：
;;;
;;;   1. 符号表历史上只把 "mu" 记成 U+00B5（微符号，cmmi 槽 1:22，TeX 就是这么排的），而
;;;      +GREEK-MATH-ITALIC-CODEPOINTS+ 只收了希腊区 U+03xx —— µ 于是不被当成希腊
;;;      字母，按 U+00B5 去要字形，拿到的是微符号/替代字体那个设计。ϱ/ϰ（U+03F1/
;;;      U+03F0 在希腊区里，但数学斜体区在 U+1D71A/U+1D718）同样漏了。U+03BC 与
;;;      U+00B5 现在都登记为 "mu"（2026-12-29），旧文档写哪个都能排。
;;;   2. 居中偏移按 `(string character)` 测宽——测的是替换**前**的字符，和真正画出来
;;;      的字形不是一个设计。FORMULA-DRAW 现在用 DRAW-CHAR 里的 DRAWN 测、也用 DRAWN 画。
;;;
;;; 这里锁第 1 层：符号表里每个单字符希腊字母都得有数学斜体码点，且 µ 落成 U+1D707。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.math"))

(defun italic-of (char)
  (eikonal.math::greek-math-italic-character char))

(check "µ（U+00B5 微符号）换成数学斜体 mu"
       (eql (italic-of #\µ) #x1D707)
       (format nil "~s" (italic-of #\µ)))

(check "ϱ（U+03F1）换成数学斜体 rho symbol"
       (eql (italic-of #\ϱ) #x1D71A)
       (format nil "~s" (italic-of #\ϱ)))

(check "ϰ（U+03F0）换成数学斜体 kappa symbol"
       (eql (italic-of #\ϰ) #x1D718)
       (format nil "~s" (italic-of #\ϰ)))

(check "ε（U+03B5）仍是数学斜体 epsilon"
       (eql (italic-of #\ε) #x1D700)
       (format nil "~s" (italic-of #\ε)))

(check "μ（U+03BC 希腊小写 mu）换成数学斜体 mu"
       (eql (italic-of #\μ) #x1D707)
       (format nil "~s" (italic-of #\μ)))

(check "μ（U+03BC）在符号表里解析为 mu"
       (equal (eikonal.math::symbol-name-of-code #x03BC) "mu")
       (format nil "~s" (eikonal.math::symbol-name-of-code #x03BC)))

(check "μ 的符号表条目保留 CM 度量（ord cmmi 槽 22）"
       (equal (rest (eikonal.math::symbol-entry-of-code #x03BC)) '(:ord 1 22))
       (format nil "~s" (eikonal.math::symbol-entry-of-code #x03BC)))

(check "µ（U+00B5 微符号）仍解析为 mu（旧文档兼容）"
       (equal (eikonal.math::symbol-name-of-code #x00B5) "mu")
       (format nil "~s" (eikonal.math::symbol-name-of-code #x00B5)))

(check "mu 的规范码点是 U+03BC（希腊小写 mu）"
       (eql (eikonal.math::symbol-code-of-name "mu") #x03BC)
       (format nil "~s" (eikonal.math::symbol-code-of-name "mu")))

(check "直接键入 μ 也认成符号 mu"
       (eq (eikonal.math::formula-unicode-symbol-for-token
            (string #\μ) :eikonal.math)
           (find-symbol "MU" :eikonal.math))
       (format nil "~s" (eikonal.math::formula-unicode-symbol-for-token
                         (string #\μ) :eikonal.math)))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:accent :tilde #\μ) :style :inline))
       (box (eikonal.math:formula-typeset-box formula)))
  (check "含 #\\μ 的公式排出非零盒（不再走缺字的文本回退）"
         (and box
              (plusp (eikonal.typesetting:box-width box))
              (plusp (eikonal.typesetting:box-height box)))
         (format nil "width=~s height=~s"
                 (and box (eikonal.typesetting:box-width box))
                 (and box (eikonal.typesetting:box-height box)))))

;; 标准希腊字母（不含变体）每个码点都得有符号名；历史遗漏的 μ 必须在内。
(let ((missing '()))
  (loop for code from #x0391 to #x03A9
        do (unless (eql code #x03A2)
             (unless (eikonal.math::symbol-name-of-code code)
               (push code missing))))
  (loop for code from #x03B1 to #x03C9
        do (unless (eikonal.math::symbol-name-of-code code)
             (push code missing)))
  (check "标准希腊字母码点都有符号名（含 μ）" (null missing)
         (format nil "~s" (nreverse missing))))

;; 符号表里**希腊区**的每个字母（外加希腊区外的 µ）画的时候都该有数学斜体码点。
;; 只查希腊区：þ/ß（thorn/sz，U+00FE/U+00DF）这类拉丁字母本来就不该走希腊那条路，
;; wide-hat 是重音字符，varOmega 的码点已经就是数学斜体区（U+1D6FA）。
(let ((missing '()))
  (maphash (lambda (code entry)
             (let* ((name (first entry))
                    (char (eikonal.math::symbol-char name))
                    (greek (and char
                                (or (<= #x0370 code #x03FF)
                                    (eql code #x00B5)))))
               (when (and greek
                          (eql (char-code char) code)
                          ;; Unicode 的数学斜体区没有 digamma / backepsilon 这两个
                          ;; 字母（U+03DD、U+03F6），它们保持希腊区那个设计。
                          (not (member name '("digamma" "b-backepsilon")
                                       :test #'string=))
                          (not (italic-of char)))
                 (push (list name code) missing))))
           (eikonal.math::symbol-index))
  (check "希腊区里没有漏掉数学斜体的字母" (null missing)
         (format nil "~s" missing)))

(report-audit :label "希腊字母数学斜体码点")
(if (zerop *failures*)
    (progn (format t "~&@@@ GREEK-ITALIC-CODEPOINTS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ GREEK-ITALIC-CODEPOINTS-FAILED~%") (uiop:quit 1)))
