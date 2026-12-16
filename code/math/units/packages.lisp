;;;; 包 EIKONAL.MATH.UNITS：物理量、单位与数字写法。
;;;;
;;;; 只从 EIKONAL.MATH.BASE 取基本构造器。命令名是 eikonal 自己的命名，
;;;; 不照搬 siunitx；常用的长命令提供短别名（unc/sci/ang）。
(cl:defpackage #:eikonal.math.units
  (:use #:common-lisp #:eikonal.math.base)
  (:export
   ;; 量、单位与数字
   #:quantity
   #:unit
   #:uncertain
   #:unc
   #:scientific
   #:sci
   #:angle
   #:ang
   ;; 命令表（补全/文档用）
   #:*units-commands*
   #:units-command-names
   #:units-command-p))
