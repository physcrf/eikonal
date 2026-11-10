;;; Annotations: a property list attached to a span of a document.
;;;
;;; This is the protocol that DECORATIONS in EIKONAL.BASE adapts to.  A
;;; decoration keeps (line, column) endpoints because the existing decoration
;;; code (isearch, syntax colouring, replace) is written in those terms; an
;;; annotation stores document positions, because that is what a sequence needs
;;; to survive edits.  TEXT-BUFFER-DECORATIONS projects one onto the other.
;;;
;;; Attributes are a plain property list; the document layer never looks inside
;;; it.  The view reads :TEXT-STYLE / :INK / :BACKGROUND-INK today, and a
;;; :PRESENTATION annotation is what a rich-text object uses to say which part
;;; of itself it covers.  Later spans (links, diagnostics) are the same shape.
;;;
;;; Lists of annotations are NEWEST FIRST, matching the decoration list in the
;;; buffer: when two annotations cover the same position the later one wins.
;;; ANNOTATION-ATTRIBUTES-AT applies them in the opposite order (oldest first)
;;; for exactly that reason.
(cl:in-package #:eikonal.document)

(defstruct (annotation
             (:constructor make-annotation (start end attributes)))
  (start nil :type (or null document-position))
  (end nil :type (or null document-position))
  (attributes '() :type list))

(defmethod print-object ((annotation annotation) stream)
  (print-unreadable-object (annotation stream :type t)
    (format stream "~s..~s ~s"
            (annotation-start annotation)
            (annotation-end annotation)
            (annotation-attributes annotation))))

(defun annotation-empty-p (annotation)
  "True when ANNOTATION covers no content."
  (not (position< (annotation-start annotation) (annotation-end annotation))))

(defun annotation-covers-p (annotation position)
  "True when POSITION lies inside ANNOTATION, half open as [START, END)."
  (and (position<= (annotation-start annotation) position)
       (position< position (annotation-end annotation))))

(defun annotation-attributes-at (annotations position)
  "The attributes in effect at POSITION, merged from ANNOTATIONS, newest first.
Later annotations override earlier ones key by key."
  (let ((attributes '()))
    (dolist (annotation (reverse annotations))
      (when (annotation-covers-p annotation position)
        (loop for (key value) on (annotation-attributes annotation) by #'cddr
              do (setf (getf attributes key) value))))
    attributes))

(defun trim-annotation (annotation range)
  "The part of ANNOTATION inside RANGE, or NIL when they do not overlap.
The result keeps ANNOTATION's attributes."
  (let ((start (document-range-start range))
        (end (document-range-end range))
        (annotation-start (annotation-start annotation))
        (annotation-end (annotation-end annotation)))
    (let ((trimmed-start (if (position< annotation-start start)
                             start
                             annotation-start))
          (trimmed-end (if (position< end annotation-end)
                           end
                           annotation-end)))
      (when (position< trimmed-start trimmed-end)
        (make-annotation trimmed-start trimmed-end
                         (annotation-attributes annotation))))))

(defun map-annotation-after-insertion (annotation insertion node-count)
  "Where ANNOTATION ends up after NODE-COUNT nodes are inserted at INSERTION.

Insertion at a span's start leaves the new nodes outside it (the start moves
past them), while insertion at its end also leaves them outside (the end stays
put); insertion strictly inside grows the span.  That is the same rule
ADJUST-DECORATIONS-FOR-INSERTION in EIKONAL.BASE applies to (line, column)
spans, and the rule Emacs text properties follow.

A zero-length span is rejected by DOCUMENT-ADD-ANNOTATION; this function keeps
the same invariant even when called directly, answering NIL instead of a span
whose start has overtaken its end."
  (when annotation
    (let ((start (map-position-after-insertion (annotation-start annotation)
                                               insertion node-count :advance t))
          (end (map-position-after-insertion (annotation-end annotation)
                                             insertion node-count :advance nil)))
      (when (position< start end)
        (make-annotation start end (annotation-attributes annotation))))))

(defun map-annotation-after-deletion (annotation range)
  "Where ANNOTATION ends up after RANGE is deleted, or NIL when nothing of it
is left."
  (when annotation
    (let ((start (map-position-after-deletion (annotation-start annotation) range))
          (end (map-position-after-deletion (annotation-end annotation) range)))
      (when (position< start end)
        (make-annotation start end (annotation-attributes annotation))))))
