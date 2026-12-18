;;; eikonal.theorem -- a small provider example for theorem-like environments.
;;;
;;; The provider owns its page operators, block kinds, default numbering specs,
;;; typeset prefix, page form writers and LaTeX export hook.  The core only sees
;;; the registered kinds.

(cl:in-package #:eikonal.theorem)

(defparameter +numbered-kinds+
  '((:theorem "Theorem")
    (:lemma "Lemma")
    (:definition "Definition"))
  "Variants with a numbered default cross-reference spec.")

(defparameter +theorem-kinds+
  '(:theorem :lemma :definition :proof)
  "Block kinds owned by this provider.")

(defun %theorem-attributes (title label)
  (let ((attributes '()))
    (when title (setf (getf attributes :title) title))
    (when label (setf (getf attributes :label) label))
    attributes))

(defun %make-theorem-page (kind children &key title label)
  (eikonal.page:make-block-page
   kind children
   :attributes (%theorem-attributes title label)))

(defun theorem (children &key title label)
  "Page operator for a theorem block."
  (%make-theorem-page :theorem children :title title :label label))

(defun lemma (children &key title label)
  "Page operator for a lemma block."
  (%make-theorem-page :lemma children :title title :label label))

(defun definition-block (children &key title label)
  "Page operator for a definition block.

CORE already owns the page operator DEFINITION (the definitions section), so the
provider uses DEFINITION-BLOCK for this block kind."
  (%make-theorem-page :definition children :title title :label label))

(defun proof (children &key title label)
  "Page operator for an unnumbered proof block."
  (%make-theorem-page :proof children :title title :label label))

(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'theorem
                                     :provider :eikonal.theorem
                                     :documentation "造一个定理 block。")
  (eikonal.page:define-page-operator 'lemma
                                     :provider :eikonal.theorem
                                     :documentation "造一个引理 block。")
  (eikonal.page:define-page-operator 'definition-block
                                     :provider :eikonal.theorem
                                     :documentation "造一个定义 block。")
  (eikonal.page:define-page-operator 'proof
                                     :provider :eikonal.theorem
                                     :documentation "造一个证明 block。"))

(defun %operator-for-kind (kind)
  (case kind
    (:theorem 'theorem)
    (:lemma 'lemma)
    (:definition 'definition-block)
    (:proof 'proof)))

(defun %write-theorem-page-form (operator element)
  (let* ((attributes (getf (rest element) :attributes))
         (title (getf attributes :title))
         (label (getf attributes :label)))
    `(,operator
      (list ,@(mapcar #'eikonal.page:element-form
                      (getf (rest element) :children)))
      ,@(when title (list :title title))
      ,@(when label (list :label label)))))

(defun %register-page-form-writer (kind)
  (let ((operator (%operator-for-kind kind)))
    (eikonal.page:register-block-page-form-writer
     kind
     (lambda (element)
       (%write-theorem-page-form operator element)))))

(eval-when (:load-toplevel :execute)
  (dolist (kind +theorem-kinds+)
    (%register-page-form-writer kind))
  (dolist (entry +numbered-kinds+)
    (let ((kind (first entry))
          (name (second entry)))
      (eikonal.eikon:register-eikon-cross-reference-kind
       kind
       :format (format nil "~a ~a" name "~d")
       :caption-format (format nil "~a ~a." name "~a")
       :scope :document))))

(defun theorem-block-label (document node)
  "The visible prefix for NODE: variant/number plus its optional title."
  (let* ((kind (eikonal.document:node-block-kind node))
         (attributes (eikonal.document:node-attributes node))
         (title (getf attributes :title))
         (base
           (cond
             ((eq kind :proof) "Proof.")
             (t
              (let* ((index (and document
                                 (eikonal.eikon:eikon-cross-reference-index
                                  document)))
                     (entry (and index
                                 (eikonal.eikon:cross-reference-entry-by-node
                                  index node)))
                     (number (and entry
                                  (eikonal.eikon:cross-reference-entry-number
                                   entry)))
                     (name (second (assoc kind +numbered-kinds+))))
                (or (and number (plusp (length number))
                         (if (char= (char number (1- (length number))) #\.)
                             number
                             (concatenate 'string number ".")))
                    (and name (concatenate 'string name "."))
                    ""))))))
    (cond
      ((and title (plusp (length title)))
       (if (plusp (length base))
           (format nil "~a  ~a" base title)
           title))
      ((plusp (length base)) base)
      (t ""))))

(defmethod eikonal.typesetting:typeset-block-prefix :around
    ((node eikonal.document:block) context)
  (if (member (eikonal.document:node-block-kind node)
              +theorem-kinds+ :test #'eq)
      (let* ((document (eikonal.typesetting:typeset-context-document context))
             (prefix (theorem-block-label document node)))
        (if (plusp (length prefix))
            prefix
            (call-next-method)))
      (call-next-method)))

(defun %latex-exporter (out node book-p)
  (let* ((document
           (and (boundp 'eikonal.eikon::*eikon-export-document*)
                (symbol-value 'eikonal.eikon::*eikon-export-document*)))
         (label (theorem-block-label document node))
         (children (coerce (eikonal.document:node-children node) 'list))
         (body (eikonal.eikon:eikon-latex-blocks children book-p)))
    (format out "\\par\\noindent\\textbf{~a}~%~a~%~%"
            (eikonal.eikon:eikon-latex-escape label)
            body)))

(eval-when (:load-toplevel :execute)
  (dolist (kind +theorem-kinds+)
    (eikonal.eikon:register-eikon-block-exporter
     :latex kind #'%latex-exporter)))
