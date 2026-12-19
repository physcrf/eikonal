;;; eikonal provider prefix checks: two providers loaded together must both keep
;;; their block prefixes (a method on the shared block class would replace the
;;; other provider's method).
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.theorem.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.thematic-index.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.glossary.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.theorem")
  (asdf:load-system "eikonal.thematic-index")
  (asdf:load-system "eikonal.glossary")
  (ql:quickload "eikonal.export/latex" :silent t))

(defparameter *dir* (merge-pathnames "eikonal-provider-prefixes-test/"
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
   (merge-pathnames "provider-prefixes.eikon" *dir*)
   "(preamble :version 1 :requires (\"eikonal.theorem\" \"eikonal.thematic-index\" \"eikonal.glossary\") :style :generic)
(document
  (theorem (list \"Theorem body\") :title \"A\" :label \"thm/a\")
  (proof (list \"Proof body\"))
  (glossary (list
    (glossary-entry \"Alpha\" (list \"First definition\"))
    (glossary-entry \"Beta\" (list \"Second definition\")))))"))

(let* ((document (eikonal.eikon:eikon-document-load *page-path*))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 600))
       (text (layout-text layout)))
  (check "两个 provider 的 block 前缀同时进入版面"
         (and (search "Theorem 1.  A" text)
              (search "Proof." text)
              (search "Alpha  First definition" text)
              (search "Beta  Second definition" text))
         text)
  (check "两个 provider 注册的 block 前缀均在注册表中"
         (and (eikonal.eikon:find-eikon-block-prefix :theorem)
              (eikonal.eikon:find-eikon-block-prefix :glossary-entry)))
  (let* ((saved-path (merge-pathnames "provider-prefixes-saved.eikon" *dir*)))
    (eikonal.eikon:eikon-document-save document saved-path)
    (let* ((reopened (eikonal.eikon:eikon-document-load saved-path))
           (text2 (layout-text
                    (eikonal.typesetting:typeset-document
                     reopened (eikonal.typesetting:make-fixed-metrics)
                     :width 600))))
      (check "组合页面保存重开后两个 provider 前缀仍在"
             (and (search "Theorem 1.  A" text2)
                  (search "Alpha  First definition" text2)
                  (search "Proof.  Proof body" text2))
             text2)))
  (let* ((out-dir (merge-pathnames "latex/" *dir*))
         (paths (progn
                  (ensure-directories-exist out-dir)
                  (eikonal.export:export-document document out-dir
                                                  :format :latex
                                                  :basename "providers"))))
    (declare (ignore paths))
    (let ((text (uiop:read-file-string
                 (merge-pathnames "providers.tex" out-dir)
                 :external-format :utf-8)))
      (check "组合页面 LaTeX 导出两个 provider 的标签与正文"
             (and (search "\\textbf{Theorem 1.  A}" text)
                  (search "Proof." text)
                  (search "\\begin{description}" text)
                  (search "\\item[Alpha]" text)
                  (search "First definition" text))
             text))))

(format t "~&@@@ PROVIDER-PREFIXES：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
