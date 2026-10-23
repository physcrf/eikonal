;;; eikonal.api：给插件用的稳定入口。
;;;
;;; 插件不应该依赖 `EIKONAL.EDITOR.BASE::` 这种内部符号。这个包把定义模式、文件类型、
;;; 命令、按键、视图和钩子所需的最小集合重新导出；插件清单里的 :API-VERSION 就是对着
;;; 这一层说的。CLIM 自己的 `MAKE-TEXT-STYLE` / `+RED+` 等仍从 `EIKONAL.CLIM` 取。
(cl:defpackage #:eikonal.api
  (:use #:common-lisp)

  (:import-from #:eikonal.base
                #:define-mode
                #:define-minor-mode
                #:define-global-minor-mode
                #:define-file-type
                #:define-file-association
                #:define-interpreter-mode
                #:define-hook
                #:add-hook
                #:remove-hook
                #:add-decoration
                #:clear-decorations
                #:buffer-text
                #:make-empty-standard-buffer
                #:standard-buffer
                #:analyzer
                #:buffer
                #:define-extension)

  (:import-from #:eikonal.editor.base
                #:define-command
                #:bind-key
                #:read-minibuffer-line
                #:make-eikonal.clim.view
                #:current-buffer
                #:insert-document)

  (:import-from #:eikonal.editor.fundamental-view
                #:fundamental-table
                #:fundamental-view
                #:text-style-function
                #:invalidate-layout)

  (:import-from #:eikonal.syntax.fundamental
                #:view)

  (:import-from #:eikonal.esclados.minibuffer
                #:display-message)

  (:import-from #:eikonal.extensions
                #:plugin-api-version
                #:register-plugin-lifecycle
                #:list-plugins
                #:load-plugin
                #:unload-plugin)

  (:export
   ;; 模式与文件类型
   #:define-mode
   #:define-minor-mode
   #:define-global-minor-mode
   #:define-file-type
   #:define-file-association
   #:define-interpreter-mode

   ;; 命令、按键与读输入
   #:define-command
   #:bind-key
   #:read-minibuffer-line
   #:display-message
   #:current-buffer

   ;; 视图
   #:view
   #:fundamental-view
   #:fundamental-table
   #:text-style-function
   #:invalidate-layout
   #:make-eikonal.clim.view
   #:analyzer
   #:buffer

   ;; 对象与装饰
   #:add-decoration
   #:clear-decorations
   #:insert-document
   #:buffer-text
   #:make-empty-standard-buffer
   #:standard-buffer

   ;; 钩子
   #:define-hook
   #:add-hook
   #:remove-hook

   ;; 插件自身
   #:define-extension
   #:plugin-api-version
   #:register-plugin-lifecycle
   #:list-plugins
   #:load-plugin
   #:unload-plugin))
