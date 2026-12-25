;;; eikonal.eikon：eikonal 全量文档模式（`.eikon`）。
;;;
;;; 它是 core 内的文档栈：通过 EIKONAL.API 的公共面注册文件格式、模式与命令。
;;; 公式/图片/sketch 由可选内容子系统提供，通过行内对象协议接入。
(defpackage #:eikonal.eikon
  (:use #:common-lisp)
  (:local-nicknames
   (#:api #:eikonal.editor.api)
   (#:base #:eikonal.base)
   (#:doc #:eikonal.document)
   (#:clim #:eikonal.clim)
   (#:mini #:eikonal.clim.esa.minibuffer)
   (#:tbl #:eikonal.clim.esa.command-table-manipulation))

  (:export
   ;; 文档对象与页面 codec
   #:eikon-document
   #:make-eikon-document
   #:eikon-document-from-page
   #:eikon-document-load
   #:eikon-document-save
   #:eikon-document-form
   #:eikon-document-elements
   #:write-eikon-document-to-stream
   #:eikon-document-modified-p
   ;; SK1.2：sketch 演示动画对象
   #:sketch-object
   #:sketch
   #:sketch-object-path
   #:sketch-object-class-name
   #:sketch-object-width
   #:sketch-object-height
   #:sketch-object-fps
   #:sketch-object-params
   #:sketch-object-alt
   #:sketch-object-snapshot-frame
   #:sketch-object-instance
   #:sketch-object-failure
   #:sketch-object-paused-p
   #:sketch-object-focused-p
   #:sketch-object-running-p
   #:sketch-object-resolved-path
   #:sketch-object-run
   #:sketch-object-pause
   #:sketch-object-resume
   #:sketch-object-reset
   #:sketch-object-stop
   #:sketch-object-at-point
   #:sketch-object-type
   #:sketch-object-focus
   #:sketch-object-blur
   #:sketch-object-caret-on-p
   #:sketch-focus-active-p
   #:sketch-focused-object
   #:sketch-focus-state-of
   #:sketch-focus-state-object
   ;; 页头字段与 style（BK1 P1）
   #:eikon-document-header-fields
   #:eikon-document-field
   #:eikon-document-style
   #:eikon-document-style-name
   #:eikon-document-style-missing-p
   #:+eikon-style-contract+
   #:eikon-style
   #:eikon-style-p
   #:eikon-style-name
   #:eikon-style-system
   ;; XR1 X1：引用索引（label/identity/派生编号）。
   #:cross-reference-entry #:cross-reference-entry-kind #:cross-reference-entry-number
   #:cross-reference-entry-label #:cross-reference-entry-object #:cross-reference-entry-node
   #:cross-reference-entry-path #:cross-reference-entry-caption #:cross-reference-entry-level
   #:cross-reference-duplicate #:cross-reference-duplicate-label #:cross-reference-duplicate-kind
   #:cross-reference-duplicate-object #:cross-reference-duplicate-node
   #:cross-reference-duplicate-path
   #:eikon-cross-reference-index
   #:cross-reference-index #:cross-reference-index-p
   #:cross-reference-index-entries #:cross-reference-index-by-identity
   #:cross-reference-index-by-label #:cross-reference-index-duplicates
   #:cross-reference-index-unresolved #:cross-reference-index-unloaded
   #:cross-reference-index-clear-cache
   #:cross-reference-index-citations
   #:cross-reference-index-citation-order
   #:cross-reference-index-citation-sites
   #:cross-reference-index-cross-reference-sites
   #:document-citation-record #:document-citation-number
   #:document-citation-label
   #:eikon-bibliography-lines
   #:eikon-citation-display-body
   #:eikon-citation-title
   #:eikon-citation-numeric-p #:eikon-citation-style
   #:eikon-install-citation-provider
   #:cross-reference-normalize-label
   #:cross-reference-entry-by-identity #:cross-reference-entry-by-label
   #:cross-reference-entry-by-node
   ;; XR1 X2：引用对象。
   #:cross-reference #:make-cross-reference
   #:xref
   #:cross-reference-identity #:cross-reference-label #:cross-reference-path
   #:cross-reference-display-text
   #:cross-reference-index-entry #:cross-reference-display-text
   #:relink-cross-references #:ensure-cross-reference-labels
   ;; XR1 X3：图对象。
   #:figure-object #:make-figure #:figure
   #:figure-image #:figure-caption #:figure-label
   #:figure-display-caption #:figure-resolved-caption
   #:eikon-style-contract
   #:eikon-style-extends
   #:eikon-style-levels
   #:eikon-style-roles
   #:eikon-style-numbering
   #:eikon-style-display-slots
   #:eikon-document-display-functions #:eikon-document-display-helpers
   #:eikon-heading-display-context
   #:eikon-heading-slot-value
   #:eikon-heading-number-for-node #:eikon-heading-name-for-node
   #:eikon-heading-label-for-node #:eikon-heading-label-string
   #:eikon-heading-reference-label
   #:eikon-list-marker-value #:eikon-list-marker-default
   #:eikon-equation-slot-value #:eikon-equation-default-label
   #:eikon-footnote-default-marker
   #:citation-entry-label #:citation-key-from-label
   #:cross-reference-entry-citation-key
   #:eikon-reference-label-value
   #:eikon-object-slot-value #:eikon-caption-prefix-for-entry
   #:eikon-front-matter-label-value #:eikon-metadata-label-value
   #:eikon-toc-entry-value #:eikon-list-of-entry-value
   #:eikon-citation-label-value #:eikon-bibliography-entry-value
   #:eikon-display-required-providers
   #:eikon-display-context-revision-token
   #:eikon-display-context-snapshot
   #:eikon-validate-display-configuration
   #:eikon-document-set-display-functions
   #:eikon-document-set-display-helpers
   #:eikon-clear-display-slot-cache
   #:eikon-style-cross-references
   #:eikon-style-citation
   #:eikon-style-toc
   #:eikon-style-title-page
   #:eikon-style-includes
   #:eikon-style-page
   #:eikon-style-exports
   #:eikon-style-commands
   #:eikon-style-capabilities
   #:eikon-style-hooks
   #:define-eikon-style
   #:find-eikon-style
   #:list-eikon-styles
   #:unregister-eikon-style
   #:check-style-conformance
   #:register-eikon-header-field
   #:eikon-header-field-known-p
   #:list-eikon-header-fields
   #:eikon-load-style
   ;; include / 生成块 / 骨架（BK1 P2）
   #:eikon-include-block-p
   #:eikon-generated-block-p
   #:eikon-include-path
   #:eikon-include-status
   #:eikon-include-error
   #:eikon-include-resolved-path
   #:eikon-prepare-include-node
   #:eikon-include-load
   #:eikon-load-includes
   #:eikon-unload-include
   #:eikon-unload-all-includes
   #:eikon-save-include
   #:eikon-save-dirty-includes
   #:eikon-save-elements
   #:eikon-heading-skeleton
   #:eikon-update-generated-blocks
   #:eikon-generated-block-children
   #:eikon-style-representable-p
   #:eikon-document-set-style
   #:eikon-latex-escape
   #:eikon-latex-blocks
   ;; DE1.4/EX1: provider-owned block exporters.
   #:register-eikon-block-exporter
   #:unregister-eikon-block-exporter
   #:find-eikon-block-exporter
   #:register-eikon-inline-object-exporter
   #:unregister-eikon-inline-object-exporter
   #:find-eikon-inline-object-exporter
   ;; DE1.4/EX1: provider-owned generated blocks.
   #:register-eikon-generated-block
   #:unregister-eikon-generated-block
   #:find-eikon-generated-block
   #:eikon-generated-block-kind-p
   ;; DE1.4/EX1: provider default cross-reference kinds.
   #:register-eikon-cross-reference-kind
   #:unregister-eikon-cross-reference-kind
   #:find-eikon-cross-reference-kind
   #:eikon-effective-cross-reference-spec
   #:eikon-effective-cross-reference-specs
   ;; DE1.4/EX1: provider block-prefix registry.
   #:register-eikon-block-prefix
   #:unregister-eikon-block-prefix
   #:find-eikon-block-prefix
   #:eikon-export-latex
   #:eikon-export-pdf
   #:eikon-citation-keys-of-object
   #:eikon-citation-label
   #:eikon-document-citation-summary
   #:eikon-document-bibliography-field
   #:eikon-document-bibliography-database
   #:eikon-resolve-bibliography-path
   #:eikon-load-document-bibliography
   #:eikon-citation-summary
   #:eikon-export-book-pdf
   #:eikon-heading-slug
   #:eikon-heading-id
   #:eikon-anchor-entries
   #:eikon-anchor-entry
   #:eikon-anchor-position
   #:eikon-anchor-target-parts
   #:eikon-anchor-target-p
   #:eikon-goto-anchor-in-document
   #:eikon-resolve-anchor-path
   #:eikon-open-anchor-link
   #:eikon-goto-anchor
   #:eikon-heading-targets
   #:eikon-heading-target-label
   #:eikon-goto-heading
   #:eikon-chapters
   #:eikon-chapter-position
   #:eikon-chapter-at-position
   #:eikon-next-chapter-position
   #:eikon-next-chapter
   #:eikon-previous-chapter
   #:eikon-goto-chapter
   #:*eikon-auto-load-includes*
   ;; 嵌入文档（第一版：只读引用）
   #:embedded-document-object
   #:make-embedded-document
   #:embedded-document
   #:embed
   #:embedded-document-object-p
   #:embedded-document-path
   #:embedded-document-title
   #:embedded-document-read-only-p
   #:embedded-document-resolved-path
   #:embedded-document-missing-p
   ;; DE1.3：行内脚注对象
   #:footnote
   #:footnote-object
   #:footnote-object-p
   #:make-footnote
   #:footnote-body
   #:footnote-number
   #:footnote-marker-text
   #:eikon-update-footnotes
   ;; 模式与格式注册
   #:eikon-mode
   #:register-eikon-format
   #:unregister-eikon-format
   #:eikon-save-as
   #:eikon-import-document
   ;; 命令
   #:eikon-insert-link
   #:eikon-insert-document
   #:eikon-open-at-point
   #:eikon-edit-object
   #:eikon-exit-footnote-edit
   #:eikon-insert-heading
   #:eikon-insert-section
   #:eikon-insert-subsection
   #:eikon-insert-subsubsection
   #:eikon-insert-list
   #:eikon-insert-quote
   #:eikon-insert-abstract
   #:eikon-insert-keywords
   #:eikon-insert-code
   #:eikon-insert-table
   #:eikon-toggle-read-only))
