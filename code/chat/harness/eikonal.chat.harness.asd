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
               ;; **按实际引用点名，不要整个 `eikonal.harness` 伞**：伞只装无宿主的核心，
               ;; 加载一个聊天后端也不该把 telemetry、web、mcp 全编译进来。
               ;; 下面这些是 harness.lisp 直接引用的系统；它们自己会把要用的子依赖带上。
               ;; delegation 例外：标准档通过 EXTRA-ROWS 补挂 subagent 一族，插件必须
               ;; 已经注册在 loader 里，所以这几套要显式依赖（见 HARNESS.LISP 的
               ;; INSTALL-DELEGATION-ROWS）。
               ;; The upstream workflow family eikonal mounts as `workflow-plan': the plan
               ;; engine plugin and its model-facing tool, both referenced by +workflow-rows+.
               "eikonal.harness.boot.minimal"
               "eikonal.harness.api"
               "eikonal.harness.api.values"
               "eikonal.harness.boot.turn"
               "eikonal.harness.boot.standard-driver"
               ;; 目标 / 计划模式 / 待办：标准档挂着它们，聊天后端直接读这三个服务与投影。
               ;; 显式点名，不靠 standard-driver 的传递依赖（同上面 delegation 那一节）。
               ;; 目标 / 计划服务在 preset 组合的 scope 里，不在 agent 上下文里；按
               ;; agent 绑定的 revision 找它的树上下文要这两个系统。
               ;; A preset's mounted tree is the native host's when the standard
               ;; driver boots it, so the tree readers need the host accessors.
               "eikonal.harness.util.json"
               "eikonal.harness.util.timeout"
               ;; TRY-RESUME-AGENT catches SESSION-ALREADY-OWNED-ERROR to keep the
               ;; BACKEND-SESSION id when a live Eikonal process still owns it.
               "eikonal.harness.native.session-persistence"
               "eikonal.editor.base"
               "eikonal.selfmod"
               "eikonal.file-io"
               "eikonal.conditions"
               "eikonal.project"
               "eikonal.mode")
  :serial t
  :components ((:file "packages")
               ;; AM1：模式解析与 deny 计算。BACKEND 的 initform 与 DEPLOYMENT 的接线都
               ;; 引用它，所以排在 BACKEND 之前。
               (:file "harness-mode")
               ;; LV1 V0：会话级 live 写授权。BACKEND 的会话关闭与 PLATFORM-QUERY 的
               ;; gate 都引用它，所以排在它们之前。
               (:file "harness-live-grant")
               (:file "harness-backend")
               ;; EM3 S1：每回合的运行时快照（image/tools/last probe/last test/frame）。
               ;; BACKEND 之后（用 CHAT-SESSION-OF-AGENT），MODE 之后（读 action-space 记录）。
               (:file "harness-runtime-snapshot")
               ;; EM2 P0：当前文档页的模式/revision/选区/光标块。只在 .md/.eikon
               ;; 页面出现；SURFACE 在树根注册它。
               (:file "harness-document-context")
               ;; 身份（persona）的按 agent 遮蔽：LIVE-STREAM 每回合调用。
               (:file "harness-persona")
               ;; EM1：eikonal 自己的身份/路由/验收/自托管 prompt 段。
               (:file "harness-mode-prompt")
               (:file "harness-delegation")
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
               ;; SE1.4: capability -> harness tool bridge (owner approval gated).
               (:file "harness-selfmod-tools")
               ;; EM4 S2：repair/runtime-dev 的用户回合前，把「上次探针 + 文件
               ;; outline + 最后提交」这组事实拼进用户消息（不是 system prompt）。
               (:file "harness-case-brief")
               (:file "harness-deployment")
               (:file "harness-live-poll")
               (:file "harness-live-stream")
               ;; 目标 / 计划模式的写命令与状态读取。排在 STATUS 前：状态把三份视图一起
               ;; 交给界面（见 HARNESS-STATUS.LISP 的 CHAT-BACKEND-STATUS）。
               (:file "harness-goal")
               (:file "harness-status")
               ;; 手动压缩上下文（CHAT-BACKEND-COMPACT）：用 compaction 服务的
               ;; compactNow，要在 GOAL 之后（复用 %COMMAND-AGENT）。
               (:file "harness-compact")
               ;; 2026-12-10：按「越不越界」审批（沙箱内的 execute 不问）。
               ;; 排在 STATUS 之后：它用 STATUS-PERMISSION-MODE 解当前会话的档位。
               (:file "harness-capability")))
