;;; 审计：BK1 P4 书级 bibliography（页头字段 → 每书数据库 → 引用解析）。
;;;
;;;   sbcl --non-interactive --load check-eikon-bibliography.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.ebib.page"))

(defparameter *dir* (merge-pathnames "_eikon-bibliography/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-bib (name key author year title)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (format out "@book{~a,~%  author = {~a},~%  title = {~a},~%  year = {~a}~%}~%"
              key author title year))
    path))

(defun make-book (name bib key)
  (let* ((path (merge-pathnames name *dir*))
         (document
           (eikonal.eikon:make-eikon-document
            :nodes (list (eikonal.editor.api:make-inline-object
                          (eikonal.ebib.page:make-citation :keys (list key)))
                         (eikonal.editor.api:make-block :bibliography '())
                         (eikonal.editor.api:make-inline-object
                          (eikonal.eikon:reference
                           (format nil "cite/~a" key))))
            :path path
            :fields (list (cons "eikonal-bibliography" (file-namestring bib))
                          (cons "eikonal-style" "generic")))))
    (eikonal.eikon:eikon-document-save document path)
    path))

(write-bib "refs.bib" "knuth1984" "Donald Knuth" "1984" "The TeXbook")
(write-bib "refs2.bib" "lamport1994" "Leslie Lamport" "1994" "LaTeX")
(defparameter *book1* (make-book "book1.eikon" (merge-pathnames "refs.bib" *dir*)
                                 "knuth1984"))
(defparameter *book2* (make-book "book2.eikon" (merge-pathnames "refs2.bib" *dir*)
                                 "lamport1994"))

(let* ((document (eikonal.eikon:eikon-document-load *book1*))
       (summary (eikonal.eikon:eikon-document-citation-summary document))
       (database (eikonal.eikon:eikon-document-bibliography-database document)))
  (check "页头 bibliography 字段可读"
         (string= "refs.bib"
                  (eikonal.eikon:eikon-document-bibliography-field document)))
  (check "打开页面建立书级数据库（不改全局默认库）"
         (not (null database)))
  (check "引用 key 在书级 bibliography 下能解析"
         (and (equal '("knuth1984") (getf summary :keys))
              (null (getf summary :missing))
              (string= "Knuth 1984"
                       (eikonal.eikon:eikon-citation-label
                        "knuth1984" database))))
  (let* ((index (eikonal.eikon:eikon-document-reference-index document))
         (bib (find :bibliography
                    (coerce (eikonal.document:document-nodes document) 'list)
                    :key (lambda (node)
                           (and (typep node 'eikonal.document:block)
                                (eikonal.document:node-block-kind node)))))
         (ref (find-if (lambda (object)
                         (typep object 'eikonal.eikon:document-reference))
                       (eikonal.document:document-objects document))))
    (check "打开页面后索引不再 :no-database"
           (null (eikonal.eikon:document-reference-index-unresolved index))
           (format nil "~s" (eikonal.eikon:document-reference-index-unresolved index)))
    (check "书目块用书级数据库取到标题"
           (search "The TeXbook" (eikonal.document:node-plain-text bib))
           (format nil "~s" (eikonal.document:node-plain-text bib)))
    (check "cite/<key> 引用显示 author-year"
           (equal (eikonal.eikon:document-reference-display-text
                   ref :document document)
                  "Knuth 1984")))
  ;; 再开一本不同 .bib 的书：第一本的数据库/解析不受影响。
  (let* ((second (eikonal.eikon:eikon-document-load *book2*))
         (second-summary (eikonal.eikon:eikon-document-citation-summary second))
         (first-again (eikonal.eikon:eikon-document-citation-summary document)))
    (check "第二本书解析自己的 key"
           (and (equal '("lamport1994") (getf second-summary :keys))
                (null (getf second-summary :missing))))
    (check "第一本书的引用仍解析自己的 key"
           (null (getf first-again :missing)))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "书级 bibliography")
  (uiop:quit 1))
(uiop:quit 0)
