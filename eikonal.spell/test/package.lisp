(cl:defpackage #:eikonal.spell.test 
  (:use
   #:cl)

  (:local-nicknames
   (#:a #:alexandria))

  (:import-from #:fiveam
   #:test
   #:is
   #:is-true
   #:is-false
   #:signals)

  (:export
   #:run-tests))

(cl:in-package #:eikonal.spell.test)

(fiveam:def-suite :spell)

(defun run-tests ()
  (fiveam:run! :spell))
