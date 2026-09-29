;;; 包 EIKONAL.BASE 的定义：`(:use #:common-lisp)`、editing 相关的 local nickname，
;;; 以及缓冲区、分析器、视图、窗口、应用、装饰等基础协议符号的导出清单。
(cl:defpackage #:eikonal.base
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:edit        #:eikonal.text.editing)
   (#:edit.search #:eikonal.text.editing.search))

  (:export
   #:buffer
   #:standard-buffer
   #:make-empty-standard-buffer
   #:fill-buffer-from-stream
   ;; Decorations: attributes attached to a span of the buffer (see
   ;; DECORATIONS.LISP).  The layout asks a buffer for them, extensions add
   ;; them.
   #:decoration
   #:decoration-start-line
   #:decoration-start-column
   #:decoration-end-line
   #:decoration-end-column
   #:decoration-attributes
   #:decorated-buffer-mixin
   #:buffer-decorations
   #:add-decoration
   #:clear-decorations
   #:consume-decoration-change
   #:line-decoration-list
   #:decoration-attributes-at
   #:adjust-decorations-for-insertion
   #:adjust-decorations-for-deletion
   #:adjust-decorations-for-line-split
   #:adjust-decorations-for-line-join
   ;; Modes: a named state a buffer can be in - which command table its keystrokes
   ;; are looked up in, what its editor variables default to, and which view
   ;; displays it (see MODE.LISP).
   #:mode
   #:mode-name
   #:mode-description
   #:mode-parent
   #:mode-variables
   #:mode-command-table
   #:mode-view-maker
   #:define-mode
   #:register-mode
   #:find-mode
   #:all-modes
   #:mode-variable
   #:mode-mixin
   #:buffer-mode
   #:buffer-editor-variables
   #:editor-variable
   #:global-editor-variable
   ;; Objects: a directory or a file (see OBJECT.LISP).  An object is just a path
   ;; plus its kind; it owns no file contents.  It is the thing a chat session is
   ;; anchored at, so it can tell which directory it lives in and which
   ;; directories are above it.
   #:editor-object
   #:object-path
   #:object-kind
   #:object-name
   #:object-directory
   #:directory-ancestors
   #:directory-name
   #:directory-pathname-p
   #:make-object
   #:register-object
   #:find-object
   #:all-objects
   #:analyzer
   #:view
   #:view-name
   #:site
   #:window
   #:update-view-from-analyzer
   #:update-view
   #:hide-view
   #:expose-view
   #:application
   #:views
   #:climacs-error))
