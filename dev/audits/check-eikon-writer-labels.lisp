;;; 审计：逐元素写页面时不能给每个元素重复 #1= 标签（quapi.eikon 空页回归）。
;;;
;;;   sbcl --non-interactive --load check-eikon-writer-labels.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (ql:quickload "eikonal.math" :silent t))

(defparameter *dir* (merge-pathnames "_eikon-writer-labels/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "two.eikon" *dir*))

(let* ((shared (copy-seq "'"))
       (formula (lambda ()
                  (eikonal.math:make-math-formula
                   (eikonal.math:seq (eikonal.math:rprime
                                      (eikonal.math:var "a") shared)))))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.editor.api:make-inline-object (funcall formula))
                               (eikonal.editor.api:make-inline-object (funcall formula))))))
  (eikonal.eikon:eikon-document-save document *path*)
  (let ((text (uiop:read-file-string *path* :external-format :utf-8)))
    (check "页面文件不出现重复 #1= 标签"
           (null (search "#1=" text))
           (format nil "~s" (and (search "#1=" text)
                                 (subseq text (max 0 (- (search "#1=" text) 30))
                                         (min (length text) (+ (search "#1=" text) 60)))))))
  (let ((reloaded (eikonal.file-io:tree-document-load *path*)))
    (check "含共享字符串的两条公式能重新打开"
           (= 2 (eikonal.document:document-node-count reloaded)))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "writer labels")
  (uiop:quit 1))
