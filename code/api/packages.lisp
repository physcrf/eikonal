;;; EIKONAL.API：PB1 收窄后的协议 + 入口（80 个导出）。
;;;
;;; 这是给不依赖 GUI 的扩展用的面：document 协议、模式/文件类型注册、页面与
;;; file-format 入口、主题、包生命周期。GUI/命令/窗口/eval 的导出搬到了
;;; EIKONAL.EDITOR.API（PB1 Phase B）。
;;;
;;; 依赖只有 base / document / theme / package；editor 与 chat 不再出现在这里。
(cl:defpackage #:eikonal.api
  (:use #:common-lisp)

  (:import-from #:eikonal.base

                #:define-mode
                #:define-minor-mode
                #:define-global-minor-mode
                #:define-file-type
                #:define-file-association
                #:define-interpreter-mode
                #:find-mode
                #:find-mode-for-pathname
   #:mode-lighter
                #:mode-lighter
                #:register-document-format
                #:unregister-document-format
                #:document-format-for-path
                #:tree-document
                #:make-tree-document
                #:tree-document-load
                #:tree-document-save
                #:load-document
                #:load-document-from-stream
                #:write-document-to-stream
                #:+document-format-version+
                #:document-elements
                #:document-read-only-p
                #:buffer-text
                #:buffer-read-only-p
                #:document-file-p
)
  (:import-from #:eikonal.document

                #:node
                #:node-kind
                #:node-children
                #:node-text
                #:node-object
                #:node-block-kind
                #:node-attributes
                #:node-plain-text
                #:text-run
                #:make-text-run
                #:line-break
                #:make-line-break
                #:inline-object
                #:make-inline-object
                #:make-block
                #:document-node-count
                #:document-node-at
                #:document-nodes
                #:document-insert
                #:document-delete
                #:document-replace
                #:document-fragment
                #:document-plain-text
                #:document-position
                #:document-position-index
                #:document-position-offset
                #:document-position-path
                #:make-document-position
                #:make-document-position-path
                #:position=
                #:position<
                #:document-range
                #:document-range-start
                #:document-range-end
                #:make-document-range
                #:range-empty-p
                #:document-annotations
                #:annotation
                #:annotation-start
                #:annotation-end
                #:annotation-attributes
                #:make-annotation
)
  (:import-from #:eikonal.theme

                #:defface
                #:face-ink
                #:face-text-style
                #:theme-face-ink
                #:theme-face-text-style
                #:load-theme
                #:enable-theme
                #:disable-theme
)
  (:import-from #:eikonal.package

                #:register-package-lifecycle
                #:list-runtime-packages
)
  (:export
   ;; Generated from code/api/api-manifest.sexp by tools/api-manifest.py --write.
   ;; Do not edit this block by hand; edit the manifest and regenerate.
   ;; Stability layers live in the same manifest; docstrings live in code/api/surface.lisp.
   #:node
   #:node-kind
   #:node-children
   #:node-text
   #:node-object
   #:node-block-kind
   #:node-attributes
   #:node-plain-text
   #:text-run
   #:make-text-run
   #:line-break
   #:make-line-break
   #:inline-object
   #:make-inline-object
   #:make-block
   #:document-node-count
   #:document-node-at
   #:document-nodes
   #:document-insert
   #:document-delete
   #:document-replace
   #:document-fragment
   #:document-plain-text
   #:document-position
   #:document-position-index
   #:document-position-offset
   #:document-position-path
   #:make-document-position
   #:make-document-position-path
   #:position=
   #:position<
   #:document-range
   #:document-range-start
   #:document-range-end
   #:make-document-range
   #:range-empty-p
   #:document-annotations
   #:annotation
   #:annotation-start
   #:annotation-end
   #:annotation-attributes
   #:make-annotation
   #:define-mode
   #:define-minor-mode
   #:define-global-minor-mode
   #:define-file-type
   #:define-file-association
   #:define-interpreter-mode
   #:find-mode
   #:find-mode-for-pathname
   #:mode-lighter
   #:register-document-format
   #:unregister-document-format
   #:document-format-for-path
   #:tree-document
   #:make-tree-document
   #:tree-document-load
   #:tree-document-save
   #:load-document
   #:load-document-from-stream
   #:write-document-to-stream
   #:defface
   #:theme-face-ink
   #:theme-face-text-style
   #:api-stability
   #:api-stable-p
   #:api-symbols
   #:+document-format-version+
   #:document-elements
   #:document-read-only-p
   #:buffer-text
   #:buffer-read-only-p
   #:document-file-p
   #:face-ink
   #:face-text-style
   #:load-theme
   #:enable-theme
   #:disable-theme
   #:register-package-lifecycle
   #:list-runtime-packages
   ))
