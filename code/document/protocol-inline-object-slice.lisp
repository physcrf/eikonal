;;; Explicit internal-coordinate slicing for inline objects.
;;;
;;; A DOCUMENT only knows that an INLINE-OBJECT owns an opaque value and an
;;; optional INTERNAL coordinate on a document position.  The object itself is
;;; the only code that can say what remains when that coordinate range is cut
;;; out.  This protocol is the single object-side entry point for document
;;; retention and copy: the document layer never guesses formula paths.
;;;
;;; The interval is half-open: [START-INTERNAL, END-INTERNAL).  Either endpoint
;;; may be NIL, meaning the beginning/end of the object.  OBJECTS are fresh
;;; structured inline-object values for document retention; TEXT is an optional
;;; pure-text projection for copy.  A coordinate the object cannot represent
;;; signals INLINE-OBJECT-SLICE-UNSUPPORTED; an empty list is a valid empty
;;; result.  The method must be pure: only OBJECT and the two coordinates may
;;; influence the result, never the current view or formula edit state.
(cl:in-package #:eikonal.document)

(define-condition inline-object-slice-unsupported (document-error)
  ((object :initarg :object :initform nil
           :reader inline-object-slice-unsupported-object)
   (start :initarg :start :initform nil
          :reader inline-object-slice-unsupported-start)
   (end :initarg :end :initform nil
        :reader inline-object-slice-unsupported-end)
   (reason :initarg :reason :initform nil
           :reader inline-object-slice-unsupported-reason))
  (:report
   (lambda (condition stream)
     (format stream "对象不能裁剪 internal 区间 ~s..~s~@[:, ~a~]"
             (inline-object-slice-unsupported-start condition)
             (inline-object-slice-unsupported-end condition)
             (inline-object-slice-unsupported-reason condition))))
  (:documentation
   "The object does not implement the requested internal-coordinate slice."))

(defgeneric inline-object-slice (object start-internal end-internal)
  (:documentation
   "Content of OBJECT in the half-open internal interval [START, END).

START-INTERNAL/END-INTERNAL are the object's own coordinates; NIL means the
beginning/end of the object.  Return (values OBJECTS TEXT):

  OBJECTS  fresh structured inline-object values for document retention;
  TEXT     optional pure text for copy, never used to retain a document node.

An empty OBJECTS list is a valid empty result when the interval really contains
nothing.  A coordinate that cannot be represented must signal
INLINE-OBJECT-SLICE-UNSUPPORTED instead of returning the original object or an
empty list.  Methods must be pure and deterministic: only OBJECT and the
coordinates may influence the result.")
  (:method ((object t) start-internal end-internal)
    (error 'inline-object-slice-unsupported
           :object object
           :start start-internal
           :end end-internal
           :reason "对象没有实现 INLINE-OBJECT-SLICE")))
