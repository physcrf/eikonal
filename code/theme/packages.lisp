;;; EIKONAL.THEME 的包：命名 face、主题对象、加载/启用/停用与颜色换算。
;;;
;;; 这一层只依赖 EIKONAL.CLIM（颜色与 text style），不依赖编辑器：主题文件可以单独加载、
;;; 单独测试，也可以被插件包分发。界面在 EIKONAL.EDITOR 里把 face 接到实际绘制上。
(cl:defpackage #:eikonal.theme
  (:use #:common-lisp)
  (:local-nicknames
   (#:clim #:eikonal.clim))

  (:export
   ;; face 注册表
   #:face
   #:face-name
   #:face-default-spec
   #:face-documentation
   #:face-source
   #:defface
   #:find-face
   #:all-faces
   #:face-attribute
   #:face-foreground
   #:face-background
   #:face-text-style
   #:face-ink
   #:face-background-ink
   #:theme-face-text-style
   #:theme-face-ink
   #:theme-face-background-ink
   #:set-face-attribute
   #:custom-set-faces
   #:reset-face
   #:*face-overrides*

   ;; 主题对象与定义
   #:theme
   #:theme-name
   #:theme-documentation
   #:theme-kind
   #:theme-source
   #:theme-enabled-p
   #:find-theme
   #:all-themes
   #:deftheme
   #:provide-theme
   #:custom-theme-set-faces
   #:custom-theme-set-variables
   #:custom-theme-set-settings
   #:apply-theme-settings
   #:theme-setting-settings
   #:*theme-setting-hook*
   #:theme-face-settings
   #:theme-variable-settings

   ;; 加载与启用
   #:load-theme
   #:enable-theme
   #:disable-theme
   #:custom-enabled-themes
   #:*custom-enabled-themes*
   #:theme-variable-value
   #:theme-file
   #:theme-load-path
   #:*theme-load-path*
   #:custom-theme-directory
   #:available-theme-names
   #:theme-summary-lines
   #:describe-theme-lines

   ;; 主题变化钩子
   #:*theme-change-hook*
   #:add-theme-change-hook
   #:remove-theme-change-hook
   #:note-theme-change

   ;; 显示条件（布局/颜色能力；主题文件里写 (((background dark)) ...) 时用）
   #:*theme-display-background*
   #:*theme-display-colors*
   #:*theme-display-type*

   ;; 条件
   #:theme-error
   #:theme-error-name
   #:theme-not-found-error
   #:theme-not-found-error-name
   #:theme-load-error
   #:theme-load-error-path
   #:theme-load-error-cause
   #:face-error
   #:unknown-face-error
   #:unknown-face-error-name))
