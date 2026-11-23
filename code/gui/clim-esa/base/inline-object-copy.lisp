;;; Inline-object copy hook: the document asks this before copying the whole
;;; node.  Kept in its own file so INLINE-OBJECT.LISP stays under the file-size
;;; ratchet.
(cl:in-package #:eikonal.editor.base)

(defgeneric inline-object-copy-object (object &optional internal-start internal-end)
  (:documentation
   "The value a document-level copy should put on the kill ring, or NIL.

INTERNAL-START/INTERNAL-END are the range's object-internal coordinates when the
document selection lies inside one inline object; an object that understands
them clips the selection directly instead of consulting its current view state.

A structural selection returns a fresh object; the document wraps it in a
one-node fragment.  A character selection may return a STRING, which the
document pushes as text.  NIL means \"copy the whole node\" as before.  An
object returned here must not be the one in the document: a copy is a new value,
not an alias.")
  (:method ((object t) &optional internal-start internal-end)
    (declare (ignore object internal-start internal-end))
    nil))


(defgeneric inline-object-position-at (object x y &optional stream)
  (:documentation
   "The object-internal coordinate at pixel (X, Y), or NIL.

X/Y are local to OBJECT's box; STREAM is the drawing stream when metrics depend
on it.  The document uses this for Shift+click inside an inline object: the
result is stored in the document position's INTERNAL slot, so a mixed selection
can end inside a formula while the rest of the document stays ordinary text.")
  (:method ((object t) x y &optional stream)
    (declare (ignore object x y stream))
    nil))

(defgeneric inline-object-select-internal (object pane internal side)
  (:documentation
   "Mirror a mixed document selection's object endpoint into OBJECT.

SIDE is :PREFIX when the document selection starts before OBJECT and ends at
INTERNAL, :SUFFIX when it starts at INTERNAL and continues after OBJECT, and
:CELL when both endpoints are inside.  The object updates its own selection
state so it can draw the formula-side highlight; the document keeps the
authoritative range.")
  (:method ((object t) pane internal side)
    (declare (ignore object pane internal side))
    nil))
