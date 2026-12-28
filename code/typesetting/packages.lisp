;;;; eikonal.typesetting — 文本排版内核的公共面。
;;;
;;;; 不依赖 CLIM/buffer/analyzer；只认识 eikonal.document 的节点协议。
(cl:defpackage #:eikonal.typesetting
  (:use #:common-lisp)
  (:local-nicknames (#:doc #:eikonal.document))
  (:export
   ;; 盒
   #:box #:box-p #:make-box #:box-x #:box-width #:box-height #:box-depth #:box-source
   #:box-node-index
   #:text-box #:text-box-p #:make-text-box #:text-box-string #:text-box-style
   #:text-box-ink #:text-box-context #:text-box-offsets #:text-box-node-index #:text-box-path
   #:text-box-start #:text-box-end #:text-box-rise #:text-box-ascent
   #:text-box-descent #:text-box-line-prefix-p
   #:text-box-document-p #:box-document-p #:text-box-covers-position-p
   #:decoration-box #:decoration-box-p #:make-decoration-box
   #:hbox #:hbox-p #:make-hbox #:hbox-children
   #:hbox-from-boxes
   #:vbox #:vbox-p #:make-vbox #:vbox-children
   #:card-box #:card-box-p #:make-card-box #:card-box-row-geometry #:card-box-decorations
   #:block-box #:block-box-p #:make-block-box #:block-box-kind #:block-box-padding
   #:block-box-indent #:block-box-spacing-before #:block-box-spacing-after
   #:block-box-background #:block-box-columns #:block-box-path #:block-box-y #:block-box-language
   #:block-box-stream
   ;; 可执行代码格：排版、块框与点击命中共用的几何常量。
   #:+code-cell-header-height+ #:+code-cell-padding+
   #:+code-cell-control-height+ #:+code-cell-run-width+
   #:+code-cell-run-right-margin+ #:+code-output-label-height+
   #:code-cell-run-button-rect
   #:glue #:glue-p #:make-glue #:glue-width #:glue-stretch #:glue-shrink
   #:kern #:kern-p #:make-kern #:kern-width
   #:rule #:rule-p #:make-rule #:rule-width #:rule-height #:rule-depth
   #:line-box #:line-box-p #:make-line-box #:line-box-boxes #:line-box-ascent
   #:line-box-start-position #:line-box-end-position
   ;; CM3 T2：内容行索引与缝隙几何/命中。
   #:layout-content-lines
   #:content-line
   #:content-line-line
   #:content-line-y
   #:content-line-x
   #:content-line-ascent
   #:content-line-descent
   #:content-line-boxes
   #:content-line-prefix
   #:layout-line-index
   #:layout-page-line-index
   #:layout-stop-geometry
   #:layout-canonical-position
   #:layout-gap-at-pixel
   #:fold-block-gap
   #:layout-fold-block-gap
   #:+caret-cell-y-tolerance+
   #:caret-cell
   #:caret-cell-p
   #:caret-cell-position
   #:caret-cell-side
   #:caret-cell=
   #:caret-cell-line
   #:caret-cell-geometry
   #:caret-cell-next
   #:caret-cell-prev
   #:caret-cell-vertical
   #:layout-line-prefix-stops
   #:line-box-descent #:line-box-y #:line-box-node-first #:line-box-node-last #:line-box-path
   #:line-box-trailing #:line-box-paragraph-key
   #:line-box-paragraph-placement-key
   #:layout #:layout-p #:make-layout #:layout-lines
   #:paginate #:page #:page-p #:page-index #:page-start-line #:page-end-line
   #:page-y0 #:page-y1 #:layout-page-at-line #:layout-page-at-y #:layout-flows #:layout-index
   #:layout-width #:layout-available-width #:layout-height #:layout-version
   #:layout-paragraph-cache
   ;; 度量
   #:with-metrics-environment
   #:measure-run #:style-ascent #:style-descent #:style-height
   #:fixed-metrics #:make-fixed-metrics #:fixed-metrics-p
   #:advances-for-string
   ;; 引擎
   #:*line-leading-ratio*
   #:*intra-paragraph-leading-scale*
   #:*typeset-hidden-node-p*
   #:*typeset-hidden-key*
   #:*typeset-section-numbers-p*
   #:typeset-document #:typeset-node #:typeset-paragraph
   #:typeset-document-heading-label-map
   #:typeset-document-list-marker
   #:typeset-document-equation-label-map
   #:typeset-display-object-p
   #:typeset-numbered-equation-p
   #:typeset-document-prepare
   #:typeset-block-caption
   #:typeset-block-prefix
   #:typeset-block-paragraph-style
   #:*typeset-parent-block*
   ;; XR1 X1: 派生编号的单一来源（原始数字；装饰由消费者加）。
   #:document-numbering #:document-numbering-p
   #:document-numbering-headings #:document-numbering-heading-levels
   #:document-numbering-heading-counters
   #:document-numbering-heading-appendix-levels
   #:document-numbering-heading-order
   #:document-numbering-equations #:document-numbering-equation-order
   #:*soft-wrap-p*
   #:typeset-context #:typeset-context-metrics #:typeset-context-width
   #:typeset-context-document #:typeset-context-numbering
   #:layout-invalidate #:layout-invalidate-all
   #:layout-cache-clear
   ;; 查询
   #:layout-line-at-y #:layout-line-edge-at #:layout-line-next-row-start
   #:line-index #:make-line-index #:line-index-count #:line-index-line
   #:line-index-y-at #:line-index-height #:line-index-line-number-at-y
   #:line-index-line-at-y
   #:line-index-range-in-y #:layout-page-line-index
   #:ensure-line-boxes
   #:*lazy-boxes-threshold* #:*lazy-boxes-cache-capacity*
   #:layout-line-range-for-node #:layout-boxes-in
   #:layout-selection-rects
   ;; UD1 1.5：按路径查询版面（块/单元格里的像素 ↔ 路径位置）。
   #:map-box-tree
  
   #:layout-path-text-box-at #:layout-innermost-block-at-path
   ;; 路径版视觉行首/行尾（块内 C-a/C-e/C-k）。
   #:layout-line-edge-path-at #:layout-line-next-row-start-path
   #:layout-path-object-rect
   ;; 绘制
   #:paint-box #:paint-block-frame #:*paint-block-frames*
   #:block-frame-paint-enabled-p))
