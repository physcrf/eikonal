(defsystem "eikonal.buffer.compilation"
  :depends-on ("eikonal.syntax.common.lisp"
               "common-boot"
               "common-boot-macros"
               "eikonal.trucler.native")
  :serial t
  :components ((:file "packages")))
