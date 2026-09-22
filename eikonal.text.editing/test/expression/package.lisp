;;;; package.lisp --- Package definition for tests of the expression module.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:defpackage #:eikonal.text.editing.expression.test 
  (:use
   #:cl)

  (:local-nicknames
   (#:c #:eikonal.cluffer)
   (#:e #:eikonal.text.editing)
   (#:x #:eikonal.text.editing.expression))

  (:import-from #:fiveam
   #:def-suite*
   #:test)

  (:import-from #:eikonal.text.editing.test
   #:buffer-string
   #:operation-cases))
