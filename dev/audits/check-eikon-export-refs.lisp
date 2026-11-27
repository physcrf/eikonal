;;; 审计：引用/图/表的 LaTeX 投影（XR1 X5）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.ebib.page"))

(setf ebib:*default-database*
      (ebib:load-database
       (list (merge-pathnames "../../../eikonal.ebib/tests/fixtures/simple.bib"
                              (uiop:pathname-directory-pathname *load-truename*)))))

(defparameter *dir* (merge-pathnames "_eikon-export-refs/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun text (string)
  (eikonal.document:make-text-run string))

(defun heading (string label)
  (eikonal.document:make-block
   :heading (list (text string))
   :attributes (list :heading-level 1 :label label)))

(defun formula (label)
  (eikonal.math:make-math-formula
   (eikonal.math:seq (eikonal.math:var "a") #\= 1) :label label))

(defun table-block (caption label)
  (eikonal.document:make-block
   :table
   (list (eikonal.document:make-block
          :table-row
          (list (eikonal.document:make-block
                 :table-cell (list (text "cell"))))))
   :attributes (list :caption caption :label label)))

(defun cell (&rest children)
  (eikonal.document:make-block :table-cell children))

(defparameter *document*
  (eikonal.eikon:make-eikon-document
   :style (eikonal.eikon:find-eikon-style "generic")
   :style-name "generic"
   :nodes (list
           (heading "Chapter" "sec/one")
           (eikonal.document:make-inline-object (formula "eq/one"))
           (eikonal.document:make-inline-object
            (eikonal.eikon:cross-reference "eq/one"))
           (eikonal.document:make-inline-object
            (eikonal.eikon:figure "missing.png" :caption "Bands" :label "fig/one"))
           (table-block "Parameters" "tab/one")
           (eikonal.document:make-inline-object
            (eikonal.ebib.page:make-citation :keys '("knuth1984")))
           (eikonal.document:make-inline-object
            (eikonal.eikon:cross-reference "missing/none")))))

(defparameter *paths*
  (eikonal.eikon:eikon-export-latex *document* *dir* :basename "refs"))
(defparameter *tex* (uiop:read-file-string (first *paths*)))

(check "标题带 \\label{xr:...}"
       (and (search "\\section{Chapter}" *tex*)
            (search "\\label{xr:section-" *tex*)))
(check "display 公式用 equation* + 派生 tag + label"
       (and (search "\\begin{equation*}" *tex*)
            (search "\\tag{1}" *tex*)
            (search "\\label{xr:equation-" *tex*)))
(check "引用投影成字面号 + hyperref"
       (and (search "\\hyperref[xr:equation-" *tex*)
            (search "式 (1)" *tex*)))
(check "figure 环境/字面题注/label"
       (and (search "\\begin{figure}" *tex*)
            (search "\\includegraphics" *tex*)
            (search "\\caption*{图 1  Bands}" *tex*)
            (search "\\label{xr:figure-" *tex*)))
(check "table 环境/字面题注/label"
       (and (search "\\begin{table}" *tex*)
            (search "\\caption*{表 1  Parameters}" *tex*)
            (search "\\label{xr:table-" *tex*)))
(check "citation 是字面 + hyperlink，不用 \\cite"
       (and (search "\\hyperlink{bib:knuth1984}" *tex*)
            (search "Knuth 1984" *tex*)
            (not (search "\\cite{" *tex*))))
(check "参考文献块 \bibitem[标签]{key} + hypertarget + 标题"
       (and (search "\\bibitem[Knuth 1984]{knuth1984}" *tex*)
            (search "\\hypertarget{bib:knuth1984}" *tex*)
            (search "Literate Programming" *tex*)))
(check "导言区有 amsmath/caption"
       (and (search "\\usepackage{amsmath}" *tex*)
            (search "\\usepackage{caption}" *tex*)))
(check "悬空引用写警告注释"
       (search "% [undefined cross-reference missing/none]" *tex*))
(check "tex 里没有会话 identity 码"
       (not (or (search "#<" *tex*) (search "identity" *tex*))))

;;; 页内/导出的号一致：页内索引里的公式号就是 tag。
(let* ((index (eikonal.eikon:eikon-cross-reference-index *document*))
       (entry (eikonal.eikon:cross-reference-entry-by-label index "eq/one")))
  (check "页内公式号 = 导出 tag"
         (and entry
              (search (format nil "\\tag{~a}"
                              (eikonal.eikon:cross-reference-entry-number entry))
                      *tex*))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(report-audit :label "导出引用检查")
