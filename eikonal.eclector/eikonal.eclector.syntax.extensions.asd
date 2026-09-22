(defsystem "eikonal.eclector.syntax.extensions"
  :description "A collection of extensions to the Common Lisp syntax."
  :license     "BSD"
  :author      "Jan Moringen <jmoringe@techfak.uni-bielefeld.de>"

  :version     (:read-file-form "data/version-string.sexp")
  :depends-on  ("eikonal.eclector")

  :components  ((:module "syntax-extensions"
                 :pathname "code/syntax-extensions"
                 :components ((:file "extended-package-prefix")
                              (:file "s-expression-comment"))))

  :in-order-to ((test-op (test-op "eikonal.eclector.syntax.extensions/test"))))

(defsystem "eikonal.eclector.syntax.extensions/test"
  :depends-on  ("eikonal.eclector.syntax.extensions"
                "eikonal.eclector.concrete.syntax.tree"
                (:version "fiveam" "1.4"))

  :components  ((:module "syntax-extensions"
                 :pathname "test/syntax-extensions"
                 :serial t
                 :components ((:file "package")
                              (:file "extended-package-prefix")
                              (:file "s-expression-comment"))))

  :perform     (test-op (operation component)
                 (let ((successp (uiop:symbol-call
                                  '#:eclector.syntax-extensions.test
                                  '#:run-tests)))
                   (when (and (boundp 'cl-user::*result*) (not successp))
                     (setf (symbol-value 'cl-user::*result*) nil)))))
