;;;; 包 EIKONAL.MATH.PHYSICS：物理命令。命令名沿用 LaTeX physics 包，
;;;; 只在不撞车的地方让开（散度叫 DIVERGENCE，不等于写成 NE）。
(cl:defpackage #:eikonal.math.physics
  ;; 基本数学命令全部从 EIKONAL.MATH.BASE 取（SEQ/VAR/FRAC/SUP/DELIM/OPERATOR/
  ;; UPRIGHT/SPACING/RELATION …）：physics 只建在 base 上，不直接引用核心。
  (:use #:common-lisp #:eikonal.math.base)
  ;; ABS / TRACE 与 CL 的同名函数冲突：本包要的是 LaTeX physics 的 \abs 与
  ;; 迹算符，遮蔽掉 CL 的那两个（包内 CL 的 TRACE 调试工具就用不上了，值得）。
  (:shadow #:abs #:trace)
  (:export
   ;; 括号与范数
   #:qty
   #:abs
   #:norm
   ;; 微分与导数
   #:dd
   #:dv
   #:pdv
   ;; Dirac 记号
   #:bra
   #:ket
   #:braket
   #:ev
   #:mel
   ;; 算符名与对易子
   #:Tr
   #:trace
   #:comm
   #:acomm
   #:order
   #:ne
   ;; 向量微积分
   #:grad
   #:divergence
   #:curl
   #:laplacian
   ;; 命令表（补全/文档用）
   #:*physics-commands*
   #:physics-command-names
   #:physics-command-p))
