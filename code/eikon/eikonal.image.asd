;;;; eikonal.image — 图片对象与 sketch 子系统：image-object 按路径延迟解码，
;;;; sketch 提供 Processing 风格的逐帧绘制。
;;;;
;;;; MG1：本系统原先是同级 checkout `eikonal.image/` 的入口系统，现在随
;;;; core 的 eikonal 文档栈分发（源码在 image/ 子目录），系统名与 Lisp 包名
;;;; 仍是 `eikonal.image`：`eikonal.pdf`、`eikonal.markdown` 与 core 聊天的可选
;;;; APNG 都按系统名加载它，不因合并改接口。
;;;; SK2：sketch 也收进 image 子系统（源码 image/sketch/，系统定义在包根
;;;; eikonal.sketch.asd）；本系统依赖它，加载 image 即带 sketch。
;;;;
;;;; 解码推迟到第一次度量/绘制，所以打开文档不要求本机有 bitmap reader，也不要求
;;;; 图片文件就在手边；缺图时画占位框，另存时仍写回原来的来源。
(defsystem "eikonal.image"
  :version "1.0.0"
  :license "BSD"
  :description "Image objects for eikonal plus the eikonal.sketch subsystem: lazy decoding, SVG, APNG playback, sketch drawing"
  ;; 对象插件只依赖公共 API 与 CLIM 的位图/绘图类型。
  :depends-on ("eikonal.api"
               "eikonal.editor.api"
               "eikonal.clim"
               "eikonal.conditions"
               ;; Image/figure implementation integration with the document model;
               ;; the direction is content subsystem -> core model.
               "eikonal.eikon"
               "eikonal.page"
               "eikonal.typesetting"
               ;; SK2：sketch 是 image 的子系统，源码在 image/sketch/，
               ;; 系统定义在包根的 eikonal.sketch.asd；加载 image 即带 sketch。
               "eikonal.sketch"
               ;; 异步解码：后台线程解完再请编辑器重画一次。
               "bordeaux-threads")
  :serial t
  :components ((:module "image"
                :serial t
                :components ((:file "packages")
                             (:file "provider")
                             (:file "svg")
                             (:file "animation")
                             (:file "apng")
                             (:file "image")
                             (:file "dsl-data")
                             (:file "dsl")
                             (:file "figure")
                             (:file "eikon-image-commands")))))
