(defsystem "eikonal.cluffer.document"
  :description "Cluffer 缓冲区的 document 视图：节点缓存、索引、坐标换算"
  :license "BSD"
  :depends-on ("eikonal.cluffer" "eikonal.document" "bordeaux-threads")
  :serial t
  :components ((:file "document/packages")
               (:file "document/view")))
