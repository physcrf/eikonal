;;;; eikonal.cluffer.document — Cluffer 缓冲区的 document 视图。
;;;
;;;; 这一层只依赖 eikonal.cluffer 与 eikonal.document；注解的“怎么从 decoration
;;;; 算出来”留在 eikonal.base，这里只提供缓存槽，避免 base <-> view 的循环依赖。
(cl:defpackage #:eikonal.cluffer.document
  (:use #:common-lisp)
  (:local-nicknames
   (#:doc #:eikonal.document)
   (#:cluffer #:eikonal.cluffer))
  (:export
   #:document-view
   #:document-view-buffer
   #:document-view-sync
   #:document-view-version
   #:document-view-nodes
   #:document-view-node-at
   #:document-view-node-count
   #:document-view-position->line-column
   #:document-view-line-column->position
   #:document-view-annotations
   #:document-view-annotation-serial
   #:document-view-line-count
   #:document-view-line-start
   #:document-view-line-nodes
   #:document-view-line-item-count))
