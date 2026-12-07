(defsystem "eikonal.chat.harness"
  :version "1.0.0"
  :license "BSD"
  ;; 把 eikonal.harness 接成聊天后端：回合那一套走 `eikonal.harness.boot.turn`，装哪棵树可选
  ;; minimal / standard 两档（见 HARNESS.LISP 文件头）。它**不在默认构建里**：装 harness 那棵树
  ;; 要拉进它的一大批依赖，只有要真连模型时才加载（(asdf:load-system "eikonal.chat.harness")）；
  ;; 加载时它自己登记进 EIKONAL.CHAT 的后端表，聊天框随即可用。
  ;;
  ;; 只依赖档位树与回合 API，不依赖 `eikonal.harness.boot.minimal-driver`：那是进程宿主
  ;; （TCP socket + 交互终端），编辑器同进程直连，不该把它和 sb-bsd-sockets 编进来。
  :depends-on ("eikonal.chat"
               "eikonal.base"
               "uiop"
               ;; 直接引用的东西写全（不能指望伞的传递）：CORDIS 的 CONTEXT-ON 用来挂
               ;; 问题 answerer 与 session/event 订阅，USER-QUESTIONS 是那个模块的失败类。
               ;; 回收线程与（订阅挂不上时的）轮询回退都要 BORDEAUX-THREADS。
               "bordeaux-threads"
               "eikonal.harness.native.user-questions"
               ;; **按实际引用点名，不要整个 `eikonal.harness` 伞**：伞只装无宿主的核心，
               ;; 加载一个聊天后端也不该把 telemetry、web、mcp 全编译进来。
               ;; 下面这些是 harness.lisp 直接引用的系统；它们自己会把要用的子依赖带上。
               ;; delegation 例外：标准档通过 EXTRA-ROWS 补挂 subagent 一族，插件必须
               ;; 已经注册在 loader 里，所以这几套要显式依赖（见 HARNESS.LISP 的
               ;; INSTALL-DELEGATION-ROWS）。
               "eikonal.harness.native.subagent"
               "eikonal.harness.native.subagent-spawn-in-process"
               "eikonal.harness.native.subagent-fork-in-process"
               "eikonal.harness.native.tool-subagent"
               "eikonal.harness.native.tool-subagent-control"
               ;; The upstream workflow family eikonal mounts as `workflow-plan': the plan
               ;; engine plugin and its model-facing tool, both referenced by +workflow-rows+.
               "eikonal.harness.native.workflow-ptc"
               "eikonal.harness.native.tool-workflow"
               "eikonal.harness.boot.minimal"
               "eikonal.harness.api"
               "eikonal.harness.boot.turn"
               "eikonal.harness.boot.standard-driver"
               ;; 目标 / 计划模式 / 待办：标准档挂着它们，聊天后端直接读这三个服务与投影。
               ;; 显式点名，不靠 standard-driver 的传递依赖（同上面 delegation 那一节）。
               "eikonal.harness.native.goal"
               "eikonal.harness.native.plan-mode"
               ;; 目标 / 计划服务在 preset 组合的 scope 里，不在 agent 上下文里；按
               ;; agent 绑定的 revision 找它的树上下文要这两个系统。
               "eikonal.harness.native.agent-preset-registry"
               ;; A preset's mounted tree is the native host's when the standard
               ;; driver boots it, so the tree readers need the host accessors.
               "eikonal.harness.native.host"
               "eikonal.harness.native.session-projection"
               "eikonal.harness.native.agent"
               "eikonal.harness.native.session"
               "eikonal.harness.native.tools"
               "eikonal.harness.native.system-prompt"
               "eikonal.harness.native.llm"
               "eikonal.harness.native.llm-deepseek"
               "eikonal.harness.native.token-meter"
               "eikonal.harness.util.json"
               "eikonal.harness.util.timeout"
               "eikonal.editor.base"
               "eikonal.file-io"
               "eikonal.conditions"
               "eikonal.project"
               "eikonal.mode"
               "eikonal.harness.native.context-provider")
  :serial t
  :components ((:file "packages")
               ;; AM1：模式解析与 deny 计算。BACKEND 的 initform 与 DEPLOYMENT 的接线都
               ;; 引用它，所以排在 BACKEND 之前。
               (:file "harness-mode")
               ;; LV1 V0：会话级 live 写授权。BACKEND 的会话关闭与 PLATFORM-QUERY 的
               ;; gate 都引用它，所以排在它们之前。
               (:file "harness-live-grant")
               (:file "harness-backend")
               ;; 身份（persona）的按 agent 遮蔽：LIVE-STREAM 每回合调用。
               (:file "harness-persona")
               (:file "harness-delegation")
               (:file "harness-workflow")
               (:file "harness-context-providers")
               (:file "harness-surface")
               (:file "harness-interaction")
               (:file "harness-editor-tools")
               (:file "harness-platform-query")
               ;; LV1 V1：eval-batch 工具单独一片，避免 TOOL-REGISTRATION 越过
               ;; 800 行的文件预算；它用 %EDITOR-TOOL / %PLATFORM-ARG-VALUE。
               (:file "harness-eval-batch")
               (:file "harness-tool-registration-buffers")
               (:file "harness-tool-registration-edit")
               (:file "harness-tool-registration-inspect")
               (:file "harness-tool-registration-platform")
               (:file "harness-tool-registration")
               ;; DL1 后续：镜像内 agent 的 compile-file/apropos/find-definition/
               ;; disassemble 工具；接在 TOOL-REGISTRATION 之后，用 %EDITOR-TOOL
               ;; 与 %PLATFORM-QUERY。
               (:file "harness-devtools")
               (:file "harness-deployment")
               (:file "harness-live-poll")
               (:file "harness-live-stream")
               ;; 目标 / 计划模式的写命令与状态读取。排在 STATUS 前：状态把三份视图一起
               ;; 交给界面（见 HARNESS-STATUS.LISP 的 CHAT-BACKEND-STATUS）。
               (:file "harness-goal")
               (:file "harness-status")))
