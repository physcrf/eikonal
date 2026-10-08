(defsystem "eikonal.base"
  :depends-on ("eikonal.cluffer"

               "eikonal.text.editing")
  :serial t
  :components ((:file "packages")
               (:file "buffer")
               ;; 模式：要在 STANDARD-BUFFER 之前（那个类把 MODE-MIXIN 混进去），
               ;; 在 BUFFER 之后（默认方法要特化到 BUFFER 上）。
               (:file "mode")
               (:file "decorations")
               ;; 撤销/重做：要在 STANDARD-BUFFER 之前（那个类把 UNDOABLE-BUFFER-MIXIN
               ;; 混进去），在 DECORATIONS 之后（装饰的写入口也要记一笔）。
               (:file "undo")
               (:file "standard-buffer")
               (:file "analyzer")
               (:file "view")
               (:file "view-name")
               (:file "application")
               ;; 对象（一个目录或一个文件）：只记路径，与界面管理器无关。
               (:file "object")
               ;; 文件的读与写：正文怎么取、改没改，以及 eikonal 文档（.eik）的编解码。
               (:file "file-io")
               (:file "conditions")))
