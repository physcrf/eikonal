;;;; eikonal.export — 已排版内容 → 文件（PNG / SVG / LaTeX）。
;;;;
;;;; EX1.2/EX1.3 的核心：页面模型、排版/分页、后端协议与 PNG/SVG 后端。
;;;; 页面几何来自 eikonal.typesetting，绘制走 eikonal.typesetting.clim（与 GUI
;;;; 同一套 painter），格式编码只在这里。
(defsystem "eikonal.export"
  :version "1.0.0"
  :license "BSD"
  :description "eikonal 输出层：PNG / SVG / LaTeX"
  :depends-on ("eikonal.clim"
               "eikonal.clim.raster-image"
               ;; PNG 编码（opticl）是**按需**加载：窗格 SVG 不需要 bitmaps/opticl，
               ;; 提前加载会给 GUI 镜像多背一份编码栈（2026-11-27 实测镜像 +100MB）。
               ;; 见 png.lisp 的 WRITE-PNG-FILE。
               "eikonal.typesetting"
               ;; EX1.1：与 GUI 共用的度量、样式上下文与绘制遍历。
               "eikonal.typesetting.clim"
               "eikonal.document"
               "eikonal.theme"
               "eikonal.base"
               ;; 读 FreeType face 的 family_name（SVG font-family）。
               "cffi")
  :serial t
  :components ((:file "packages")
               (:file "model")
               (:file "layout")
               (:file "backend")
               (:file "png")
               (:file "svg")
               (:file "api"))
  :in-order-to ((test-op (test-op "eikonal.export/tests"))))

;;;; LaTeX 后端单独成系统：它需要语义投影（eikonal.document/math/image），
;;;; 不跑 TeX 引擎，也不把 GUI 塞进基础系统。
(defsystem "eikonal.export/latex"
  :version "1.0.0"
  :license "BSD"
  :description "eikonal.export 的 LaTeX 后端（语义投影，不编译）"
  :depends-on ("eikonal.export"
               "eikonal.document"
               "eikonal.math"
               "eikonal.image"
               ;; XR1 的编号/引用/图题/bib 索引住在 eikonal.eikon；本系统只做
               ;; 后端适配（见 latex.lisp 头注释）。
               "eikonal.eikon")
  :serial t
  :components ((:file "latex")
               ;; The eikon/book semantic projection moved out of eikonal.eikon;
               ;; it is compiled as part of the on-demand export/latex system.
               (:file "eikonal-latex")))

(defsystem "eikonal.export/tests"
  :description "eikonal.export 的审计脚本（页面几何 / PNG / SVG / 依赖）"
  :depends-on ("eikonal.export"
               ;; 测试直接读 PNG 像素（opticl）；基础系统只在写 PNG 时懒加载。
               "eikonal.clim.bitmaps")
  :components ((:module "tests"
                :serial t
                :components ((:file "package")
                             (:file "golden-cases")
                             (:file "page-model")
                             (:file "png")
                             (:file "svg")
                             (:file "golden")
                             (:file "dependencies"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call '#:eikonal.export.tests '#:run-export-tests)
               (error "eikonal.export tests failed"))))

(defsystem "eikonal.export/latex/tests"
  :description "eikonal.export/latex 的审计（语义投影经导出 API，不跑 TeX）"
  :depends-on ("eikonal.export/latex")
  :components ((:module "latex-tests"
                :serial t
                :components ((:file "latex"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call '#:eikonal.export.latex.tests
                                       '#:run-latex-export-tests)
               (error "eikonal.export/latex tests failed"))))
