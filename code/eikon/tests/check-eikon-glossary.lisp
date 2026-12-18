;;; eikonal.glossary provider checks: semantic glossary blocks, term prefixes,
;;; page round-trip and LaTeX description list.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.glossary.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.glossary")
  (ql:quickload "eikonal.export/latex" :silent t))

(defparameter *dir* (merge-pathnames "eikonal-glossary-test/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun layout-text (layout)
  (let ((pieces '()))
    (labels ((walk (box)
               (cond
                 ((typep box 'eikonal.typesetting:text-box)
                  (push (eikonal.typesetting:text-box-string box) pieces))
                 ((typep box 'eikonal.typesetting:block-box)
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:line-box)
                  (dolist (child (eikonal.typesetting:line-box-boxes box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:hbox)
                  (dolist (child (eikonal.typesetting:hbox-children box))
                    (walk child)))
                 (t nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            do (walk line)))
    (apply #'concatenate 'string (nreverse pieces))))

(defparameter *page-path*
  (write-file
   (merge-pathnames "glossary.eikon" *dir*)
   "(preamble :version 1 :requires (\"eikonal.glossary\") :style :generic)
(document
  (glossary (list
    (glossary-entry \"Term A\" (list \"Definition A\"))
    (glossary-entry \"Term B\" (list \"Definition B\")))))"))

(let* ((document (eikonal.eikon:eikon-document-load *page-path*))
       (glossary (eikonal.document:document-node-at document 0))
       (entries (coerce (eikonal.document:node-children glossary) 'list)))
  (check "glossary/glossary-entry 页面操作符构造语义块"
         (and (eq (eikonal.document:node-block-kind glossary) :glossary)
              (= (length entries) 2)
              (every (lambda (entry)
                       (and (eq (eikonal.document:node-block-kind entry)
                                :glossary-entry)
                            (eikonal.document:node-attributes entry)))
                     entries))
         (format nil "entries=~s" (length entries)))
  (check "glossary-entry 保存 term 属性"
         (equal (mapcar (lambda (entry)
                          (getf (eikonal.document:node-attributes entry)
                                :term))
                        entries)
                '("Term A" "Term B")))
  (let ((layout (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics)
                 :width 600)))
    (let ((text (layout-text layout)))
      (check "glossary-entry 的 term 进入版面（Definition A/B）"
             (and (search "Term A" text)
                  (search "Definition A" text)
                  (search "Term B" text)
                  (search "Definition B" text))
             text)))
  (eikonal.eikon:eikon-document-save document *page-path*)
  (let* ((saved (uiop:read-file-string *page-path* :external-format :utf-8))
         (reloaded (eikonal.eikon:eikon-document-load *page-path*))
         (glossary2 (eikonal.document:document-node-at reloaded 0))
         (entries2 (coerce (eikonal.document:node-children glossary2)
                           'list)))
    (check "glossary 页面保存 provider 形式与 requires"
           (and (search "eikonal.glossary" saved)
                (search "glossary-entry" (string-downcase saved)))
           saved)
    (check "glossary 重新载入保留条目 term"
           (equal (mapcar (lambda (entry)
                            (getf (eikonal.document:node-attributes entry)
                                  :term))
                          entries2)
                  '("Term A" "Term B"))))
  (let* ((out-dir (merge-pathnames "latex/" *dir*))
         (paths (progn
                  (ensure-directories-exist out-dir)
                  (eikonal.export:export-document document out-dir
                                                  :format :latex
                                                  :basename "glossary"))))
    (declare (ignore paths))
    (let ((text (uiop:read-file-string
                 (merge-pathnames "glossary.tex" out-dir)
                 :external-format :utf-8)))
      (check "glossary LaTeX 导出 description 与条目"
             (and (search "\\begin{description}" text)
                  (search "\\item[Term A]" text)
                  (search "Definition A" text)
                  (search "\\item[Term B]" text)
                  (search "Definition B" text))
             text))))

(format t "~&@@@ GLOSSARY-PROVIDER：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
