(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun make-doc ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "first")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "second"))))

(let* ((document (make-doc))
       (layout1 (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics) :width 100))
       (line1 (aref (eikonal.typesetting:layout-lines layout1) 0))
       (boxes1 (eikonal.typesetting:line-box-boxes line1)))
  ;; 只给第二段加注解：第一段的段缓存应该仍然命中（boxes 共享）。
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 2 0)
    (eikonal.document:make-document-position 2 3)
    '(:bold t)))
  (let* ((layout2 (eikonal.typesetting:typeset-document
                   document (eikonal.typesetting:make-fixed-metrics) :width 100))
         (line2 (aref (eikonal.typesetting:layout-lines layout2) 0))
         (boxes2 (eikonal.typesetting:line-box-boxes line2)))
    (check "只改第二段注解时第一段缓存仍命中"
           (eq boxes1 boxes2)))
  ;; 给第一段加注解：第一段必须重排。
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:make-document-position 0 5)
    '(:italic t)))
  (let* ((layout3 (eikonal.typesetting:typeset-document
                   document (eikonal.typesetting:make-fixed-metrics) :width 100))
         (line3 (aref (eikonal.typesetting:layout-lines layout3) 0))
         (boxes3 (eikonal.typesetting:line-box-boxes line3)))
    (check "改第一段注解时第一段重排"
           (not (eq boxes1 boxes3)))))

(report-audit :label "段注解缓存")
