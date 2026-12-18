;;; eikonal.glossary -- a small semantic definition-list provider example.
;;;
;;; GLOSSARY is a :glossary block containing :glossary-entry children.  Each
;;; entry carries its term in the :term attribute; the provider's typeset prefix
;;; renders the term in front of the definition and its LaTeX exporter emits a
;;; description list.

(cl:in-package #:eikonal.glossary)

(defun glossary (children)
  "Page operator: a glossary block containing GLOSSARY-ENTRY children."
  (eikonal.page:make-block-page :glossary children :attributes '()))

(defun glossary-entry (term children)
  "Page operator: a glossary entry with TERM and definition CHILDREN."
  (check-type term string)
  (eikonal.page:make-block-page
   :glossary-entry children
   :attributes (list :term term)))

(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'glossary
                                     :provider :eikonal.glossary
                                     :documentation "造一个术语表 block。")
  (eikonal.page:define-page-operator 'glossary-entry
                                     :provider :eikonal.glossary
                                     :documentation "造一个术语表条目。"))

(defun %write-glossary-page-form (element)
  `(glossary
    (list ,@(mapcar #'eikonal.page:element-form
                    (getf (rest element) :children)))))

(defun %write-glossary-entry-page-form (element)
  (let ((term (getf (getf (rest element) :attributes) :term)))
    `(glossary-entry
      ,term
      (list ,@(mapcar #'eikonal.page:element-form
                      (getf (rest element) :children))))))

(eval-when (:load-toplevel :execute)
  (eikonal.page:register-block-page-form-writer
   :glossary #'%write-glossary-page-form)
  (eikonal.page:register-block-page-form-writer
   :glossary-entry #'%write-glossary-entry-page-form))

(defmethod eikonal.typesetting:typeset-block-prefix :around
    ((node eikonal.document:block) context)
  (declare (ignore context))
  (if (eq (eikonal.document:node-block-kind node) :glossary-entry)
      (let* ((attributes (eikonal.document:node-attributes node))
             (term (or (getf attributes :term) "")))
        (if (plusp (length term))
            (concatenate 'string term "  ")
            (call-next-method)))
      (call-next-method)))

(defun %glossary-latex-exporter (out node book-p)
  (write-string "\\begin{description}~%" out)
  (write-string
   (eikonal.eikon:eikon-latex-blocks
    (coerce (eikonal.document:node-children node) 'list)
    book-p)
   out)
  (format out "\\end{description}~%~%"))

(defun %glossary-entry-latex-exporter (out node book-p)
  (let* ((attributes (eikonal.document:node-attributes node))
         (term (or (getf attributes :term) ""))
         (children (coerce (eikonal.document:node-children node) 'list)))
    (format out "\\item[~a] ~a"
            (eikonal.eikon:eikon-latex-escape term)
            (eikonal.eikon:eikon-latex-blocks children book-p))))

(eval-when (:load-toplevel :execute)
  (eikonal.eikon:register-eikon-block-exporter
   :latex :glossary #'%glossary-latex-exporter)
  (eikonal.eikon:register-eikon-block-exporter
   :latex :glossary-entry #'%glossary-entry-latex-exporter))
