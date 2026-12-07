(defsystem "eikonal.fold"
  :version "1.0.0"
  :license "BSD"
  ;; 语言中立的折叠机制：只有展开状态与相邻项分组，不认识消息、工具、document，
  ;; 也不认识 CLIM。它是**核心 ASDF 系统**（没有 eikonal-package.sexp），随
  ;; EIKONAL.EDITOR 一起构建；EIKONAL.CHAT / EIKONAL.EDITOR 直接依赖它。
  ;;
  ;; 聊天语义（哪些消息该折、摘要写什么、图标/标题）留在 EIKONAL.CHAT；
  ;; 画框、命中、快捷键留在 EIKONAL.EDITOR。见 documentation/chat.md。
  :serial t
  :components ((:file "packages")
               (:file "state")
               (:file "group")))
