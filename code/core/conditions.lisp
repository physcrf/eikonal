(cl:in-package #:eikonal.core)

;;; 本项目错误的基类条件 EIKONAL.ERROR，供各处的 define-condition 继承。


(define-condition eikonal.error (error)
  ())
