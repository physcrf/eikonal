;;;; eikonal.conditions -- the bottom of the system graph.
;;;;
;;;; Condition roots (EIKONAL.ERROR and the bug/user/environment vocabulary) and
;;;; the noted-error policy (WITH-NOTED-ERRORS and its registry).
;;;;
;;;; No internal dependencies: DOCUMENT, PAGE, BUFFER, MODE and FILE-IO all need
;;;; EIKONAL.ERROR, and BASE needs the policy.  A zero-dependency system is the
;;;; smallest thing that lets them share it without a cycle.
(defsystem "eikonal.conditions"
  :version "1.0.0"
  :license "BSD"
  :description "条件根与 noted-error 策略（系统图最底层，无内部依赖）"
  :serial t
  :components ((:file "packages")
               ;; 零依赖的通用小工具（FNV-1a、ATX 标题、slug）；放在最底层，
               ;; 这样 editor-side 各层共用一份，不需要新增系统。见 roadmap §I。
               (:file "util")
               (:file "conditions")
               (:file "error-policy")))
