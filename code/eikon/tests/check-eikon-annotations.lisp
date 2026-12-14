;;; PF2 G2：`.eikon` 页面里的 document 注解写→读（eikonal.eikon 端到端）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image"))
(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-eikon-annotations/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "annotated.eikon" *dir*))

(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-text-run "bc")
                               (eikonal.document:make-text-run "d"))
                  :path *path*))
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position 1 0)
                    (eikonal.document:make-document-position 1 2)
                    (list :text-style :strong :custom "kept"))))
  (eikonal.document:document-add-annotation document annotation)
  (with-open-file (out *path* :direction :output :if-exists :supersede
                             :if-does-not-exist :create
                             :external-format :utf-8)
    (eikonal.eikon:write-eikon-document-to-stream document out))
  (let* ((text (uiop:read-file-string *path* :external-format :utf-8))
         (loaded (eikonal.eikon:eikon-document-load *path*))
         (restored (first (eikonal.document:document-annotations loaded))))
    (check "页面文件含 (annotations 段"
           (and (search "(annotations" text) t))
    (check "正文与节点数不变"
           (and (string= "abcd" (eikonal.document:document-plain-text loaded))
                (= 3 (eikonal.document:document-node-count loaded))))
    (check "注解起点/终点往返"
           (and (equal '(1) (coerce (eikonal.document:document-position-path
                                     (eikonal.document:annotation-start restored))
                                    'list))
                (= 0 (eikonal.document:document-position-offset
                      (eikonal.document:annotation-start restored)))
                (= 2 (eikonal.document:document-position-offset
                      (eikonal.document:annotation-end restored)))))
    (check "注解属性往返"
           (equal (list :text-style :strong :custom "kept")
                  (eikonal.document:annotation-attributes restored)))))

(report-audit :label "eikon annotations")
