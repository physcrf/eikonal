(defsystem "eikonal.typesetting"
  :version "1.0.0"
  :license "BSD"
  :description "文本排版内核：盒模型、度量、断行、布局与查询"
  :depends-on ("eikonal.document")
  :serial t
  :in-order-to ((test-op (test-op "eikonal.typesetting/tests")))
  :components ((:file "packages")
               (:file "box")
               ;; CM3 T2：行携带位置 + 内容行索引 + 缝隙几何/命中（只依赖盒）。
               (:file "content-lines")
               (:file "metrics")
               (:file "engine-types")
               (:file "engine")
               (:file "engine-text")
               (:file "engine-lines")
               ;; XR1 X1: 文档编号的单一来源（layout/TOC/引用索引共用）。
               (:file "numbering")
               (:file "engine-document")
               (:file "line-index")
               (:file "query")
               ;; 按路径查询版面（UD1 1.5 第二片）：块/单元格里的像素 ↔ 路径位置。
               (:file "query-paths")
               (:file "pages")
               (:file "paint")))

(defsystem "eikonal.typesetting/tests"
  :version "1.0.0"
  :description "typesetting 内核：固定度量、几何快照、增量等价"
  :depends-on ("eikonal.typesetting" "fiveam")
  :components ((:module "test"
                :serial t
                :components ((:file "packages")
                             (:file "fixed-metrics")
                             (:file "snapshots")
                             (:file "incremental")
                             (:file "line-break")
                             (:file "table")
                             (:file "query")
                             (:file "line-index")
                             (:file "lazy")
                             (:file "pages")
                             (:file "numbering")
                             ;; CM3 T2: line positions, content-line index,
                             ;; stop geometry and pixel hit tests.
                             (:file "content-lines")
                             (:file "caret"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.typesetting.tests
                                      :run-typesetting-tests)
               (error "typesetting tests failed"))))
