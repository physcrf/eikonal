;;; 审计 21：化学式与反应式记号（eikonal.math.chemistry，chemistry/）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(asdf:load-asd (merge-pathnames "base/eikonal.math.base.asd" *root*))
(asdf:load-asd (merge-pathnames "chemistry/eikonal.math.chemistry.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.math.base")
  (asdf:load-system "eikonal.math.chemistry"))

(defparameter *formula-scale* 2/65536)
(defun formula (node) (eikonal.math:make-math-formula node :scale *formula-scale*))
(defun latex (node) (eikonal.math:formula->latex (formula node)))
(defun width (node) (eikonal.math:formula-size (formula node)))
(defun chem (string) (eikonal.math.chemistry:formula string))

(check "H2O 的下标"
       (string= "{\\mathrm{H}}_{2}\\mathrm{O}" (latex (chem "H2O"))))

(check "SO4^2- 的电荷上标"
       (string= "{{\\mathrm{SO}}_{4}}^{2-}" (latex (chem "SO4^2-"))))

(check "Fe^3+ 的电荷上标"
       (string= "{\\mathrm{Fe}}^{3+}" (latex (chem "Fe^3+"))))

(check "括号与括号后的下标"
       (string= "\\mathrm{Ca}(\\mathrm{OH}{)}_{2}"
                (latex (chem "Ca(OH)2"))))

(check "水合物点与系数"
       (string= "{\\mathrm{CuSO}}_{4}\\cdot5{\\mathrm{H}}_{2}\\mathrm{O}"
                (latex (chem "CuSO4·5H2O"))))

(check "反应式：加号与箭头"
       (string= "{\\mathrm{H}}_{2}+{\\mathrm{O}}_{2}\\rightarrow{\\mathrm{H}}_{2}\\mathrm{O}"
                (latex (eikonal.math.chemistry:reaction "H2 + O2 -> H2O"))))

(check "反应式里的离子电荷不被当成加号分隔符"
       (string= "{\\mathrm{Fe}}^{3+}+{\\mathrm{e}}^{-}\\rightarrow{\\mathrm{Fe}}^{2+}"
                (latex (eikonal.math.chemistry:reaction
                        "Fe^3+ + e^- -> Fe^2+"))))

(check "同位素：左上标"
       (string= "{}^{14}{\\mathrm{C}}"
                (latex (eikonal.math.chemistry:isotope 14 "C"))))

(check "物态关键字"
       (and (string= "\\mathrm{(g)}" (latex (eikonal.math.chemistry:state :gas)))
            (string= "\\mathrm{(aq)}" (latex (eikonal.math.chemistry:state :aqueous)))))

(check "charge 把电荷写到右上角"
       (string= "{\\mathrm{Fe}}^{3+}"
                (latex (eikonal.math.chemistry:charge (chem "Fe") "3+"))))

(check "短别名与原命令同义"
       (and (string= (latex (eikonal.math.chemistry:reaction "H2 + O2 -> H2O"))
                     (latex (eikonal.math.chemistry:rxn "H2 + O2 -> H2O")))
            (string= (latex (eikonal.math.chemistry:isotope 14 "C"))
                     (latex (eikonal.math.chemistry:iso 14 "C")))
            (string= (latex (eikonal.math.chemistry:charge (chem "Fe") "3+"))
                     (latex (eikonal.math.chemistry:chg (chem "Fe") "3+")))))

(check "化学命令都排得出（宽度为正）"
       (every (lambda (node) (plusp (width node)))
              (list (chem "H2O")
                    (chem "SO4^2-")
                    (chem "Ca(OH)2")
                    (eikonal.math.chemistry:reaction "H2 + O2 -> H2O")
                    (eikonal.math.chemistry:isotope 14 "C")
                    (eikonal.math.chemistry:state :gas))))

(check "空化学式报错"
       (handler-case
           (progn (chem "") nil)
         (error () t)))

(check "没有箭头的反应式报错"
       (handler-case
           (progn (eikonal.math.chemistry:reaction "H2 + O2") nil)
         (error () t)))

(check "chemistry 命令表与实现对应"
       (every (lambda (entry)
                (fboundp (intern (string-upcase (first entry))
                                 (find-package "EIKONAL.MATH.CHEMISTRY"))))
              eikonal.math.chemistry:*chemistry-commands*))

(check "chemistry 命令登记成页面操作符"
       (and (eikonal.page:page-operator-p 'eikonal.math.chemistry:formula)
            (equal "eikonal.math.chemistry"
                   (eikonal.page:page-operator-provider
                    'eikonal.math.chemistry:formula))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
