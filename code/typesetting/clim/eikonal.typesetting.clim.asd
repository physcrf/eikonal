;;;; eikonal.typesetting.clim — 排版盒的 CLIM 绘制后端。
;;;;
;;;; EX1.1：从 `eikonal.editor.base` 下沉 `clim-metrics`、文本/样式解析、
;;;; `paint-typeset-layout` 与行内对象协议。GUI 与导出层共用这一层；这里只
;;;; 认识 CLIM 设备与 document/typesetting 协议，不加载 editor/eikon/chat。
(defsystem "eikonal.typesetting.clim"
  :version "1.0.0"
  :license "BSD"
  :description "排版盒的 CLIM 绘制后端：度量、样式、绘制遍历、行内对象"
  :depends-on ("eikonal.clim"
               "eikonal.typesetting"
               "eikonal.document"
               "eikonal.theme"
               "eikonal.base"
               ;; WITH-NOTED-ERRORS 现在住在条件系统（不再由本后端定义）。
               "eikonal.conditions")
  :serial t
  :components ((:file "packages")
               ;; CLIM 度量后端（measure-run / style-ascent/descent）。
               (:file "metrics")
               ;; 行内对象：不是字符的项自报尺寸并自绘。
               (:file "inline-objects")
               ;; pattern / box-object / placeholder 的现成实现。
               (:file "inline-object-boxes")
               ;; 文本样式解析与 RENDER-TEXT。
               (:file "style")
               ;; 共享样式上下文（标题字号、行内代码底色、代码块行高）。
               (:file "style-context")
               ;; painter 与盒/painter 定义。
               (:file "paint")
               ;; 叶子绘制、结构盒方法与 PAINT-TYPESET-LAYOUT。
               (:file "paint-boxes")
               ;; 块框：代码卡 / 表格框 / 引用条 / 规则线。
               (:file "block-frames")
               ;; CG1.3：块级 output record（bbox 来自 layout box，replay 走块 painter）。
               (:file "block-record")
               (:file "highlight-record")))
