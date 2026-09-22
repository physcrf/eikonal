(cl:in-package #:eikonal.spell.test)

(fiveam:def-suite* :spell.dictionary
  :in :spell)

(test dictionary.lookup
  "Make sure that `lookup' behaves correctly for an empty dictionary."
  (let ((dictionary (make-instance 'eikonal.spell::dictionary)))
    (is (equal '() (eikonal.spell:lookup "" dictionary)))
    (is (equal '() (eikonal.spell:lookup "no-such-word" dictionary)))))

(test dictionary.insert
  "Make sure that an attempt to insert into a compact dictionary signals
an error."
  (let ((dictionary eikonal.spell::*english-dictionary*)
        (word       (eikonal.spell::make-word "some-word" :noun "some-word")))
    (signals error (eikonal.spell:insert word "word" dictionary))))

(test dictionary.print
  "Make sure that instances of the `dictionary' class can be printed."
  (let ((dictionary (make-instance 'eikonal.spell::dictionary)))
    (is-true (search "0 entries" (princ-to-string  dictionary))))
  (let ((dictionary eikonal.spell::*english-dictionary*))
    (is-false (a:emptyp (princ-to-string dictionary)))))
