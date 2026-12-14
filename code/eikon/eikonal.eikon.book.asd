;;;; eikonal.eikon.book — eikon 的 book style（BK1 P3）。
;;;; 单独一个顶层 .asd，理由同 eikonal.eikon.generic.asd。
(defsystem "eikonal.eikon.book"
  :version "1.0.0"
  :license "BSD"
  :description "eikon book style (chapters/sections, TOC/title page declarations)"
  :depends-on ("eikonal.eikon" "eikonal.eikon.generic")
  :serial t
  :components ((:file "book/book")))
