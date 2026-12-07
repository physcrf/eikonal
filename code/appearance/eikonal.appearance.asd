(defsystem "eikonal.appearance"
  :version "1.0.0"
  :license "BSD"
  :description "外观设置协议：app-value 方法组合、解析、快照与来源描述（TM1.2 地基）"
  :serial t
  :depends-on ("eikonal.conditions")
  :components ((:file "packages")
               (:file "appearance")))
