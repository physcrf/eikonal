(defsystem "eikonal.chat"
  ;; 语言中立的聊天模型与后端协议：不认识 CLIM，也不认识 dsh。真正的模型后端在别的
  ;; 系统里（EIKONAL.CHAT.DSH），加载时自己登记进后端的登记表。
  :depends-on ("eikonal.base")
  :serial t
  :components ((:file "packages")
               (:file "chat")))