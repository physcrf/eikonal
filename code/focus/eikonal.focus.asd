;;;; eikonal.focus --- FM1 焦点模型协议（navigable/cursor/binding/projection）。
;;;;
;;;; FM1.1 先落协议与事务形态：deftype、条件、值类型、generic、focus-plan、
;;;; with-focus-transition/journal、damage 代数与 cursor-delta。具体适配
;;;; （文本文档 / picker / 窗口表）在 FM1.2–FM1.5 分片加，不往这里堆。
;;;;
;;;; 纯 CL：不依赖 CLIM / eikonal.base；宿主 frame 是离屏 FOCUS-FRAME，真 GUI
;;;; frame 在 FM1.3 继承它。加载顺序：protocol -> types -> transaction -> manager
;;;; -> projection。
(defsystem "eikonal.focus"
  :version "0.2.0"
  :license "BSD"
  :description "FM1/FM2 焦点模型：navigable/cursor/binding/projection + 全局焦点管理器（纯层）"
  :serial t
  :depends-on ()
  :in-order-to ((test-op (test-op "eikonal.focus/tests")))
  :components ((:file "packages")
               (:file "protocol")
               (:file "types")
               (:file "transaction")
               (:file "manager")
               (:file "manager-path")
               (:file "projection")
               (:file "picker")))

(defsystem "eikonal.focus/tests"
  :version "0.1.0"
  :license "BSD"
  :description "eikonal.focus 纯层断言：类型/几何/damage/事务/回滚/条件（不加载 CLIM）"
  :serial t
  :depends-on ("eikonal.focus" "fiveam")
  :components ((:file "tests"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.focus.tests :run-focus-tests)
               (error "focus tests failed"))))
