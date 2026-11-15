;;; TREE-DOCUMENT-INSERT-TEXT --- source-aware text insertion hook for tree codecs.
;;;
;;; Kept in its own file because SIMPLE-DOCUMENT.LISP is at the file-size ratchet.
(in-package #:eikonal.document)

(defgeneric tree-document-insert-text (document position text)
  (:documentation
   "Insert literal TEXT at POSITION in a tree document, returning the new
position, or NIL when the document has no source-aware insertion path.

The default is NIL: the tree backend then falls back to the generic node
insertion.  Format codecs that keep a source string (markdown) implement this
to register a source splice, so inserted text is not just a node with no
SOURCE-START/END that serialization silently drops.")
  (:method ((document t) position text)
    (declare (ignore document position text))
    nil))

