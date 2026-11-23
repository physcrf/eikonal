;;; Package EIKONAL.DOCUMENT: the node-sequence protocol (nodes, positions,
;;; ranges, annotations, fragments) and the simple concrete document used by
;;; tests and by callers that only want to assemble a sequence in memory.
;;; Nothing here depends on CLIM or EIKONAL.BASE.
(cl:defpackage #:eikonal.document
  (:use #:common-lisp)
  ;; BLOCK is a Common Lisp special operator; the document's block node is the
  ;; more useful meaning inside this package.
  (:shadow #:block)

  (:export
   ;; Nodes: the atoms of a document sequence.  A package adds a node type by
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
   #:rich-text-object
   ;; Missing-package placeholder: the page keeps the original form and writes
   ;; it back verbatim; the kind is :FOREIGN in the core vocabulary.
   #:foreign-object
   #:make-foreign-object
   #:foreign-object-name
   #:foreign-object-source
   #:foreign-object-arguments
   #:document-object-kind
   #:document-object-plain-text
   #:document-object-details
   #:document-object-link-target
   #:inline-resolver-context
   #:make-inline-resolver-context
   #:inline-resolver-context-base-directory
   #:inline-resolver-context-source
   #:inline-resolver-context-mode
   #:register-inline-resolver
   #:unregister-inline-resolver
   #:inline-resolver
   #:call-inline-resolver
   #:builtin-document-object-kind-p
   #:document-object-kind-registered-p
   #:document-object-kind-package
   #:document-object-kind-capability
   #:document-object-kind-documentation
   #:register-document-object-kind
   #:unregister-document-object-kind
   #:*builtin-document-object-kinds*
   ;; Compatibility entry: forwards once eikonal.link is loaded.  An old page
   ;; make-link form becomes a :FOREIGN placeholder when it is not, so reading
   ;; never reaches this function.
   #:make-link
   #:block
   #:make-block
   #:make-node-from-element
   #:document-shape
   ;; The document protocol: a sequence of nodes plus annotations.
   #:document
   #:document-node-count
   #:document-parse
   #:document-serialize
   #:document-node-at
   #:document-nodes
   #:document-character-count
   #:document-plain-text
   #:document-end-position
   #:document-revision
   #:document-edit-epoch
   #:document-object-edit-epoch
   #:document-object-node-revision
   #:document-insert
   #:document-delete
   #:document-replace
   #:document-annotations
   #:document-add-annotation
   #:document-clear-annotations
   #:document-add-change-listener
   #:document-remove-change-listener
   ;; Positions and ranges: a position is a gap between items, stored as a node
   ;; index plus an offset inside that node's text run.
   #:document-position
   #:document-position-index
   #:document-position-internal
   #:document-position-offset
   ;; UD1 Stage 1: a position is a path (child-index chain) plus an offset.
   #:document-position-path
   #:document-position-depth
   #:make-document-position
   #:make-document-position-path
   #:document-node-at-path
   #:document-position-from-path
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
   #:document-fragment-origins
   #:make-document-fragment
   #:fragment-with-origins
   #:fragment-node-count
   #:fragment-character-count
   #:fragment-empty-p
   #:fragment-concatenate
   #:slice-nodes
   ;; Transactions: every edit of a document goes through one (see
   ;; TRANSACTION.LISP).  An edit records node indices and the nodes it
   ;; inserted/removed, so UNDO.LISP can walk it backwards.
   #:document-edit
   #:document-edit-kind
   #:document-edit-start
   #:document-edit-end
   #:document-edit-nodes
   #:document-edit-removed
   #:make-document-edit
   #:document-object-edit
   #:make-document-object-edit
   #:document-object-edit-revert
   #:document-object-edit-redo
   #:note-document-object-edit
   #:document-transaction
   #:document-transaction-document
   #:document-transaction-edits
   #:document-transaction-annotations-before
   #:document-transaction-annotations-after
   #:document-transaction-caret-before
   #:document-transaction-caret-after
   #:document-transaction-committed-p
   #:document-transaction-owner
   #:document-transaction-commit
   #:document-transaction-rollback
   #:document-transaction-error
   #:document-transaction-error-active-document
   #:with-document-transaction
   #:with-document-command-transaction
   #:call-with-document-command-transaction
   #:*document-command-amalgamate-p*
   #:with-document-edit
   #:call-with-document-transaction
   #:call-with-document-transaction-suspended
   #:current-document-transaction
   #:document-note-edit
   #:document-annotation-change-bumps-revision-p
   #:document-change-state
   ;; Document-level undo/redo (see UNDO.LISP).
   #:document-undo
   #:*document-undo-recording*
   #:document-redo
   #:document-undoable-p
   #:document-top-undo-transaction
   #:document-top-redo-transaction
   #:document-redoable-p
   #:document-clear-undo-history
   #:+document-undo-limit+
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
   #:normalize-document-nodes
   #:sync-document-nodes
   #:make-text-document
   #:document-from-elements))

;;; The package the placeholder symbols live in.  While reading a form whose
;;; package is missing, the token becomes `eikonal.foreign::|ph-<id>|`; the
;;; reader binds the symbol to a foreign object.  Nothing is exported: the
;;; symbols exist only for the duration of that read.
(cl:defpackage #:eikonal.foreign
  (:use)
  (:documentation
   "Placeholder symbols for forms whose package is not loaded.  LOAD-DOCUMENT-FROM-
STREAM interns |ph-<id>| here while it reads a rewritten form; nothing else uses
the package.  It exists so the token can be written without inventing a package
that would make FIND-PACKAGE lie."))
