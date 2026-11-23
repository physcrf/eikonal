;;; Inline-object copy hook: the document asks this before copying the whole
;;; node.  Kept in its own file so INLINE-OBJECT.LISP stays under the file-size
;;; ratchet.
(cl:in-package #:eikonal.editor.base)

(defgeneric inline-object-copy-object (object)
  (:documentation
   "The object a document-level copy should put on the kill ring, or NIL.

An object with an internal selection (a formula with a marked subexpression)
returns a fresh object for that selection; the document copy command wraps it in
a one-node fragment.  NIL means \"copy the whole node\" as before.  The object
must not be the one in the document: a copy is a new value, not an alias.")
  (:method ((object t))
    (declare (ignore object))
    nil))

