;;; eikonal.theorem provider checks: page syntax, numbering, prefix, round-trip
;;; and LaTeX export.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.theorem.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.theorem")
  (ql:quickload "eikonal.export/latex" :silent t))

(defparameter *dir* (merge-pathnames "eikonal-theorem-test/"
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
   (merge-pathnames "theorem-provider.eikon" *dir*)
   "(preamble :version 1 :requires (\"eikonal.theorem\") :style :generic)
(document
  (theorem (list \"Body A\") :title \"Title A\" :label \"thm/a\")
  (theorem (list \"Body B\") :label \"thm/b\")
  (lemma (list \"Body L\") :label \"lem/a\")
  (definition-block (list \"Body D\") :label \"def/a\")
  (proof (list \"Body P\")))"))

(let* ((document (eikonal.eikon:eikon-document-load *page-path*))
       (nodes (coerce (eikonal.document:document-nodes document) 'list))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (theorem-a (eikonal.eikon:cross-reference-entry-by-label index "thm/a"))
       (theorem-b (eikonal.eikon:cross-reference-entry-by-label index "thm/b"))
       (lemma (eikonal.eikon:cross-reference-entry-by-label index "lem/a"))
       (definition (eikonal.eikon:cross-reference-entry-by-label index "def/a")))
  (check "theorem provider 页面操作符构造 5 个 block"
         (and (= (length nodes) 5)
              (equal (mapcar (lambda (node)
                               (and (typep node 'eikonal.document:block)
                                    (eikonal.document:node-block-kind node)))
                             nodes)
                     '(:theorem :theorem :lemma :definition :proof)))
         (format nil "kinds=~s"
                 (mapcar (lambda (node)
                           (and (typep node 'eikonal.document:block)
                                (eikonal.document:node-block-kind node)))
                         nodes)))
  (check "theorem/lemma/definition 默认独立计数"
         (and theorem-a theorem-b lemma definition
              (equal (eikonal.eikon:cross-reference-entry-number theorem-a)
                     "Theorem 1")
              (equal (eikonal.eikon:cross-reference-entry-number theorem-b)
                     "Theorem 2")
              (equal (eikonal.eikon:cross-reference-entry-number lemma)
                     "Lemma 1")
              (equal (eikonal.eikon:cross-reference-entry-number definition)
                     "Definition 1"))
         (format nil "thm=~s/~s lemma=~s definition=~s"
                 (and theorem-a
                      (eikonal.eikon:cross-reference-entry-number theorem-a))
                 (and theorem-b
                      (eikonal.eikon:cross-reference-entry-number theorem-b))
                 (and lemma (eikonal.eikon:cross-reference-entry-number lemma))
                 (and definition
                      (eikonal.eikon:cross-reference-entry-number definition))))
  (let* ((layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics)
                  :width 600))
         (text (layout-text layout)))
    (check "theorem 前缀/标题进入版面"
           (and (search "Theorem 1." text)
                (search "Title A" text)
                (search "Theorem 2." text)
                (search "Lemma 1." text)
                (search "Definition 1." text)
                (search "Theorem 1.  Title A  Body A" text))
           text)
    (check "proof 无编号但有 Proof. 前缀"
           (and (search "Proof." text)
                (search "Proof.  Body P" text)
                (not (search "Proof. 1" text)))
           text))
  (eikonal.eikon:eikon-document-save document *page-path*)
  (let* ((saved (uiop:read-file-string *page-path* :external-format :utf-8))
         (reloaded (eikonal.eikon:eikon-document-load *page-path*))
         (node (eikonal.document:document-node-at reloaded 0)))
    (check "theorem provider 页面形式与 requires 保存"
           (and (search "eikonal.theorem" saved)
                (search "theorem" (string-downcase saved)))
           saved)
    (check "theorem provider 页面重新载入保留 block 属性"
           (and (typep node 'eikonal.document:block)
                (eq (eikonal.document:node-block-kind node) :theorem)
                (equal (getf (eikonal.document:node-attributes node) :title)
                       "Title A")
                (equal (getf (eikonal.document:node-attributes node) :label)
                       "thm/a")
                (search "Body A" (eikonal.document:node-plain-text node)))
           (format nil "node=~s" node)))
  ;; The provider exports a heading-like bold label and the body via the LaTeX
  ;; block-export hook.
  (let* ((out-dir (merge-pathnames "latex/" *dir*))
         (paths (progn
                  (ensure-directories-exist out-dir)
                  (eikonal.export:export-document document out-dir
                                                  :format :latex
                                                  :basename "theorem"))))
    (declare (ignore paths))
    (let ((text (uiop:read-file-string
                 (merge-pathnames "theorem.tex" out-dir)
                 :external-format :utf-8)))
      (check "theorem provider LaTeX 导出标签与正文"
             (and (search "\\textbf{Theorem 1.  Title A}" text)
                  (search "Proof." text)
                  (search "Body A" text))
             text))))

(format t "~&@@@ THEOREM-PROVIDER：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
