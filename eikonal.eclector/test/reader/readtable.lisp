(cl:in-package #:eikonal.eclector.reader.test)

(def-suite* :eclector.readtable-interaction
  :in :eclector)

(test read/readtable-interaction
  "Test for the interaction between READ and the readtable."
  (mapc
   (lambda (setup-cases)
     (destructuring-bind (setup &rest cases) setup-cases
       (do-stream-input-cases ((input length)
                               expected &optional (expected-position length)
                                                  (expected-length 1))
         (flet ((do-it ()
                  (let ((eikonal.eclector.reader:*readtable*
                          (funcall setup (eikonal.eclector.readtable:copy-readtable
                                          eikonal.eclector.reader:*readtable*))))
                    (with-stream (stream)
                      (eikonal.eclector.reader:read stream)))))
           (error-case (input expected expected-position expected-length)
             (error (do-it))
             (t (multiple-value-bind (result position) (do-it)
                  (expect "result"   (equal expected          result))
                  (expect "position" (eql   expected-position position))))))
         cases)))
   `(;; Change syntax of a character
     (,(lambda (readtable)
         (setf (eikonal.eclector.readtable:syntax-from-char #\7 readtable readtable) #\;)
         readtable)
      ("123456789" 123456 6)
      ("7~%123"    123    5))
     ;; And using the standard function
     (,(lambda (readtable)
         (eikonal.eclector.readtable:set-syntax-from-char #\7 #\; readtable readtable)
         readtable)
      ("123456789" 123456 6)
      ("7~%123"    123    5))
     ;; Change syntax from whitespace to (invalid) constituent
     (,(lambda (readtable)
         (setf (eikonal.eclector.readtable:syntax-from-char #\Space readtable readtable) #\A)
         readtable)
      (" "  eikonal.eclector.reader:invalid-constituent-character 0 1)
      ("b " eikonal.eclector.reader:invalid-constituent-character 1 1))
     ;; Change [ to the syntax of (. The left-parenthesis reader macro
     ;; is specified to read until a closing parenthesis (not some
     ;; "opposite" character of the character the reader macro
     ;; function was invoked with).
     (,(lambda (readtable)
         (eikonal.eclector.readtable:set-macro-character
          readtable #\[ (eikonal.eclector.readtable:get-macro-character readtable #\())
         readtable)
      ("[1 2)"   (1 2))
      ("[1 2]"   eikonal.eclector.reader:unterminated-list 5 0)
      ("#C[1 2)" #C(1 2))
      ("#C[1 2]" eikonal.eclector.reader:read-object-type-error 6 1))
     ;; To define a proper alternate list syntax, the combination of
     ;; using READ-DELIMITED-LIST for [ and copying ) for ] must be
     ;; used.
     (,(lambda (readtable)
         (eikonal.eclector.readtable:set-macro-character
          readtable #\] (eikonal.eclector.readtable:get-macro-character readtable #\)))
         (eikonal.eclector.readtable:set-macro-character
          readtable #\[ (lambda (stream char)
                          (declare (ignore char))
                          (eikonal.eclector.reader:read-delimited-list #\] stream t)))
         readtable)
      ("(1 2)"   (1 2))
      ("[1 2]"   (1 2))
      ("#C(1 2)" #C(1 2))
      ("#C[1 2]" #C(1 2))))))

(test peek-char/readtable-interaction
  "Test for the interaction between PEEK-CHAR and the readtable."
  (mapc
   (lambda (setup-input-expected)
     (destructuring-bind
         (setup input expected &optional (expected-position (length input)))
         setup-input-expected
       (flet ((do-it ()
                (let ((eikonal.eclector.reader:*readtable*
                        (funcall setup (eikonal.eclector.readtable:copy-readtable
                                        eikonal.eclector.reader:*readtable*))))
                  (with-input-from-string (stream input)
                    (values (eikonal.eclector.reader:peek-char t stream)
                            (file-position stream))))))
         (case expected
           (t
            (multiple-value-bind (result position) (do-it)
              (is (equal expected          result))
              (is (eql   expected-position position))))))))

   `(;; Default
     (,#'identity
      " x" #\x 1)
     ;; Change syntax of a #\Space
     (,(lambda (readtable)
         (setf (eikonal.eclector.readtable:syntax-from-char #\Space readtable readtable)
               :single-escape)
         readtable)
      " x" #\Space 0))))
