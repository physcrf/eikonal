;;; EIKONAL.EXTENSIONS 的包：扩展清单、插件目录发现、按需加载与生命周期。
;;;
;;; 这一层只碰 ASDF 与文件系统，不碰 CLIM。界面（M-x list-plugins 等）在
;;; EIKONAL.EDITOR 的 PLUGINS.LISP 里，通过运行时查符号调用这里，于是核心编辑器
;;; 仍然可以在不加载插件管理器的情况下构建。
(cl:defpackage #:eikonal.extensions
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base))
  (:export
   ;; 清单与加载
   #:*known-extensions*
   #:*default-extensions*
   #:register-known-extension
   #:list-extensions
   #:load-extension
   #:load-extensions
   #:load-default-extensions
   #:extension-loaded-p
   #:extension-enabled-p
   #:disable-extension
   #:enable-extension
   #:unload-extension
   #:retire-extension
   #:extension-disabled-error

   ;; 插件目录与清单（Phase 1）
   #:*plugin-directories*
   #:default-plugin-directories
   #:plugin-manifest-path
   #:read-plugin-manifest
   #:register-manifest
   #:discover-plugins
   #:plugin-summary-lines

   ;; 插件 API 版本
   #:+plugin-api-version+
   #:plugin-api-version
   #:plugin-api-compatible-p
   #:plugin-api-incompatible-error
   #:plugin-api-incompatible-error-extension
   #:plugin-api-incompatible-error-required
   #:plugin-api-incompatible-error-supported

   ;; 生命周期
   #:register-plugin-lifecycle
   #:plugin-initialize
   #:plugin-teardown
   #:load-plugin
   #:unload-plugin))
