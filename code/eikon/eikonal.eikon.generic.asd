;;;; eikonal.eikon.generic — eikon 的 generic style（BK1 P1）。
;;;; 单独一个顶层 .asd：包管理器只登记包目录顶层的 *.asd；把系统定义塞进
;;;; eikonal.eikon.asd 会触发 ASDF 的 cross-system 警告。
(defsystem "eikonal.eikon.generic"
  :version "1.0.0"
  :license "BSD"
  :description "eikon generic style (headings 1-6, 1/1.1 numbering)"
  :depends-on ("eikonal.eikon")
  :serial t
  :components ((:file "generic/generic")))
