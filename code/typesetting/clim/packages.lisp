;;;; eikonal.typesetting.clim 的公共面。
;;;;
;;;; 这层是「排版盒 → CLIM 设备」的共享后端：度量、样式解析、绘制遍历、
;;;; 行内对象协议与块框。GUI（`eikonal.editor.base`）与导出层
;;;; （`eikonal.export`）都用它；它不依赖 editor/eikon/chat，所以离屏导出
;;;; 不用背上整个 GUI。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.typesetting.clim
  (:use #:common-lisp
        #:eikonal.typesetting)
  (:local-nicknames
   (#:clim #:eikonal.clim)
   (#:clime #:eikonal.clim.extensions)
   (#:climi #:eikonal.clim.internals)
   (#:climb #:eikonal.clim.backend)
   (#:doc #:eikonal.document)
   (#:theme #:eikonal.theme)
   (#:base #:eikonal.base))
  (:import-from #:eikonal.conditions
                #:with-noted-errors)
  (:export
   ;; 度量
   #:clim-metrics
   #:clim-metrics-stream
   #:clim-metrics-cache
   #:make-clim-metrics
   ;; 文本样式解析与绘制原语
   #:render-context
   #:make-render-context
   #:render-context-text-style
   #:render-context-ink
   #:render-context-background-ink
   #:render-context-presentation
   #:render-context-link
   #:render-context-strikethrough
   #:render-context-attributes
   #:text-string-width
   #:text-render-metrics
   #:render-text
   #:*render-text-transform-glyphs*
   #:text-attributes-text-style
   #:*heading-scale*
   #:*code-font-family*
   #:+script-size-ratio+
   #:+script-super-rise+
   #:+script-sub-rise+
   #:text-attributes-ink
   #:text-attributes-underline-p
   ;; 绘制任意文本时要记 presentation 时由 GUI 特化（导出层不记）。
   #:note-painted-text-presentation
   ;; 共享样式上下文（度量与绘制用同一套规则）
   #:clim-style-context
   #:text-attributes-script-rise
   #:clim-base-text-style
   #:*typeset-base-font-size*
   #:+code-block-line-height-ratio+
   ;; 行内对象协议（编辑器/公式/图片插件都特化这些泛型）
   #:inline-object-p
   #:*inline-object-ink*
   #:inline-object-caret-cover-p
   #:inline-object-caret-extent
   #:inline-object-metrics
   #:inline-object-presentation-type
   #:inline-object-click
   #:inline-object-break-pieces
   #:paint-inline-object-piece
   #:inline-object-undo
   #:inline-object-redo
   #:inline-object-mouse-p
   #:inline-object-mouse-down
   #:inline-object-mouse-move
   #:inline-object-mouse-up
   #:inline-object-hover
   #:inline-object-hover-p
   #:inline-object-pointer-leave
   #:animated-inline-object-p
   #:animated-inline-object-frame-token
   #:animated-inline-object-next-delay
   #:animated-inline-object-tick
   #:draw-inline-object
   #:draw-typeset-inline-object
   #:inline-object-typeset-box
   #:inline-object-sub-boxes
   #:inline-object-sub-box-source-at
   #:box-object
   #:box-object-name
   #:box-object-width
   #:box-object-ascent
   #:box-object-descent
   #:make-box-object
   #:placeholder-label
   #:foreign-object-label
   #:foreign-object-ink
   #:placeholder-ink
   ;; 盒构造（排版引擎的 inline-object 节点）
   #:typeset-object-box
   #:typeset-object-box-object
   #:typeset-object-box-children
   #:make-typeset-object-box
   #:typeset-object-piece-box
   #:typeset-object-piece-box-object
   #:typeset-object-piece-box-piece
   #:make-typeset-object-piece-box
   ;; 绘制遍历
   #:typeset-painter
   #:typeset-painter-stream
   #:typeset-painter-x
   #:typeset-painter-y
   #:typeset-painter-baseline
   #:make-typeset-painter
   #:typeset-painter-subpainter
   #:line-box-child-painter
   #:paint-typeset-layout
   #:paint-typeset-text
   #:paint-typeset-row-background
   #:text-background-runs-for-line
   #:*paint-row-width*
   #:*text-background-runs*
   #:paint-typeset-object
   #:paint-typeset-piece
   #:box-offset-y
   #:note-painted-inline-object
   #:*inline-object-paint-sink*
   #:*paint-clip-band*
   #:call-with-image-auto-fit
   ;; GUI 的 presentation 记录钩子；导出层保持默认（什么都不记）。
   #:note-typeset-text-presentation
   #:note-typeset-block-presentation
   #:note-typeset-object-presentation
   #:call-with-typeset-presentation-scope
   ;; 块框
   #:block-frame-ink
   #:*code-cell-status-function*
   ;; CG1.3：块级 output record
   #:typeset-highlight-record
   #:make-typeset-highlight-record
   #:add-typeset-highlight-record
   #:typeset-highlight-record-x
   #:typeset-highlight-record-y
   #:typeset-highlight-record-width
   #:typeset-highlight-record-height
   #:typeset-highlight-record-ink
   #:typeset-highlight-record-role
   #:typeset-highlight-record-filled
   #:typeset-block-record
   #:make-typeset-block-record
   #:add-typeset-block-record
   #:*record-block-boxes*
   #:typeset-block-record-layout
   #:typeset-block-record-unique-id
   #:typeset-block-record-cache-value
   #:typeset-block-record-painter
   #:default-typeset-block-painter))
