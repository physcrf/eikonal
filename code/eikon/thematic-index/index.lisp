;;; eikonal.thematic-index -- a small thematic-index provider example.
;;;
;;; Inline INDEX-TERM objects are invisible markers; a THEMATIC-INDEX block is
;;; generated from the document's markers.  Both the markers and the generated
;;; block round-trip through provider page operators.

(cl:in-package #:eikonal.thematic-index)

(defclass index-entry ()
  ((%term :initarg :term :reader index-entry-term)
   (%sort-key :initarg :sort-key :initform nil :reader index-entry-sort-key))
  (:documentation "An invisible inline thematic-index marker."))

(defun make-index-entry (term &key sort-key)
  (check-type term string)
  (check-type sort-key (or null string))
  (make-instance 'index-entry :term term :sort-key sort-key))

(defun index-entry-p (object)
  (typep object 'index-entry))

(defun index-term (term &key sort-key)
  "Page operator: make an invisible thematic-index marker."
  (make-index-entry term :sort-key sort-key))

(defmethod print-object ((object index-entry) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s~@[ sort=~s~]"
            (index-entry-term object) (index-entry-sort-key object))))

(defmethod make-load-form ((object index-entry) &optional environment)
  (declare (ignore environment))
  `(eikonal.thematic-index:index-term
    ,(index-entry-term object)
    ,@(when (index-entry-sort-key object)
        `(:sort-key ,(index-entry-sort-key object)))))

(defmethod doc:document-object-kind ((object index-entry))
  (declare (ignore object))
  :index-entry)

(defmethod doc:document-object-plain-text ((object index-entry))
  (declare (ignore object))
  "")

(defmethod api:inline-object-p ((object index-entry))
  (declare (ignore object))
  t)

(defmethod api:inline-object-metrics ((object index-entry) stream)
  (declare (ignore object stream))
  (values 0.0 0.0 0.0))

(defmethod api:draw-inline-object ((object index-entry) stream x y ascent)
  (declare (ignore stream x y ascent))
  object)

(doc:register-document-object-kind :index-entry
                                   :package "eikonal.thematic-index"
                                   :documentation "Invisible thematic-index marker.")

(defun thematic-index ()
  "Page operator: declare a generated thematic-index block."
  (eikonal.page:make-block-page :thematic-index '() :attributes '()))

(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'index-term
                                     :provider :eikonal.thematic-index
                                     :documentation "造一个主题索引标记。")
  (eikonal.page:define-page-operator 'thematic-index
                                     :provider :eikonal.thematic-index
                                     :documentation "造一个生成的主题索引块。")
  (eikonal.page:register-block-page-form-writer
   :thematic-index
   (lambda (element)
     (declare (ignore element))
     '(eikonal.thematic-index:thematic-index))))

(defun %sort-key (entry)
  (or (index-entry-sort-key entry) (index-entry-term entry)))

(defun %thematic-index-children (document block)
  (declare (ignore block))
  (let ((seen (make-hash-table :test #'equal))
        (terms '()))
    (dolist (object (eikonal.document:document-objects document))
      (when (index-entry-p object)
        (let ((key (%sort-key object)))
          (unless (gethash key seen)
            (setf (gethash key seen) t)
            (push (cons key (index-entry-term object)) terms)))))
    (mapcar (lambda (entry)
              (eikonal.document:make-block
               :paragraph
               (list (eikonal.document:make-text-run (cdr entry)))))
            (sort terms #'string-lessp :key #'car))))

(eval-when (:load-toplevel :execute)
  (eikonal.eikon:register-eikon-generated-block
   :thematic-index #'%thematic-index-children))

(defun %latex-exporter (out node book-p)
  (let ((children (coerce (eikonal.document:node-children node) 'list)))
    (format out "\\begin{itemize}~%")
    (dolist (child children)
      (format out "\\item ~a~%"
              (eikonal.eikon:eikon-latex-blocks (list child) book-p)))
    (format out "\\end{itemize}~%~%")))

(eval-when (:load-toplevel :execute)
  (eikonal.eikon:register-eikon-block-exporter
   :latex :thematic-index #'%latex-exporter)
  (eikonal.eikon:register-eikon-inline-object-exporter
   :latex :index-entry
   (lambda (object)
     (declare (ignore object))
     "")))
