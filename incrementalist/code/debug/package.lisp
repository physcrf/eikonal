(cl:defpackage #:eikonal.incrementalist.debug 
   (:use
    #:cl)

   (:shadow
    #:log)

   (:export
    #:*enabled-categories*
    #:log)

   #+incrementalist-debug
   (:export
    #:define-invariant))
