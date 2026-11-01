;;; 审计：包退役时按登记包摘掉 document-format。
;;;
;;;   sbcl --non-interactive --load check-document-format-retire.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(let* ((format (eikonal.base:register-document-format
                :audit-retire-format
                :types "audit-retire-format"
                :reader (lambda (path) (declare (ignore path)) nil)
                :writer (lambda (document stream)
                          (declare (ignore document stream))
                          nil)))
       (owner (eikonal.base:document-format-package format)))
  (check "document-format 记下了登记包"
         (equal owner (package-name *package*))
         (format nil "owner=~s" owner))
  (check "按包退役摘掉格式"
         (and (= 1 (eikonal.base:unregister-document-formats-for-package owner))
              (null (eikonal.base:document-format-for-type
                     "audit-retire-format")))))

(report-audit :label "document-format 退役")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-FORMAT-RETIRE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-FORMAT-RETIRE-FAILED~%") (uiop:quit 1)))
