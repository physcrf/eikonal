(defsystem "eikonal.chat.harness"
  ;; 把 eikonal.harness 接成聊天后端（回合那一套用 minimal driver，装哪棵树可选 minimal / standard
  ;; 两档，见 HARNESS.LISP 文件头）。它**不在默认构建里**：装 eikonal.harness 那棵树要拉进它的一大批依赖，
  ;; 只有要真连模型时才加载（(asdf:load-system "eikonal.chat.harness")）；加载时它自己登记进
  ;; EIKONAL.CHAT 的后端表，聊天框随即可用。
  :depends-on ("eikonal.chat"
               "eikonal.base"
               "uiop"
               ;; 直接引用的东西写全（不能指望伞的传递）：CORDIS 的 CONTEXT-ON 用来挂
               ;; 问题 answerer 与 session/event 订阅，USER-QUESTIONS 是那个模块的失败类。
               "cordis"
               ;; 回收线程与（订阅挂不上时的）轮询回退都要 BORDEAUX-THREADS。
               "bordeaux-threads"
               "eikonal.harness.interaction.user-questions"
               ;; **按实际引用点名，不要整个 `eikonal.harness` 伞**：伞把检出里的 122 个系统（连
               ;; `.../tests` 一起）都列进 :depends-on，加载一个聊天后端会把 telemetry、
               ;; web、mcp、subagent 测试全编译进来。下面这些是 harness.lisp 直接引用的
               ;; 系统；它们自己会把要用的子依赖带上。
               "eikonal.harness.boot.minimal-driver"
               "eikonal.harness.boot.standard-driver"
               "eikonal.harness.core.agent"
               "eikonal.harness.core.session"
               "eikonal.harness.core.system-prompt"
               "eikonal.harness.llm.llm"
               "eikonal.harness.llm.llm-deepseek"
               "eikonal.harness.llm.token-meter"
               "eikonal.harness.util.timeout")
  :serial t
  :components ((:file "packages")
               (:file "harness")))