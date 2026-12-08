(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.conditions" :silent t)
  (asdf:load-system "eikonal.document"))

(let ((c (eikonal.conditions:clear-error-inbox)))
  (declare (ignore c)))
(let ((c (eikonal.conditions:clear-noted-errors)))
  (declare (ignore c)))

(eikonal.conditions:with-noted-errors ("b9-site")
  (error "boom-1"))
(let ((entries (eikonal.conditions:error-inbox)))
  (format t "~&after 1: count=~d entries=~d backtrace=~a~%"
          (eikonal.conditions:error-inbox-count) (length entries)
          (not (null (getf (first entries) :backtrace))))
  (assert (= 1 (length entries)))
  (assert (string= "b9-site" (getf (first entries) :context)))
  (assert (search "boom-1" (getf (first entries) :message)))
  (assert (getf (first entries) :backtrace)))

(eikonal.conditions:with-noted-errors ("b9-site")
  (error "boom-2"))
(let ((entries (eikonal.conditions:error-inbox)))
  (format t "~&after 2: count=~d newest=~a backtrace-2=~a~%"
          (length entries)
          (getf (first entries) :message)
          (not (null (getf (first entries) :backtrace))))
  (assert (= 2 (length entries)))
  (assert (search "boom-2" (getf (first entries) :message))))

;; Bounded.
(dotimes (i 60)
  (eikonal.conditions:note-error-once (format nil "site-~d" i)
                                      (make-condition 'simple-error
                                                      :format-control "err ~d"
                                                      :format-arguments (list i))))
(format t "~&bounded: count=~d limit=~d~%"
        (eikonal.conditions:error-inbox-count)
        eikonal.conditions:*error-inbox-limit*)
(assert (= eikonal.conditions:*error-inbox-limit*
           (eikonal.conditions:error-inbox-count)))

(let ((cleared (eikonal.conditions:clear-error-inbox)))
  (format t "~&cleared=~d count=~d~%" cleared
          (eikonal.conditions:error-inbox-count))
  (assert (= 0 (eikonal.conditions:error-inbox-count))))

;;; V2c：真正的 bug 分类穿透 with-noted-errors，不被降级成 NIL。
(let ((invariant (make-condition 'eikonal.document:document-invariant-error
                                 :document nil :check "probe")))
  (assert (typep invariant 'eikonal.conditions:eikonal-bug))
  (assert (handler-case
              (eikonal.conditions:with-noted-errors ("v2c-invariant")
                (error invariant))
            (eikonal.conditions:eikonal-bug () t)))
  (assert (eq invariant
              (handler-case
                  (eikonal.conditions:with-noted-errors ("v2c-invariant")
                    (error invariant))
                (eikonal.conditions:eikonal-bug (condition) condition)))))

(let ((cross (make-condition 'eikonal.document:document-transaction-error
                             :document nil :active-document nil)))
  (assert (typep cross 'eikonal.conditions:eikonal-bug))
  (assert (handler-case
              (eikonal.conditions:with-noted-errors ("v2c-transaction")
                (error cross))
            (eikonal.conditions:eikonal-bug () t))))

;;; V2c 第三处：版面缓存键失配也是 eikonal-bug。
(asdf:load-system "eikonal.editor")
(assert (subtypep 'eikonal.editor.surface:document-surface-cache-mismatch
                  'eikonal.conditions:eikonal-bug))
(let ((mismatch (make-condition
                 'eikonal.editor.surface:document-surface-cache-mismatch
                 :document nil :expected 2 :actual 3)))
  (assert (typep mismatch 'eikonal.conditions:eikonal-bug))
  (assert (handler-case
              (eikonal.conditions:with-noted-errors ("v2c-cache")
                (error mismatch))
            (eikonal.conditions:eikonal-bug () t))))

(format t "~&@@@ B9-INBOX-PROBE-OK~%")
