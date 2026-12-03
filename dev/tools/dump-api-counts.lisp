;;; G7：把 API 分层/导出数写成生成物 documentation/api-counts.sexp。
;;;
;;;   make api-counts
;;;
;;; 文档（api-stability.md）只指向这个文件，不再手抄数字。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t))

(let* ((root (uiop:pathname-parent-directory-pathname
              (uiop:pathname-parent-directory-pathname
               (uiop:pathname-directory-pathname *load-truename*))))
       (out (merge-pathnames "documentation/api-counts.sexp" root))
       (surface eikonal.api::*api-surface*)
       (counts (loop for (layer . symbols) in surface
                     collect (cons layer (length symbols))))
       (exported (loop for symbol being the external-symbols of (find-package "EIKONAL.API")
                       count symbol))
       (layered (reduce #'+ counts :key #'cdr)))
  (assert (= layered exported) () "分层数 ~d != 导出数 ~d" layered exported)
  (with-open-file (stream out :direction :output :if-exists :supersede
                              :external-format :utf-8)
    (format stream "(:format 1~% :surface-version ~d~%"
            eikonal.api::+api-surface-version+)
    (dolist (entry counts)
      (format stream " :~(~a~) ~d~%" (car entry) (cdr entry)))
    (format stream " :exported ~d)~%" exported))
  (format t "~&@@@ API-COUNTS-WRITTEN ~a~%" (namestring out))
  (format t "~&surface=~d exported=~d stable=~d experimental=~d internal=~d~%"
          eikonal.api::+api-surface-version+ exported
          (cdr (assoc :stable counts))
          (cdr (assoc :experimental counts))
          (cdr (assoc :internal counts))))
