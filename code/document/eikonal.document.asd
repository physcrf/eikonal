;;;; EIKONAL.DOCUMENT --- the node-sequence protocol behind a buffer.
;;;;
;;;; This system is the first layer of the document model described in
;;;; documentation/document-model.md.  It knows about nodes, positions, ranges,
;;;; annotations and fragments, and nothing else: no CLIM, no Cluffer, no
;;;; buffer.  EIKONAL.BASE adapts a Cluffer buffer to the protocol (see
;;;; code/base/document-adapter.lisp); the buffer keeps owning the text for now,
;;;; so the protocol is read-only on that side until the migration says
;;;; otherwise.
;;;;
;;;; The package is deliberately separate from EIKONAL.BASE: EIKONAL.BASE
;;;; already has a DOCUMENT class for a whole `.eik` page (a snapshot of
;;;; elements).  Phase 2 of the migration turns that page into a serialization
;;;; of this node sequence; until then the two names live in different packages
;;;; and this file always talks about the protocol, never about the page.

(defsystem "eikonal.document"
  :description "Node, position, annotation and fragment protocol for eikonal documents"
  :license "BSD"
  :serial t
  :components ((:file "packages")
               (:file "protocol")
               (:file "protocol-nodes")
               (:file "protocol-position")
               (:file "protocol-document")
               (:file "objects")
               (:file "objects-resolve")
               (:file "annotation")
               (:file "fragment")
               ;; 事务：document 的每次编辑都是一个事务（见 TRANSACTION.LISP）。
               (:file "transaction")
               (:file "simple-document")
               ;; 变更通知（NOTE-DOCUMENT-CHANGE）从 SIMPLE-DOCUMENT 拆出来：
               ;; 读 %LISTENERS / DOCUMENT-REVISION，必须排在它之后、UNDO 之前。
               (:file "notify")
               ;; document 级撤销/重做（见 UNDO.LISP）；排在 SIMPLE-DOCUMENT 之后：
               ;; 它用那里的编辑原语与 undo/redo 槽。
               (:file "undo")))
