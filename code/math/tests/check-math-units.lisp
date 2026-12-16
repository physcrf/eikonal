;;; 审计 17：单位与物理量（eikonal.math.units，units/）。
;;;
;;;   sbcl --non-interactive --load check-math-units.lisp
;;;
;;; 钉住三件事：
;;;   * 单位字符串的解析（斜线之后进分母、指数、多种分隔符）；
;;;   * 量/误差/科学计数法/角度的 LaTeX 导出与排版都能成立；
;;;   * 命令展开成基本节点，页面存盘不依赖 eikonal.math.units。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "units/eikonal.math.units.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.units"))

(defparameter *formula-scale* 2/65536)

(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))

;;; ---------------------------------------------------------------------------
;;; 单位字符串
;;; ---------------------------------------------------------------------------

(check "m/s^2 解析成 m·s^-2"
       (string= "\\mathrm{m}\\,{\\mathrm{s}}^{-2}"
                (latex (eikonal.math.units:unit "m/s^2"))))

(check "空格、*、· 都是单位分隔符"
       (and (string= (latex (eikonal.math.units:unit "kg m^2/s^2"))
                     (latex (eikonal.math.units:unit "kg*m^2/s^2")))
            (string= (latex (eikonal.math.units:unit "kg m^2/s^2"))
                     (latex (eikonal.math.units:unit "kg·m^2/s^2")))))

(check "指数可带花括号（s^{-1}）"
       (string= "{\\mathrm{s}}^{-1}"
                (latex (eikonal.math.units:unit "s^{-1}"))))

(check "单位排得出（宽度为正）"
       (plusp (width (eikonal.math.units:unit "kg m^2/s^2"))))

(check "空单位字符串报错"
       (handler-case
           (progn (eikonal.math.units:unit "") nil)
         (error () t)))

;;; ---------------------------------------------------------------------------
;;; 量、误差、科学计数法与角度
;;; ---------------------------------------------------------------------------

(check "quantity 直接接单位"
       (string= "9.81\\,\\mathrm{m}\\,{\\mathrm{s}}^{-2}"
                (latex (eikonal.math.units:quantity 9.81 "m/s^2"))))

(check "quantity 带误差：整个数值加括号再跟单位"
       (string= "\\left(1.234\\pm0.005\\right)\\,\\mathrm{m}"
                (latex (eikonal.math.units:quantity 1.234 "m" :error 0.005))))

(check "uncertain/unc 与 quantity :error 等价"
       (let ((expected (latex (eikonal.math.units:quantity 1.234 "m" :error 0.005))))
         (and (string= expected
                       (latex (eikonal.math.units:uncertain 1.234 0.005 "m")))
              (string= expected
                       (latex (eikonal.math.units:unc 1.234 0.005 "m"))))))

(check "scientific 输出 mantissa × base^exponent"
       (string= "6.626 \\times {10}^{-34}"
                (latex (eikonal.math.units:scientific 6.626 -34))))

(check "sci 是 scientific 的短别名"
       (string= (latex (eikonal.math.units:scientific 6.626 -34 :base 2))
                (latex (eikonal.math.units:sci 6.626 -34 :base 2))))

(check "angle 默认度数"
       (string= "30°" (latex (eikonal.math.units:angle 30))))

(check "angle 可指定弧度（走单位）"
       (string= "1.5\\,\\mathrm{rad}"
                (latex (eikonal.math.units:angle 1.5 :radian))))

(check "ang 是 angle 的短别名"
       (and (string= (latex (eikonal.math.units:angle 30))
                     (latex (eikonal.math.units:ang 30)))
            (string= (latex (eikonal.math.units:angle 1.5 :radian))
                     (latex (eikonal.math.units:ang 1.5 :radian)))))

(check "量/误差/科学计数法/角度排得出（宽度为正）"
       (every (lambda (node) (plusp (width node)))
              (list (eikonal.math.units:quantity 9.81 "m/s^2")
                    (eikonal.math.units:quantity 1.234 "m" :error 0.005)
                    (eikonal.math.units:scientific 6.626 -34)
                    (eikonal.math.units:angle 30))))

;;; ---------------------------------------------------------------------------
;;; 命令表与页面构造器
;;; ---------------------------------------------------------------------------

(check "units 命令表与实现一一对应"
       (every (lambda (entry)
                (fboundp (intern (string-upcase (first entry))
                                 (find-package "EIKONAL.MATH.UNITS"))))
              eikonal.math.units:*units-commands*))

(check "units 命令登记成页面操作符，provider 是 units"
       (and (eikonal.page:page-operator-p 'eikonal.math.units:quantity)
            (equal "eikonal.math.units"
                   (eikonal.page:page-operator-provider
                    'eikonal.math.units:quantity))))

(check "单位的节点写成页面形式后读回，不依赖 eikonal.math.units"
       (let* ((node (eikonal.math.units:quantity 9.81 "m/s^2"))
              (formula (eikonal.math:make-math-formula node :style :display))
              (form (make-load-form formula)))
         (and (null (search "UNITS" (prin1-to-string form)))
              (search "UPRT" (prin1-to-string form))
              (search "SUP" (prin1-to-string form)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
