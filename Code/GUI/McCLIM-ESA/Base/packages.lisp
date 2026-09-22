(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.clim.base (:nicknames #:second-climacs-clim-base)
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit               #:text.editing)
   (#:edit.search        #:text.editing.search)
   (#:edit.exp           #:text.editing.expression)
   (#:info               #:esclados-info-pane)
   (#:key                #:esclados-standard-key-bindings)
   (#:tbl                #:esclados-command-table-manipulation)
   (#:mini               #:esclados-minibuffer)
   (#:frame              #:esclados-frame)
   (#:pane               #:esclados-pane)
   (#:top                #:esclados-top-level)
   (#:buf                #:esclados-buffer)
   (#:io                 #:esclados-io)
   (#:utils              #:esclados-utils)

   ;; Only language-neutral systems are named here.  The core must not depend
   ;; on any language extension: Common Lisp support is an extension that is
   ;; loaded separately (see SECOND-CLIMACS-EXTENSIONS.ASD in the repository
   ;; root) and only then registers itself for ".lisp"/".asd" buffers.
   (#:base               #:second-climacs-base)
   (#:fundamental-syntax #:second-climacs-syntax-fundamental))

  (:export
   #:climacs
   #:text-pane
   #:global-table
   #:motion-table
   #:ascii-insert-table
   #:insert-table
   #:delete-table
   #:make-climacs-clim-view
   #:climacs-clim-view
   #:climacs-view
   #:output-history
   #:update-view
   #:command-table
   #:left-gutter
   #:with-current-cursor)

  (:export
   #:move-viewport-to-cursor
   #:move-cursor-to-viewport)

  ;; Layout protocol: (line, column) <-> pixels.  A view may specialize any of
  ;; these; the default methods are the fixed grid (see CLIMACS-CLIM-VIEW.LISP).
  (:export
   #:view-stream
   #:view-buffer
   #:view-text-dimensions
   #:view-text-style
   #:view-line-top
   #:view-line-height
   #:view-line-width
   #:view-layout-height
   #:view-layout-width
   #:view-line-at-y
   #:view-column-x
   #:view-column-at-x
   #:view-position-at-pixel
   #:view-position-pixels
   #:view-wrap-width)

  ;; Inline objects: buffer items that are not characters and draw themselves
  ;; inside a line - an image, a formula, or anything else an extension
  ;; provides (see INLINE-OBJECT.LISP).
  (:export
   #:inline-object-p
   #:inline-object-metrics
   #:draw-inline-object
   #:present-inline-object
   #:present-text-span
   #:insert-document
   #:insert-document-object
   #:inline-object-presentation-type
   #:box-object
   #:box-object-name
   #:box-object-width
   #:box-object-ascent
   #:box-object-descent
   #:make-box-object))
