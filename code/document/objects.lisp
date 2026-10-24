;;; The built-in document objects.
;;;
;;; A document is a sequence of nodes.  Character data is TEXT-RUN; anything
;;; that occupies one box is wrapped in INLINE-OBJECT.  The object kinds that
;;; the document model itself knows about are:
;;;
;;;   :PLAIN-TEXT     TEXT-RUN
;;;   :RICH-TEXT      a run with attributes (see the rich-text extension)
;;;   :MATH-FORMULA   a typeset formula (see the math extension)
;;;   :LINK           LINK-OBJECT, below
;;;   :IMAGE          an image (see the image extension)
;;;
;;; Extensions provide the concrete classes for rich text, formulas and images;
;;; DOCUMENT-OBJECT-KIND is the common vocabulary that lets code ask what a
;;; thing is without depending on those packages.  LINK is built in here because
;;; it is small, serializable and useful to every mode.
(cl:in-package #:eikonal.document)

;;; Marker superclasses for the three richer object kinds.  The concrete
;;; classes live in extensions (they depend on CLIM/typography/bitmap readers),
;;; but they are document objects by inheritance, and DOCUMENT-OBJECT-KIND
;;; answers with the built-in vocabulary.

(defclass rich-text-object () ())
(defclass math-formula-object () ())
(defclass image-object () ())

(defclass link-object ()
  ((label :initarg :label :reader link-object-label)
   (url :initarg :url :reader link-object-url)
   (title :initarg :title :initform nil :reader link-object-title))
  (:documentation
   "A link as a document object: visible LABEL, target URL, optional TITLE."))

(defun make-link (label url &key title)
  "A LINK-OBJECT with LABEL pointing at URL."
  (check-type label string)
  (check-type url string)
  (make-instance 'link-object :label label :url url :title title))

(defmethod print-object ((object link-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s -> ~s~@[ (~s)~]"
            (link-object-label object)
            (link-object-url object)
            (link-object-title object))))

(defmethod make-load-form ((object link-object) &optional environment)
  (declare (ignore environment))
  `(make-link ,(link-object-label object)
              ,(link-object-url object)
              ,@(when (link-object-title object)
                  `(:title ,(link-object-title object)))))

(defun make-link-node (label url &key title attributes)
  "An INLINE-OBJECT node holding a LINK-OBJECT."
  (make-inline-object (make-link label url :title title)
                      :attributes attributes))

;;; ---------------------------------------------------------------------------
;;; Object kind vocabulary
;;; ---------------------------------------------------------------------------

(defparameter *builtin-document-object-kinds*
  '(:plain-text :rich-text :math-formula :link :image)
  "The object kinds the document model itself names.  Extensions add concrete
classes through DOCUMENT-OBJECT-KIND.")

(defun builtin-document-object-kind-p (kind)
  (member kind *builtin-document-object-kinds* :test #'eq))

(defgeneric document-object-kind (object)
  (:documentation
   "The built-in document object kind of OBJECT, or NIL when it is not one of
the five named kinds.")
  (:method ((object t)) nil))

(defparameter *rich-text-attributes*
  '(:bold :italic :code :strikethrough :text-style :ink :background-ink)
  "Text-run attributes that make it rich text rather than plain text.")

(defmethod document-object-kind ((object text-run))
  "A run with visual attributes is rich text; bare characters are plain text."
  (if (some (lambda (key) (getf (node-attributes object) key))
            *rich-text-attributes*)
      :rich-text
      :plain-text))

(defmethod document-object-kind ((object rich-text-object))
  :rich-text)

(defmethod document-object-kind ((object math-formula-object))
  :math-formula)

(defmethod document-object-kind ((object image-object))
  :image)

(defmethod document-object-kind ((object link-object))
  :link)

(defmethod document-object-kind ((node inline-object))
  (document-object-kind (node-object node)))

(defmethod node-plain-text ((node inline-object))
  "A link object contributes its visible label; other objects contribute no
characters, as before."
  (let ((object (node-object node)))
    (if (typep object 'link-object)
        (link-object-label object)
        "")))
