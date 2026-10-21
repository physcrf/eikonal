;;; 本项目错误的基类条件 EIKONAL.ERROR，供各处的 define-condition 继承。
(cl:in-package #:eikonal.base)

(define-condition eikonal.error (error)
  ())
