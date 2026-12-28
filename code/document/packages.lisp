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
   ;; List component: list items, auto-numbered items, derived ordinals and
   ;; list runs (consecutive auto-numbered items).
   #:list-item-p
   #:list-item-auto-numbered-p
   #:list-item-explicit-marker-p
   #:list-item-ordinal
   #:list-run
   ;; Heading component: headings, the appendix start marker and the first
   ;; appendix heading of a document.
   #:heading-block-p
   #:heading-appendix-p
   #:document-appendix-start-heading
   #:node-plain-text
   #:text-run
   #:make-text-run
   #:line-break
   #:make-line-break
   #:inline-object
   #:make-inline-object
   #:rich-text-object
   ;; Placeholder objects (EF1): a page element that could not be read or run.
   ;; Foreign-object is the retired name kept as a subclass.
   #:placeholder-object
   #:make-placeholder
   #:placeholder-object-name
   #:placeholder-object-source
   #:placeholder-object-arguments
   #:placeholder-object-form
   #:placeholder-object-condition
   #:placeholder-object-kind
   #:placeholder-object-display
   #:placeholder-provider
   #:foreign-object
   #:make-foreign-object
   #:foreign-object-name
   #:foreign-object-source
   #:foreign-object-arguments
   #:document-object-kind
   #:document-object-label
   #:document-object-reference-kind
   #:document-object-caption
   #:edit-document-object
   ;; XR1 X1：会话身份与文档图查询（引用指向 identity，label 只是句柄）。
   #:document-object-identity
   #:document-object-identity-p
   #:document-objects
   #:document-object-path
   #:document-object-present-p
   #:document-object-by-identity
   #:document-object-path-by-identity
   #:next-document-object-identity
   #:document-object-plain-text
   #:document-object-display-text
   #:node-rendered-text
   #:document-rendered-text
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
   ;; UD3：基础块（表格/代码块）纯操作。
   #:table-block-p
   #:table-row-block-p
   #:table-cell-block-p
   #:table-block-rows
   #:table-row-cells
   #:table-header-rows
   #:table-column-count
   #:caption-block-p
   #:block-caption-node
   #:table-cell-location
   #:make-empty-table-cell
   #:table-rebuild-with-rows
   #:table-replace
   #:table-location-or-error
   #:table-insert-row-after
   #:table-insert-column-after
   #:table-delete-row-at
   #:table-delete-column-at
   #:table-sort-rows-by
   #:code-block-with-language
   #:block
   #:make-block
   #:make-node-from-element
   #:document-shape
   ;; The document protocol: a sequence of nodes plus annotations.
   #:document
   #:document-node-count
   #:document-parse
   #:document-serialize
   #:document-pathname
   #:document-display-title
   #:document-display-subtitle
   #:document-display-endnotes
   #:document-prepare-display
   #:document-node-at
   #:document-nodes
   #:document-character-count
   #:document-plain-text
   #:document-end-position
   #:document-projection
   #:document-revision
   #:document-edit-epoch
   #:document-structure-epoch
   #:document-object-edit-epoch
   #:document-object-node-revision
   #:document-change-fingerprint
   #:document-object-edit-fingerprint
   #:document-insert
   #:document-delete
   #:document-replace
   #:document-swap-node
   #:document-remap-annotations
   #:make-block-edit-annotation-mapper
   #:make-block-span-annotation-mapper
   #:make-paths-drop-annotation-mapper
   #:document-annotations
   #:document-replace-annotations
   #:document-annotations-projection-p
   #:document-add-annotation
   #:document-clear-annotations
   #:document-add-change-listener
   #:document-remove-change-listener
   ;; Tree documents: a codec with a source string may register a source-aware
   ;; insertion path (markdown does).  Exported because the codec lives outside
   ;; this system and extends it with a method.
   #:tree-document-insert-text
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
   #:document-position-node
   #:document-position-owner
   #:document-position-from-path
   ;; CM3 T1: gap algebra -- one validator, one canonical spelling, prev/next.
   #:document-position-valid-p
   #:document-position-valid-in-nodes-p
   #:document-position-canonical
   #:document-position-same-container-p
   #:document-position-gap-p
   #:document-gap-prev
   #:document-gap-next
   #:document-gap-atoms
   #:document-gap-container
   #:position=
   #:position-same-gap-p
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
   #:insertion-endpoint-advances-p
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
   #:document-transaction-error-depth
   #:document-transaction-error-stack
   #:with-document-transaction
   #:with-document-command-transaction
   #:call-with-document-command-transaction
   #:with-document-edit
   #:call-with-document-transaction
   #:call-with-document-transaction-suspended
   #:current-document-transaction
   ;; GT1.7（2026-11-30）：dev 模式的严格事务检查与事务栈。
   #:*strict-document-transactions*
   #:*document-context*
   #:document-context
   #:document-context-thread
   #:document-context-strict-p
   #:document-context-undo-recording-p
   #:document-context-stack
   #:document-transaction-depth
   #:check-document-edit-entry
   #:document-edit-outside-transaction
   #:document-state-error
   #:document-state-error-operation
   #:document-state-error-document
   #:document-state-error-revision
   #:thread-ownership-error
   #:thread-ownership-error-operation
   #:thread-ownership-error-owner-thread
   #:thread-ownership-error-current-thread
   #:document-commit-error
   #:document-commit-error-original
   #:document-commit-error-commit-error
   #:document-note-edit
   #:document-annotation-change-bumps-revision-p
   #:document-change-state
   ;; Document-level undo/redo (see UNDO.LISP).
   #:document-undo
   #:*document-undo-recording*
   #:document-redo
   #:document-undoable-p
   #:document-note-history-change
   #:document-top-undo-transaction
   #:document-top-redo-transaction
   #:document-undo-depth
   #:document-redo-depth
   #:document-redoable-p
   #:document-clear-undo-history
   #:+document-undo-limit+
   ;; Conditions.
   #:document-error
   #:document-invariant-error
   #:document-invariant-error-check
   #:document-invariant-error-detail
   #:*eikonal-strict*
   #:check-document-invariants
   #:run-document-fuzz
   #:document-error-document
   #:document-boundary-error
   #:document-boundary-error-position
   #:document-immutable-error
   #:document-immutable-error-operation
   #:inline-object-slice
   #:inline-object-slice-unsupported
   #:inline-object-slice-unsupported-object
   #:inline-object-slice-unsupported-start
   #:inline-object-slice-unsupported-end
   #:inline-object-slice-unsupported-reason
   #:document-resolve-internal-range
   ;; The concrete in-memory document (tests, fragments assembled by callers).
   #:simple-document
   #:make-simple-document
   #:normalize-document-nodes
   #:validate-document-shapes
   #:register-document-shape-validator
   #:unregister-document-shape-validator
   #:sync-document-nodes
   #:make-text-document
   #:document-from-elements))
