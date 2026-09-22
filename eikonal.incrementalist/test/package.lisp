(cl:defpackage #:eikonal.incrementalist.test 
  (:use
   #:cl)

  (:local-nicknames
   (#:a   #:alexandria)

   (#:inc #:eikonal.incrementalist)
   (#:dep #:eikonal.incrementalist.dependencies))

  (:import-from #:fiveam
   #:def-suite
   #:def-suite*
   #:in-suite
   #:test
   #:is
   #:is-true
   #:is-false
   #:signals
   #:finishes)

  (:export
   #:run-tests))

(cl:in-package #:eikonal.incrementalist.test)

(def-suite :incrementalist)

(defun run-tests ()
  (fiveam:run! :incrementalist))
