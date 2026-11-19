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

;;; 2026-11-19：退役关键字给一个告警窗口（跨仓链接没有版本协商，旧扩展不能硬崩）。

(let ((warned nil))
  (handler-bind ((warning (lambda (condition)
                            (setf warned t)
                            (muffle-warning condition))))
    (let ((format (eikonal.base:register-document-format
                   :audit-legacy-format
                   :types "audit-legacy-format"
                   :legacy t
                   :reader (lambda (path) (declare (ignore path)) nil)
                   :writer (lambda (document stream)
                             (declare (ignore document stream))
                             nil))))
      (check "退役关键字 :legacy 仍被接受，并给出 warning"
             (and format warned))
      (check "带 :legacy 登记的格式照常可查"
             (not (null (eikonal.base:document-format-for-type
                         "audit-legacy-format"))))
      (eikonal.base:unregister-document-format "audit-legacy-format"))))

(report-audit :label "document-format 退役")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-FORMAT-RETIRE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-FORMAT-RETIRE-FAILED~%") (uiop:quit 1)))
