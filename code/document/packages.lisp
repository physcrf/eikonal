;;; Package EIKONAL.DOCUMENT: the node-sequence protocol (nodes, positions,
;;; ranges, annotations, fragments) and the simple concrete document used by
;;; tests and by callers that only want to assemble a sequence in memory.
;;; Nothing here depends on CLIM, Cluffer or EIKONAL.BASE.
(cl:defpackage #:eikonal.document
  (:use #:common-lisp)
  ;; BLOCK is a Common Lisp special operator; the document's block node is the
  ;; more useful meaning inside this package.
  (:shadow #:block)

  (:export
   ;; Nodes: the atoms of a document sequence.  A plugin adds a node type by
   ;; subclassing NODE and implementing the four node generic functions.
   #:node
   #:node-kind
   #:node-children
   #:node-text
   #:node-object
   #:node-block-kind
   #:node-attributes
   #:node-with-attributes
   #:node-equal
   #:node-plain-text
   #:text-run
   #:make-text-run
   #:line-break
   #:make-line-break
   #:inline-object
   #:make-inline-object
   #:block
   #:make-block
   #:make-node-from-element
   ;; The document protocol: a sequence of nodes plus annotations.
   #:document
   #:document-node-count
   #:document-node-at
   #:document-nodes
   #:document-character-count
   #:document-plain-text
   #:document-end-position
   #:document-revision
   #:document-insert
   #:document-delete
   #:document-replace
   #:document-fragment
   #:document-annotations
   #:document-add-annotation
   #:document-clear-annotations
   #:document-add-change-listener
   #:document-remove-change-listener
   ;; Positions and ranges: a position is a gap between items, stored as a node
   ;; index plus an offset inside that node's text run.
   #:document-position
   #:document-position-index
   #:document-position-offset
   #:make-document-position
   #:position=
   #:position<
   #:position<=
   #:document-range
   #:document-range-start
   #:document-range-end
   #:make-document-range
   #:range-empty-p
   #:map-position-after-insertion
   #:map-position-after-deletion
   #:map-range-after-insertion
   #:map-range-after-deletion
   ;; Annotations: attributes over a span of the document, kept beside the
   ;; nodes the way Emacs text properties are kept beside the text.
   #:annotation
   #:annotation-start
   #:annotation-end
   #:annotation-attributes
   #:make-annotation
   #:annotation-empty-p
   #:annotation-covers-p
   #:annotation-attributes-at
   #:trim-annotation
   #:map-annotation-after-insertion
   #:map-annotation-after-deletion
   ;; Fragments: an immutable snapshot of consecutive nodes plus the
   ;; annotations relative to them.  The kill ring stores these.
   #:document-fragment
   #:document-fragment-p
   #:document-fragment-nodes
   #:document-fragment-annotations
   #:document-fragment-plain-text
   #:make-document-fragment
   #:fragment-node-count
   #:fragment-character-count
   #:fragment-empty-p
   #:fragment-concatenate
   #:slice-nodes
   ;; Conditions.
   #:document-error
   #:document-error-document
   #:document-boundary-error
   #:document-boundary-error-position
   #:document-immutable-error
   #:document-immutable-error-operation
   ;; The concrete in-memory document (tests, fragments assembled by callers).
   #:simple-document
   #:make-simple-document
   #:make-text-document
   #:document-from-elements))
