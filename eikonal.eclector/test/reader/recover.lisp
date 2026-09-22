(cl:in-package #:eikonal.eclector.reader.test)

(def-suite* :eclector.reader.recover
  :in :eclector.reader)

(defun read-with-context-and-client (stream &key (client (make-instance
                                                          'sharpsign-s-client)))
  (let ((eikonal.eclector.base:*client* client))
    (eikonal.eclector.reader:read stream nil)))

(test recover/smoke
  "Test recovering from various syntax errors."
  (mapc (alexandria:rcurry #'do-recover-test-case
                           #'read-with-context-and-client)
        `(;; Recover from invalid syntax in symbols.
          (":"                                (eikonal.eclector.reader:symbol-name-must-not-be-only-package-markers) |:|)
          ("::"                               (eikonal.eclector.reader:symbol-name-must-not-be-only-package-markers) |::|)
          (,(format nil ":foo~C" #\Backspace) (eikonal.eclector.reader:invalid-constituent-character)                :foo_)
          (":fo\\"                            (eikonal.eclector.reader:unterminated-single-escape-in-symbol)         :fo)
          (":fo|o"                            (eikonal.eclector.reader:unterminated-multiple-escape-in-symbol)       :fo|o|)
          ("foo:"                             (eikonal.eclector.reader:symbol-name-must-not-end-with-package-marker) foo|:|)
          (":foo:bar"                         (eikonal.eclector.reader:two-package-markers-must-be-adjacent)         :foo|:|bar)
          ("::foo"                            (eikonal.eclector.reader:two-package-markers-must-not-be-first)        :foo)
          ("eikonal.eclector.reader.test:::foo"       (eikonal.eclector.reader:symbol-can-have-at-most-two-package-markers)  |:|foo)
          (".."                               (eikonal.eclector.reader:too-many-dots)                                |..|)
          ("..."                              (eikonal.eclector.reader:too-many-dots)                                |...|)

          ;; Recover from problems with syntactically valid symbols.
          ("no-such-package::symbol"             (eikonal.eclector.reader:package-does-not-exist) #:symbol)
          ("eikonal.eclector.reader.test:internal"       (eikonal.eclector.reader:symbol-is-not-external) internal)
          ("eikonal.eclector.reader.test:no-such-symbol" (eikonal.eclector.reader:symbol-does-not-exist)  nil)

          ;; Recover from invalid number tokens.
          ("3/0" (eikonal.eclector.reader:zero-denominator) 3)

          ;; Single quote
          ("'"         (eikonal.eclector.reader:end-of-input-after-quote) 'nil)
          ("(')"       (eikonal.eclector.reader:object-must-follow-quote) ('nil))

          ;; Double quote
          ("\""    (eikonal.eclector.reader:unterminated-string)                  "")
          ("\"ab"  (eikonal.eclector.reader:unterminated-string)                  "ab")
          ("\"a\\" (eikonal.eclector.reader:unterminated-single-escape-in-string
                    eikonal.eclector.reader:unterminated-string)                  "a")

          ;; Recover from quasiquotation-related errors.
          ("`"         (eikonal.eclector.reader:end-of-input-after-backquote) (eikonal.eclector.reader:quasiquote nil))
          ("(`)"       (eikonal.eclector.reader:object-must-follow-backquote) ((eikonal.eclector.reader:quasiquote nil)))

          ("`(1 ,)"    (eikonal.eclector.reader:object-must-follow-unquote)   (eikonal.eclector.reader:quasiquote
                                                                       (1 (eikonal.eclector.reader:unquote nil))))
          ("`,"        (eikonal.eclector.reader:end-of-input-after-unquote)   (eikonal.eclector.reader:quasiquote
                                                                       (eikonal.eclector.reader:unquote nil)))

          ("`#C(,1 2)" (eikonal.eclector.reader:unquote-in-invalid-context)   (eikonal.eclector.reader:quasiquote
                                                                       #C(1 2)))
          ("#C(`,1 2)" (eikonal.eclector.reader:backquote-in-invalid-context
                        eikonal.eclector.reader:unquote-not-inside-backquote)
                                                                      #C(1 2))

          ;; Recover from list-related errors
          ("("         (eikonal.eclector.reader:unterminated-list)                      ())
          ("(1 2"      (eikonal.eclector.reader:unterminated-list)                      (1 2))
          ("(1 ."      (eikonal.eclector.reader:end-of-input-after-consing-dot
                        eikonal.eclector.reader:unterminated-list)
                                                                                (1 . 1))
          ("(.)"       (eikonal.eclector.reader:invalid-context-for-consing-dot)        ())
          ("(1 .)"     (eikonal.eclector.reader:object-must-follow-consing-dot)         (1 . 1))
          ("(1 . 2 3)" (eikonal.eclector.reader:multiple-objects-following-consing-dot) (1 . 2))
          (")(1)"      (eikonal.eclector.reader:invalid-context-for-right-parenthesis)  (1))

          ;; Recover from errors related to read-time evaluation.
          ("#."             (eikonal.eclector.reader:end-of-input-after-sharpsign-dot)       nil)
          ("(#.)"           (eikonal.eclector.reader:object-must-follow-sharpsign-dot)       (nil))
          ("#.(error \"\")" (eikonal.eclector.reader:read-time-evaluation-error)             nil)

          ("#1.1"           (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored) 1)

          ;; Recover from vector-related errors
          ("#("        (eikonal.eclector.reader:unterminated-vector)             #())
          ("#(1 2"     (eikonal.eclector.reader:unterminated-vector)             #(1 2))
          ("#(.)"      (eikonal.eclector.reader:invalid-context-for-consing-dot) #())
          ("#(1 .)"    (eikonal.eclector.reader:invalid-context-for-consing-dot) #(1))
          ("#(1 . 2)"  (eikonal.eclector.reader:invalid-context-for-consing-dot) #(1 2))
          ("#1()"      (eikonal.eclector.reader:no-elements-found)               #())
          ("#1(1 2)"   (eikonal.eclector.reader:too-many-elements)               #(1))

          ;; Recover from errors in SHARPSIGN-BACKSLASH
          ("#\\"         (eikonal.eclector.reader:end-of-input-after-backslash)                   #\?)
          ("#\\a\\"      (eikonal.eclector.reader:unterminated-single-escape-in-character-name)   #\a)
          ("#\\a|"       (eikonal.eclector.reader:unterminated-multiple-escape-in-character-name) #\a)
          ("#\\Return\\" (eikonal.eclector.reader:unterminated-single-escape-in-character-name)   #\Return)
          ("#\\Return|"  (eikonal.eclector.reader:unterminated-multiple-escape-in-character-name) #\Return)
          ("#\\Nosuch"   (eikonal.eclector.reader:unknown-character-name)                         #\?)
          ("#\\Nosuch\\" (eikonal.eclector.reader:unterminated-single-escape-in-character-name
                          eikonal.eclector.reader:unknown-character-name)
                                                                                          #\?)

          ("#1\\a"       (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored)         #\a)

          ;; Recover from errors in READ-RATIONAL.
          ("#b"      (eikonal.eclector.reader:end-of-input-before-digit)                   1)
          ("#b)"     (eikonal.eclector.reader:digit-expected)                              #b0     2)
          ("#b|"     (eikonal.eclector.reader:digit-expected)                              #b0     2)
          ("#b121"   (eikonal.eclector.reader:digit-expected)                              #b111)
          ("#b1/"    (eikonal.eclector.reader:end-of-input-before-digit)                   #b1/1)
          ("#b1/)"   (eikonal.eclector.reader:digit-expected)                              #b1     4)
          ("#b1/|"   (eikonal.eclector.reader:digit-expected)                              #b1     4)
          ("#b1/1|"  (eikonal.eclector.reader:digit-expected)                              #b1     5)
          ("#b1/121" (eikonal.eclector.reader:digit-expected)                              #b1/111 7)
          ("#b1/0"   (eikonal.eclector.reader:zero-denominator)                            #b1/1)

          ("#37rz"   (eikonal.eclector.reader:invalid-radix)                               35)
          ("#1rz"    (eikonal.eclector.reader:invalid-radix)                               35)

          ("#1b10"   (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored)      #b10)

          ("#rz"     (eikonal.eclector.reader:numeric-parameter-not-supplied-but-required) 35)

          ;; Recover from errors related to bit-vector literals
          ("#1*"   (eikonal.eclector.reader:no-elements-found) #*)
          ("#1*11" (eikonal.eclector.reader:too-many-elements) #*1)
          ("#*021" (eikonal.eclector.reader:digit-expected)    #*001)

          ;; Recover from block-comment-related errors
          ("#|"    (eikonal.eclector.reader:unterminated-block-comment)             nil)
          ("#|foo" (eikonal.eclector.reader:unterminated-block-comment)             nil)

          ("#1||#" (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored) nil)

          ;; Recover from errors related to SHARPSIGN-SINGLE-QUOTE
          ("#'"   (eikonal.eclector.reader:end-of-input-after-sharpsign-single-quote) nil)
          ("(#')" (eikonal.eclector.reader:object-must-follow-sharpsign-single-quote) (nil))

          ("#1'+" (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored)    (function +))

          ;; Recover from general array-related errors
          ("#2A"            (eikonal.eclector.reader:end-of-input-after-sharpsign-a)              #2A())
          ("(#2A)"          (eikonal.eclector.reader:object-must-follow-sharpsign-a)              (#2A()))
          ("#2A("           (eikonal.eclector.reader:unterminated-list)                           #2A())
          ("#2A(1)"         (eikonal.eclector.reader:read-object-type-error)                      #2A())
          ("#2A((1) (1 2))" (eikonal.eclector.reader:incorrect-initialization-length)             #2A())

          ("#A(1 2)"        (eikonal.eclector.reader:numeric-parameter-not-supplied-but-required) #0A(1 2))

          ;; Recover from errors related to uninterned symbols
          ("#::foo" (eikonal.eclector.reader:uninterned-symbol-must-not-contain-package-marker) #:|:|foo)
          ("#:foo:" (eikonal.eclector.reader:uninterned-symbol-must-not-contain-package-marker) #:foo|:|)
          ("#:fo\\" (eikonal.eclector.reader:unterminated-single-escape-in-symbol)              #:fo)
          ("#:fo|o" (eikonal.eclector.reader:unterminated-multiple-escape-in-symbol)            #:fo|o|)

          ("#1:foo" (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored)            #:foo)

          ;; Recover from complex-related errors
          ("#C"          (eikonal.eclector.reader:end-of-input-after-sharpsign-c)         #C(1 1))
          ("#C1"         (eikonal.eclector.reader:non-list-following-sharpsign-c)         #C(1 1))
          ("#C||"        (eikonal.eclector.reader:non-list-following-sharpsign-c)         #C(1 1))
          ("#C)"         (eikonal.eclector.reader:complex-parts-must-follow-sharpsign-c)  #C(1 1) 2)
          ("#C("         (eikonal.eclector.reader:end-of-input-before-complex-part)       #C(1 1))
          ("#C()"        (eikonal.eclector.reader:complex-part-expected)                  #C(1 1))
          ("#C(2"        (eikonal.eclector.reader:end-of-input-before-complex-part)       #C(2 1))
          ("#C(2)"       (eikonal.eclector.reader:complex-part-expected)                  #C(2 1))
          ("#C(2 3"      (eikonal.eclector.reader:unterminated-list)                      #C(2 3))
          ("#C(2 3 4)"   (eikonal.eclector.reader:too-many-complex-parts)                 #C(2 3))
          ("#C(2 3 4 5)" (eikonal.eclector.reader:too-many-complex-parts)                 #C(2 3))
          ("#C(. 2 3)"   (eikonal.eclector.reader:invalid-context-for-consing-dot)        #C(2 3))
          ("#C(2 . 3)"   (eikonal.eclector.reader:invalid-context-for-consing-dot)        #C(2 3))
          ("#C(2 3 .)"   (eikonal.eclector.reader:invalid-context-for-consing-dot)        #C(2 3))
          ("#C(2 3 . 4)" (eikonal.eclector.reader:invalid-context-for-consing-dot
                          eikonal.eclector.reader:too-many-complex-parts)
                                                                                  #C(2 3))
          ("#C(#\\a 2)"  (eikonal.eclector.reader:read-object-type-error)                 #C(1 2))

          ("#1C(2 3)"    (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored) #C(2 3))

          ;; Recover from structure-literal-related errors
          ("#S"            (eikonal.eclector.reader:end-of-input-after-sharpsign-s)                nil)
          ("#S1"           (eikonal.eclector.reader:non-list-following-sharpsign-s)                nil)
          ("#S1"           (eikonal.eclector.reader:non-list-following-sharpsign-s)                nil)
          ("#S)"           (eikonal.eclector.reader:structure-constructor-must-follow-sharpsign-s) nil 2)
          ("#S("           (eikonal.eclector.reader:end-of-input-before-structure-type-name)       nil)
          ("#S()"          (eikonal.eclector.reader:no-structure-type-name-found)                  nil)
          ("#S(.)"         (eikonal.eclector.reader:invalid-context-for-consing-dot
                            eikonal.eclector.reader:no-structure-type-name-found)
                                                                                           nil)
          ("#S(foo .)"     (eikonal.eclector.reader:invalid-context-for-consing-dot)               (foo))
          ("#S(1)"         (eikonal.eclector.reader:structure-type-name-is-not-a-symbol)           nil)
          ("#S(foo"        (eikonal.eclector.reader:end-of-input-before-slot-name)                 (foo))
          ("#S(foo 1)"     (eikonal.eclector.reader:slot-name-is-not-a-string-designator
                            eikonal.eclector.reader:no-slot-value-found)
                                                                                           (foo))
          ("#S(foo 1 2)"   (eikonal.eclector.reader:slot-name-is-not-a-string-designator)          (foo))
          ("#S(foo :bar"   (eikonal.eclector.reader:end-of-input-before-slot-value)                (foo))
          ("#S(foo :bar)"  (eikonal.eclector.reader:no-slot-value-found)                           (foo))
          ("#S(foo :bar 1" (eikonal.eclector.reader:end-of-input-before-slot-name)                 (foo :bar 1))

          ("#1S(foo)"      (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored)        (foo))

          ("#S#.'(1)"      (eikonal.eclector.reader:structure-type-name-is-not-a-symbol)           nil 8)

          ;; Recover from errors related to pathname literals
          ("#P"       (eikonal.eclector.reader:end-of-input-after-sharpsign-p)         #P".")
          ("(#P)"     (eikonal.eclector.reader:namestring-must-follow-sharpsign-p)     (#P"."))
          ("#P1"      (eikonal.eclector.reader:non-string-following-sharpsign-p)       #P".")

          ("#1P\".\"" (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored) #P".")

          ;; Recover from errors related to feature-expressions
          ("#+"               (eikonal.eclector.reader:end-of-input-after-sharpsign-plus-minus
                               eikonal.eclector.reader:end-of-input-after-feature-expression)
                                                                                                   nil)
          ("(#+)"             (eikonal.eclector.reader:feature-expression-must-follow-sharpsign-plus-minus
                               eikonal.eclector.reader:object-must-follow-feature-expression)
                                                                                                   (nil))
          ("#+(and)"          (eikonal.eclector.reader:end-of-input-after-feature-expression)              nil)
          ("(#+(and))"        (eikonal.eclector.reader:object-must-follow-feature-expression)              (nil))

          ("#+1 :foo"         (eikonal.eclector.reader:feature-expression-type-error)                      nil)
          ("#+(not a b) :foo" (eikonal.eclector.reader:single-feature-expected)                            nil)

          ("#1+(and) :foo"    (eikonal.eclector.reader:numeric-parameter-supplied-but-ignored)             :foo)

          ;; Recover from reference-related errors
          ("#1="         (eikonal.eclector.reader:end-of-input-after-sharpsign-equals)           nil)
          ("(#1=)"       (eikonal.eclector.reader:object-must-follow-sharpsign-equals)           (nil))
          ("(#1=1 #1=2)" (eikonal.eclector.reader:sharpsign-equals-label-defined-more-than-once) (1 2))
          ("#1=#1#"      (eikonal.eclector.reader:sharpsign-equals-only-refers-to-self)          nil)
          ("#=1"         (eikonal.eclector.reader:numeric-parameter-not-supplied-but-required)   1)

          ("#1#"         (eikonal.eclector.reader:sharpsign-sharpsign-undefined-label)           nil)
          ("##"          (eikonal.eclector.reader:numeric-parameter-not-supplied-but-required)   nil)

          ;; Recover from missing, undefined and invalid # sub-characters
          ("#"   (eikonal.eclector.reader:unterminated-dispatch-macro)    nil)
          ("#1"  (eikonal.eclector.reader:unterminated-dispatch-macro)    nil)
          ("#!"  (eikonal.eclector.readtable:unknown-macro-sub-character) nil)
          ("#1!" (eikonal.eclector.readtable:unknown-macro-sub-character) nil)
          ("#<"  (eikonal.eclector.reader:sharpsign-invalid)              nil)
          ("#1<" (eikonal.eclector.reader:sharpsign-invalid)              nil)

          ;; Multiple subsequent recoveries needed.
          ("(1 (2"     (eikonal.eclector.reader:unterminated-list
                        eikonal.eclector.reader:unterminated-list)
                                                            (1 (2)))
          ("(1 \"a"    (eikonal.eclector.reader:unterminated-string
                        eikonal.eclector.reader:unterminated-list)
                                                            (1 "a")))))

(test recover-from-invalid-float-format
  "Test recovering from invalid value of *READ-DEFAULT-FLOAT-FORMAT*."
  (let ((client (make-instance 'invalid-float-format-client)))
    (mapc (alexandria:rcurry
           #'do-recover-test-case
           (alexandria:rcurry #'read-with-context-and-client :client client))
          '(("1.0" (eikonal.eclector.reader:invalid-default-float-format) 1.0f0)
            ("1e0" (eikonal.eclector.reader:invalid-default-float-format) 1.0f0)))))

(test recover/package-problems
  "Test recovering form non-existing packages, symbols and similar problems."
  (labels ((check-restart (name)
             (let* ((restart (find-restart name))
                    (report (princ-to-string restart)))
               (is-false (alexandria:emptyp report))))
           (invoke-restart-interactively* (restart-name)
             ;; CCL prints a message about invoking the restart to
             ;; *ERROR-OUTPUT*.
             (let ((*error-output* (make-broadcast-stream)))
               (invoke-restart-interactively restart-name)))
           (invoke-with-input (restart-name input)
             (let* ((output (make-string-output-stream))
                    (*query-io* (make-two-way-stream
                                 (make-string-input-stream input) output)))
               (invoke-restart-interactively* restart-name)
               (is-false (alexandria:emptyp (get-output-stream-string output)))))
           (test-restart1 (input condition-type expected handler)
             (let ((result
                     (handler-bind
                         ((error (lambda (condition)
                                   (is-true (typep condition condition-type))
                                   (funcall handler))))
                       (eikonal.eclector.reader:read-from-string input))))
               (etypecase expected
                 (symbol
                  (is (eq expected result)))
                 (cons
                  (destructuring-bind (expected-package expected-name) expected
                    (is (string= expected-package
                                 (package-name (symbol-package result))))
                    (is (string= expected-name
                                 (symbol-name result))))))))
           (test-restart (input condition-type expected handler1 handler2)
             (test-restart1 input condition-type expected handler1)
             (test-restart1 input condition-type expected handler2)))
    ;; For PACKAGE-DOES-NOT-EXIST, invoke USE-VALUE restart.
    (test-restart
     "no-such-package::symbol" 'eikonal.eclector.reader:package-does-not-exist 'cl:symbol
     (lambda ()
       (check-restart 'use-value)
       (invoke-restart 'use-value 'cl:symbol))
     (lambda ()
       (invoke-with-input 'use-value "cl:symbol")))
    ;; For PACKAGE-DOES-NOT-EXIST, invoke USE-PACKAGE restart.
    (test-restart
     "no-such-package::symbol" 'eikonal.eclector.reader:package-does-not-exist 'cl:symbol
     (lambda ()
       (check-restart 'use-package)
       (invoke-restart 'use-package (find-package '#:cl)))
     (lambda ()
       (invoke-with-input 'use-package "CL")))
    ;; For SYMBOL-DOES-NOT-EXIST, invoke USE-VALUE restart.
    (test-restart
     "eikonal.eclector.reader.test:no-such-symbol" 'eikonal.eclector.reader:symbol-does-not-exist
     'cl:symbol
     (lambda ()
       (check-restart 'use-value)
       (invoke-restart 'use-value 'cl:symbol))
     (lambda ()
       (invoke-with-input 'use-value "cl:symbol")))
    (test-restart1
     "eikonal.eclector.reader.test:no-such-symbol" 'eikonal.eclector.reader:symbol-does-not-exist
     '("ECLECTOR.READER.TEST" "NO-SUCH-SYMBOL")
     (lambda ()
       (check-restart 'intern)
       (invoke-restart 'intern)))
    (multiple-value-bind (symbol status)
        (find-symbol "NO-SUCH-SYMBOL" "EIKONAL.ECLECTOR.READER.TEST")
      (is (eq :internal status))
      (unintern symbol (symbol-package symbol)))
    ;; For SYMBOL-IS-NOT-EXTERNAL, invoke USE-VALUE restart.
    (test-restart
     "eikonal.eclector.reader.test:test-restart" 'eikonal.eclector.reader:symbol-is-not-external
     'cl:symbol
     (lambda ()
       (check-restart 'use-value)
       (invoke-restart 'use-value 'cl:symbol))
     (lambda ()
       (invoke-with-input 'use-value "cl:symbol")))
    ;; For SYMBOL-IS-NOT-EXTERNAL, invoke USE-ANYWAY restart.
    (test-restart
     "eikonal.eclector.reader.test:test-restart" 'eikonal.eclector.reader:symbol-is-not-external
     'test-restart
     (lambda ()
       (check-restart 'eikonal.eclector.reader::use-anyway)
       (invoke-restart 'eikonal.eclector.reader::use-anyway))
     (lambda ()
       (invoke-restart-interactively* 'eikonal.eclector.reader::use-anyway)))))
