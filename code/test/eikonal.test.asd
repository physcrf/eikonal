;;;; eikonal.test --- 全项目的一键自检（GT1，2026-11-30）。
;;;;
;;;; (asdf:test-system "eikonal.test") 在**干净镜像**里按顺序跑：
;;;;
;;;;   1. eikonal.document/tests    --- document 协议纯层套件
;;;;   2. eikonal.typesetting/tests --- typesetting 纯层套件
;;;;   3. eikonal.checks            --- 4 条核心数据完整性检查（会加载 editor）
;;;;
;;;; 顺序重要：typesetting 的行内对象测试要在 `eikonal.typesetting.clim` 之前跑
;;;; （CLIM 的同名 TYPESET-NODE 方法会覆盖测试里的 stub），所以纯层先跑、editor
;;;; 后加载。`eikonal.editor` 自己的 test-op 只指向 eikonal.checks。
(defsystem "eikonal.test"
  :version "1.0.0"
  :license "BSD"
  :description "Run the eikonal pure-layer suites and core checks (in-process)"
  :depends-on ("eikonal.document/tests"
               "eikonal.typesetting/tests"
               "eikonal.chat/tests"
               ;; FM1.1：焦点模型纯层（不加载 CLIM）；先于 editor 检查跑。
               "eikonal.focus/tests")
  :components ((:file "all"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.test :run-all)
               (error "eikonal tests failed"))))
