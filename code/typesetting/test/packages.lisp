;;; typesetting 测试包与 fiveam suite。
(defpackage #:eikonal.typesetting.tests
  (:use #:common-lisp #:fiveam #:eikonal.typesetting)
  (:export #:run-typesetting-tests))

(in-package #:eikonal.typesetting.tests)

(def-suite :typesetting :description "eikonal.typesetting: text layout kernel")

(defun run-typesetting-tests ()
  (let ((results (5am:run :typesetting)))
    (5am:explain! results)
    (5am:results-status results)))
