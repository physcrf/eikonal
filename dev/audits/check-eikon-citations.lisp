;;; 审计：BK1 P4 书内引用汇总与 LaTeX \cite/参考文献。
;;;
;;;   sbcl --non-interactive --load check-eikon-citations.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.ebib.page"))

(defparameter *dir* (merge-pathnames "_eikon-citations/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(let* ((citation (eikonal.ebib.page:make-citation
                  :keys '("knuth1984" "lamport1994")))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.editor.api:make-block
                                :heading (list (eikonal.editor.api:make-text-run "Cites"))
                                :attributes '(:heading-level 1))
                               (eikonal.editor.api:make-inline-object citation)
                               (eikonal.editor.api:make-block
                                :paragraph
                                (list (eikonal.editor.api:make-text-run "text"))))))
       (summary (eikonal.eikon:eikon-document-citation-summary document)))
  (check "汇总 keys 顺序与次数"
         (and (equal '("knuth1984" "lamport1994") (getf summary :keys))
              (equal '(("knuth1984" . 1) ("lamport1994" . 1))
                     (getf summary :counts)))
         (format nil "~s" summary))
  (check "没有数据库时两个 key 都标缺失"
         (equal '("knuth1984" "lamport1994") (getf summary :missing)))
  (let* ((paths (eikonal.eikon:eikon-export-latex document *dir* :basename "cites"))
         (text (and paths (uiop:read-file-string (first paths)))))
    (check "导出 \\cite{keys}"
           (and text (search "\\cite{knuth1984,lamport1994}" text)))
    (check "导出参考文献 \\bibitem"
           (and text (search "\\begin{thebibliography}{99}" text)
                (search "\\bibitem{knuth1984}" text)
                (search "\\bibitem{lamport1994}" text)))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "引用汇总")
  (uiop:quit 1))
(uiop:quit 0)
