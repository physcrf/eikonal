;;; 审计：数学字形回退 —— CM 槽位不得当码位，\uparrow 一族必须画出箭头。
;;;
;;;   sbcl --non-interactive --load check-math-glyph-fallback.lisp
;;;
;;; 背景（GF1，用户 2026-11-30）：quapi §3 的 spin 下标显示成 `-k#`；
;;; cmsy 34 是 \uparrow，旧 CM-GLYPH-CODE 查不到映射就返回槽位号 34，
;;; 绘制层把 34 当 U+0023 `#`。这里把「所有符号表条目都有确定 Unicode」
;;; 「箭头/括号不再落回槽位号」「查不到返回 NIL 而不是槽位号」「缺字只报一次」
;;; 固定下来。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defparameter *fonts* (eikonal.math::cm-fonts))
(defparameter *typeset* (find-package "EIKONAL.MATH.TYPESETTING"))

(defun font-for (family)
  (aref *fonts* family))

(defun glyph-code (family code)
  (funcall (find-symbol "CM-GLYPH-CODE" *typeset*)
           (font-for family) code))

(defun gui-glyph-code (family code)
  (eikonal.math::glyph-unicode (font-for family) code))

(defun symbol-entries ()
  (append eikonal.math::*symbols* eikonal.math::*extra-symbols*))

;;; 1. 已知箭头 / 括号：必须是确定的 Unicode，不能是槽位号。
(dolist (entry '(("uparrow" 2 34 #x2191)
                 ("downarrow" 2 35 #x2193)
                 ("updownarrow" 2 108 #x2195)
                 ("Uparrow" 2 42 #x21D1)
                 ("Downarrow" 2 43 #x21D3)
                 ("Updownarrow" 2 109 #x21D5)
                 ("langle" 2 104 #x27E8)
                 ("rangle" 2 105 #x27E9)
                 ("lfloor" 2 98 #x230A)
                 ("rfloor" 2 99 #x230B)))
  (destructuring-bind (name family code expected) entry
    (let ((actual (glyph-code family code)))
      (check (format nil "~a 映射到 ~x，不是槽位号 ~d" name expected code)
             (eql actual expected)
             (format nil "~s" actual)))))

;;; 2. 符号表 + 补充表里的每个非 cmr 条目都必须有 Unicode，且不等于槽位号。
(let ((bad '()) (count 0))
  (dolist (entry (symbol-entries))
    (destructuring-bind (name unicode class family code) entry
      (declare (ignore class))
      (when (and (integerp family) (>= family 1))
        (incf count)
        (let ((actual (glyph-code family code)))
          (declare (ignore unicode))
          (unless (and (integerp actual) (/= actual code))
            (push (list name family code actual) bad))))))
  (check "符号表/补充表的非 cmr 条目都有确定且不等于槽位号的 Unicode"
         (null bad)
         (format nil "~d 条，坏 ~d 条：~s" count (length bad) (subseq bad 0 (min 8 (length bad))))))

;;; 3. 小号定界符（family 2）也必须能查；family 0 的 ASCII 括号允许同码。
;;;    每条单独 CHECK，括号回退是这一类缺陷的高发区。
(dolist (entry eikonal.math::*fences*)
  (destructuring-bind (name sf sc lf lc) entry
    (declare (ignore lf lc))
    (when (= sf 2)
      (let ((actual (glyph-code sf sc)))
        (check (format nil "小号定界符 ~a (cmsy ~d) 有 Unicode 且不是槽位号"
                       name sc)
               (and (integerp actual) (/= actual sc))
               (format nil "~s" actual))))))

;;; 4. 大号箭头（cmex 120/121/126/127）仍然映射到同一个箭头。
(dolist (entry '((120 . #x2191) (121 . #x2193) (126 . #x21D1) (127 . #x21D3)))
  (let ((actual (glyph-code 3 (car entry))))
    (check (format nil "cmex ~d 映射到 ~x" (car entry) (cdr entry))
           (eql actual (cdr entry))
           (format nil "~s" actual))))

;;; 5. 查不到映射返回 NIL，而不是槽位号。
(dolist (entry '((1 . 44) (2 . 54) (3 . 50)))
  (let ((actual (glyph-code (car entry) (cdr entry))))
    (check (format nil "未映射的 family ~d 槽位 ~d 给 NIL" (car entry) (cdr entry))
           (null actual)
           (format nil "~s" actual))))

;;; 6. GUI 的 GLYPH-UNICODE 也走同一条路：cmsy 34 是箭头，不是 `#`。
(check "GUI glyph-unicode 的 \\uparrow 不是 #"
       (eql (gui-glyph-code 2 34) #x2191)
       (format nil "~s" (gui-glyph-code 2 34)))

;;; 7. GUI 绘制路径：\uparrow 真的画出墨迹（不是 `#`，也不是空白）。
(let* ((object (eikonal.math:make-math-formula (eikonal.math:var "uparrow")))
       (image (eikonal.clim.raster-image:with-output-to-rgba-pattern
                  (canvas :width 200 :height 160)
                (multiple-value-bind (w asc desc)
                    (eikonal.math:formula-size object)
                  (declare (ignore w desc))
                  (eikonal.editor.api:draw-inline-object object canvas 40 100 asc))))
       (array (climi::pattern-array image))
       (count 0))
  (dotimes (y 160)
    (dotimes (x 200)
      (let ((pixel (aref array y x)))
        (when (and (> (ldb (byte 8 24) pixel) 128)
                   (< (ldb (byte 8 16) pixel) 128)
                   (< (ldb (byte 8 8) pixel) 128)
                   (< (ldb (byte 8 0) pixel) 128))
          (incf count)))))
  (check "GUI 画 \uparrow 有墨迹（>0 暗像素）"
         (plusp count)
         (format nil "~d 暗像素" count)))

;;; 8. 缺字只报一次（同一字体/槽位）。
(let ((count 0)
      (key (find-symbol "*MISSING-MATH-GLYPH-WARNED*" *typeset*)))
  (when (fboundp (find-symbol "CLRHASH" :cl))
    (clrhash (symbol-value key)))
  (handler-bind ((warning (lambda (condition)
                            (incf count)
                            (muffle-warning condition))))
    (funcall (find-symbol "NOTE-MISSING-MATH-GLYPH" *typeset*)
             (font-for 3) 49)
    (funcall (find-symbol "NOTE-MISSING-MATH-GLYPH" *typeset*)
             (font-for 3) 49))
  (check "缺字警告同一 (字体, 槽位) 只报一次"
         (= count 1)
         (format nil "~d 次" count)))

(unless (report-audit :label "数学字形回退")
  (uiop:quit 1))
