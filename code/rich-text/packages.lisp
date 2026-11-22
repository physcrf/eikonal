;;; 包 EIKONAL.RICH-TEXT：一个字符串加属性组成的行内对象，以及内容样式的唯一入口。
;;;
;;; 它现在是核心系统：依赖 editor.base / clim（base 随 editor.base 进来），不再依赖
;;; eikonal.api。
;;; 为了让 rich-text.lisp 继续用 API: 前缀，这里定义一个窄的私有重导出包
;;; EIKONAL.RICH-TEXT.API，只导出它真正用到的符号。

(cl:defpackage #:eikonal.rich-text.api
  (:use #:common-lisp)

  (:import-from #:eikonal.editor.base
                #:insert-document-object
                #:insert-document
                #:insert-characters
                #:current-buffer
                #:refresh-current-pane
                #:define-user-command
                #:define-internal-command
                #:global-table
                #:inline-object-presentation-type
                #:inline-object-p
                #:inline-object-metrics
                #:draw-inline-object)

  (:import-from #:eikonal.base
                #:add-decoration
                #:buffer-decorations
                #:decoration-attributes
                #:decoration-start-line
                #:decoration-end-line
                #:decoration-start-column
                #:decoration-end-column
                #:replace-decorations
                #:make-decoration
                #:line-decoration-list
                #:decoration-covers-p
                #:document-decoration-presentation-p
                #:document-decoration-object
                #:document-value-form)

  (:import-from #:eikonal.text.editing
                #:point
                #:cursor-line-number
                #:cursor-column
                #:buffer-line-width)

  (:import-from #:eikonal.document
                #:rich-text-object
                #:document-object-plain-text)

  (:export
   #:insert-document-object
   #:insert-document
   #:insert-characters
   #:current-buffer
   #:refresh-current-pane
   #:define-user-command
   #:define-internal-command
   #:global-table
   #:inline-object-presentation-type
   #:inline-object-p
   #:inline-object-metrics
   #:draw-inline-object
   #:document-object-plain-text
   #:add-decoration
   #:buffer-decorations
   #:decoration-attributes
   #:decoration-start-line
   #:decoration-end-line
   #:decoration-start-column
   #:decoration-end-column
   #:replace-decorations
   #:make-decoration
   #:line-decoration-list
   #:decoration-covers-p
   #:document-decoration-presentation-p
   #:document-decoration-object
   #:document-value-form
   #:point
   #:cursor-line-number
   #:cursor-column
   #:buffer-line-width
   #:rich-text-object))

(cl:defpackage #:eikonal.rich-text
  (:use #:common-lisp)
  (:local-nicknames
   (#:api #:eikonal.rich-text.api))
  (:export
   #:rich-text
   #:make-rich-text
   #:rich-text-text
   #:rich-text-attributes
   #:refresh-rich-text-decorations
   #:refresh-rich-text-in-frame
   #:rich-text-at-point
   #:insert-rich-text
   ;; UI content styles: help/chat/package list/warnings resolve faces here.
   #:content-face-ink
   #:content-face-background
   #:content-face-text-style
   #:content-face-underline-p))
