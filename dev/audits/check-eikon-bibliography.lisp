;;; 审计：BK1 P4 书级 bibliography（页头字段 → ebib 会话 → 引用解析）。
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

(defparameter *bib* (merge-pathnames "refs.bib" *dir*))
(with-open-file (out *bib* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-string
   "@book{knuth1984,
  author = {Donald Knuth},
  title = {The TeXbook},
  year = {1984}
}
" out))

(defparameter *page*
  (let* ((document
           (eikonal.eikon:make-eikon-document
            :nodes (list (eikonal.editor.api:make-inline-object
                          (eikonal.ebib.page:make-citation :keys '("knuth1984"))))
            :path (merge-pathnames "book.eikon" *dir*)
            :fields '(("eikonal-bibliography" . "refs.bib")
                      ("eikonal-style" . "generic"))))
         (path (merge-pathnames "book.eikon" *dir*)))
    (eikonal.eikon:eikon-document-save document path)
    path))

(let ((eikonal.eikon::*eikon-auto-load-includes* nil))
  (let* ((document (eikonal.eikon:eikon-document-load *page*))
         (summary (eikonal.eikon:eikon-document-citation-summary document)))
    (check "页头 bibliography 字段可读"
           (string= "refs.bib"
                    (eikonal.eikon:eikon-document-bibliography-field document)))
    (check "打开页面自动把 .bib 装进 ebib 会话"
           (let ((database (find-symbol "*DEFAULT-DATABASE*" "EBIB")))
             (and database
                  (not (null (symbol-value database))))))
    (check "引用 key 在书级 bibliography 下能解析"
           (and (equal '("knuth1984") (getf summary :keys))
                (null (getf summary :missing))
                (string= "Knuth 1984"
                         (eikonal.eikon:eikon-citation-label "knuth1984"))))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "书级 bibliography")
  (uiop:quit 1))
(uiop:quit 0)
