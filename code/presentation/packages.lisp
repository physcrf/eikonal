;;; EIKONAL.PRESENTATION: the CLIM-free half of the node -> presentation spine.
;;;
;;; The document is the model; a presentation record is a view index.  This
;;; system never stores records: it only answers what a node is called
;;; (KIND), what parameters describe it, and whether a handle still names the
;;; same node (PATH + REVISION).  EIKONAL.EDITOR.BASE maps those kinds onto
;;; CLIM presentation types and records them while painting.
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.presentation.types
  (:use)
  (:documentation
   "Symbols of the default presentation types.

   A package with no CL package, so BLOCK is a plain presentation-type symbol
   instead of CL:BLOCK (the special operator).  EIKONAL.EDITOR.BASE defines the
   CLIM presentation types on these symbols; EIKONAL.PRESENTATION only stores
   the symbols in its kind table.")
  (:export
   #:document-node
   #:text-run
   #:block
   #:heading
   #:table-cell
   #:inline-object
   #:list-item
   #:code-block
   #:quote
   #:link))

(defpackage #:eikonal.presentation
  (:use #:common-lisp)
  (:documentation
   "Node presentation projection: handle validity, node kinds, and the
   extensible kind -> presentation-type table.  No CLIM dependency.")
  (:export
   ;; Handles: (document path revision kind).  The revision is the document's
   ;; edit epoch, so an edit or undo invalidates every old handle at once.
   #:presentation-handle
   #:presentation-handle-p
   #:make-presentation-handle
   #:presentation-handle-document
   #:presentation-handle-path
   #:presentation-handle-revision
   #:presentation-handle-kind
   #:presentation-handle-parameters
   #:presentation-handle-valid-p
   #:presentation-handle-resolve
   #:presentation-handle-kind-valid-p
   #:presentation-handle-at-path
   #:document-presentation-revision
   ;; The node protocol: what a node is called and what describes it.  Packages
   ;; may specialize NODE-PRESENTATION-KIND for their own node classes.
   #:node-presentation-kind
   #:node-presentation-parameters
   #:inline-object-presentation-kind
   #:inline-object-sub-box-presentation-kind
   #:inline-object-extra-presentation-boxes
   ;; Kind table: punctuation-free symbols in, presentation-type symbols out.
   #:presentation-kind
   #:presentation-kind-p
   #:presentation-kind-type
   #:presentation-kind-supertype
   #:presentation-kind-subtype-p
   #:presentation-kind-object-internal-p
   #:presentation-kind-for-type
   #:presentation-type-for-kind
   #:register-presentation-kind
   #:unregister-presentation-kind
   #:presentation-kind-name))
