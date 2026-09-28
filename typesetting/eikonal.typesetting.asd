(defsystem "eikonal.typesetting"
  :version "0.1.0"
  :author "Author"
  :license "MIT"
  :depends-on ()
  :components
  ((:file "src/package")
   (:file "src/scaled")
   (:file "src/params")
   (:file "src/math-style")
   (:file "src/math-font")
   (:file "src/mock-font")
   (:file "src/env")
   (:file "src/node")
   (:file "src/pack")
   (:file "src/delim")
   (:file "src/math-spacing")
   (:file "src/skew-kerns")
   (:file "src/mlist")
   (:file "src/glyph-paths")
   (:file "src/render")
   (:file "src/math-tree")
   (:file "src/math-mode"))
  ;; (asdf:test-system :eikonal.typesetting) runs the :eikonal.typesetting/tests subsystem.
  :in-order-to ((test-op (test-op "eikonal.typesetting/tests"))))

(defsystem "eikonal.typesetting/tests"
  :description "typesetting 测试套件：不变量 / TeX 正确性 / 快照 / SVG 回归 / 复杂公式 / bug 回归"
  :depends-on ("eikonal.typesetting" "fiveam" "cl-quickcheck")
  :components
  ((:file "test/packages")
   (:file "test/fixtures"            :depends-on ("test/packages"))
   (:file "test/invariants"          :depends-on ("test/fixtures"))
   (:file "test/tex-correctness"     :depends-on ("test/fixtures"))
   (:file "test/formulas"            :depends-on ("test/fixtures"))
   (:file "test/formulas-extended"   :depends-on ("test/fixtures"))
   (:file "test/greek-letters"       :depends-on ("test/fixtures"))
   (:file "test/greek-formulas"      :depends-on ("test/fixtures"))
   (:file "test/snapshots"           :depends-on ("test/fixtures"))
   (:file "test/svg-regression"      :depends-on ("test/fixtures"))
   (:file "test/bug-regressions"     :depends-on ("test/fixtures")))
  :perform (test-op (o c)
             (unless (uiop:symbol-call :eikonal.typesetting.tests
                                      :run-typesetting-tests)
               (error "typesetting test suite failed"))))
