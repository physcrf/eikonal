;;; 定义 eikonal.clim.base 包：CLIM 侧核心的导出符号（view 与布局协议、文本窗格、
;;; 各命令表、行内对象）和各依赖系统的 local nickname 表。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.clim.base
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit               #:eikonal.text.editing)
   (#:edit.search        #:eikonal.text.editing.search)
   (#:edit.exp           #:eikonal.text.editing.expression)
   (#:info               #:eikonal.esclados.info.pane)
   (#:key                #:eikonal.esclados.standard.key.bindings)
   (#:tbl                #:eikonal.esclados.command.table.manipulation)
   (#:mini               #:eikonal.esclados.minibuffer)
   (#:frame              #:eikonal.esclados.frame)
   (#:pane               #:eikonal.esclados.pane)
   (#:top                #:eikonal.esclados.top.level)
   (#:buf                #:eikonal.esclados.buffer)
   (#:io                 #:eikonal.esclados.io)
   (#:utils              #:eikonal.esclados.utils)

   ;; Only language-neutral systems are named here.  The core must not depend
   ;; on any language extension: Common Lisp support is an extension that is
   ;; loaded separately (see SECOND-CLIMACS-EXTENSIONS.ASD in the repository
   ;; root) and only then registers itself for ".lisp"/".asd" buffers.
   (#:base               #:eikonal.base)
   (#:fundamental-syntax #:eikonal.syntax.fundamental))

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
