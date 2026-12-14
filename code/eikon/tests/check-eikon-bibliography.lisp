;;; NL1.6: 页头 `eikonal-bibliography` 指向原生 .ebib。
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
  (asdf:load-system "eikonal.image")
  ;; 页头 .ebib 支持由 ebib 核心提供；eikon 本身对 ebib 是惰性依赖。
  (asdf:load-system "eikonal.ebib.page"))
(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikon-ebib-bibliography/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *ebib-path* (merge-pathnames "refs.ebib" *dir*))
(defparameter *page-path* (merge-pathnames "book.eikon" *dir*))

(let ((library (ebib.native:make-library :name "refs")))
  (dolist (spec '(("knuth1984" "Knuth, Donald E." "1984")
                  ("lamport1994" "Lamport, Leslie" "1994")))
    (ebib.native:add-entry library :key (first spec) :type "article"
                           :fields (list (cons "author" (second spec))
                                         (cons "year" (third spec)))))
  (ebib.native:save-library library :path *ebib-path*))

(let ((document (eikonal.eikon:make-eikon-document
                 :path *page-path*
                 :nodes (list (eikonal.document:make-text-run "bibliography")))))
  (setf (eikonal.eikon:eikon-document-field
         document "eikonal-bibliography")
        "refs.ebib")
  (let ((database (eikonal.eikon:eikon-load-document-bibliography document)))
    (check "页头 .ebib 建出 database" (not (null database)))
    (check "页头 .ebib 条目可查"
           (let ((entry (ebib:find-entry database "knuth1984")))
             (and entry
                  (string= "Knuth, Donald E." (ebib:entry-author entry))
                  (string= "1984" (ebib:entry-year entry)))))
    (check "页头 .ebib 标记为原生库"
           (ebib:bib-file-native-library
            (first (ebib:database-files database))))
    (check "页头 .ebib 保留 corpus 两篇"
           (= 2 (length (ebib:all-entries database))))))

(report-audit)
(sb-ext:exit :code (if (zerop cl-user::*failures*) 0 1) :abort t)
