(defsystem "eikonal.editor/surface"
  :version "1.0.0"
  :license "BSD"
  ;; The core editor: no language extension is listed here.  Language support
  ;; enters through EIKONAL.PACKAGE.RUNTIME (see the repository root), which is why
  ;; this system builds and runs without any syntax analyzer at all.
  :depends-on ("eikonal.editor.base"
               ;; Host Lisp mode is core-shipped (LM1), not an installable package.
               "eikonal.lisp-mode"
               ;; 内容样式的唯一实现；editor 依赖它，editor.base 只提供泛型。
               "eikonal.rich-text"
               ;; GUI/BUFFER-SWITCH/WINDOWS 这三个文件接着用 EIKONAL.EDITOR.BASE 的包，直接
               ;; 引用的东西写全：CLIM 本身（EIKONAL.CLIM / CLIMI / EIKONAL.CLIM.SYS
               ;; 等包，由伞系统带进来）、TEXT.EDITING，以及 BUFFER-SWITCH.LISP
               ;; 里切缓冲区用到的 ESA 的 frame 与 utilities。
               "eikonal.clim"
               ;; PLATFORM-/SURFACE-PACKAGES.LISP directly import these.
               "eikonal.document"
               "eikonal.code-cell"
               "eikonal.conditions"
               "eikonal.buffer"
               "eikonal.typesetting.clim"
               ;; 折叠机制是核心系统（纯 CL）：聊天面板的展开状态、分组都建立在它上面。
               ;; 它不依赖 chat/document/CLIM，方向只有 editor/chat → fold。
               "eikonal.fold"
               ;; GUI files use EIKONAL.CHAT's session/message API; the base
               ;; system no longer depends on the chat model.
               "eikonal.chat"
               ;; FM1.2：问题框的 modal binding 用焦点模型的 list cursor/事务。
               "eikonal.focus"
               "eikonal.text.editing"
               ;; ESA 收编（CG1.7）：frame/utilities 等由伞系统装齐。
               "eikonal.clim.esa"
               ;; 帮助系统的 apropos 要按 Emacs 的习惯收正则；CL-PPCRE 是唯一新增的
               ;; 第三方依赖，解析器本身很小。
               "cl-ppcre"
               ;; 键盘宏（eikonal.clim.esa.keyboard-macros）由伞系统带进来。
               )
  :serial t
  :components (;; GP1.1：平台模块的包要在任何文件提到它之前定义。
               (:file "platform-packages")
               (:file "surface-packages")
               ;; 用户初始化文件（~/.eikonal.d/config.lisp，像 .emacs）：GUI 排在它后面，EIKONAL 才
               ;; 调得到 LOAD-INIT-FILE。
               (:file "init-file")
               ;; 可复用的 document surface：窗格 + 光标/选区/滚动/命中，接
               ;; DOCUMENT-SESSION（见 document-surface.lisp）。要早于 THEME：
               ;; 主题切换要丢掉 surface 的版面缓存。
               (:file "document-surface")
               (:file "document-surface-layout")
               (:file "document-surface-caret")
               (:file "document-surface-scroll")
               ;; CG4.1：retained content replay（必须在 paint 之前：paint 的
               ;; DOCUMENT-SURFACE-REDRAW 调它）。
               (:file "document-record")
               (:file "document-surface-paint")
               (:file "document-surface-location")
               (:file "document-surface-hit-test")
               (:file "document-surface-motion-core")
               (:file "document-surface-repaint")
               ;; UC1.6：document/cursor 的 GUI 投影适配器（focus view 协议 +
               ;; CLIM projection 转发）；必须在 caret/location/hit-test/repaint 之后。
               (:file "document-focus-view")
               (:file "document-surface-paging")
               (:file "document-surface-inline-object")
               (:file "document-surface-commands")
               (:file "document-surface-command-table")
               ;; 行内对象的编辑键入口（插入/退格/Enter）单独成文件：
               ;; 三个函数共用 `DOCUMENT-SURFACE-INLINE-OBJECT-AT-CARET`，
               ;; 不再把 DOCUMENT-SURFACE-COMMANDS 推过 25 defs。
               (:file "document-surface-object-input")
               (:file "document-surface-motion")
               (:file "document-surface-goto")
               (:file "document-surface-copy")
               (:file "document-surface-path-motion")
               ;; 词位移命令入口（WB1 Stage 2）：C-左/右、C-S-左/右、M-@ 与 M-d/M-BS 共用
               ;; `NEXT-WORD-BOUNDARY`；判定在 BASE/WORD-BOUNDARY.LISP。
               (:file "word-motion")
               ;; 句/段/整缓冲区单位的 document cursor 移动（M-e/M-a、C-up/C-down、
               ;; 删句/删段）；扫描整篇纯文本，复用 WORD-MOTION 的偏移换算。
               (:file "document-unit-motion")
               (:file "document-surface-pointer")
               ;; SK1.3：行内对象自己收鼠标（sketch 的 press/drag/release/hover），
               ;; 指针捕获期间不拉文本选区。
               (:file "document-surface-inline-mouse")
               ;; 主题 → 窗格的胶水：换底色、丢旧布局、重画。要早于 GUI.LISP，
               ;; 因为 ADOPT-FRAME 会调 APPLY-THEME-TO-FRAME。
               (:file "theme")
               ;; 界面 chrome 共用的 16×16 线稿图标（文档/文件夹/代码/聊天/箭头…）。
               ;; 要早于 GUI.LISP：状态栏的首图标走 DRAW-UI-ICON。
               (:file "ui-icons")
               ;; GM2.1：共用的选择卡壳（条目模型/几何/绘制）。要早于 GUI 与聊天：
               ;; 问题框、身份、主题/包/restart 都用这一份视觉与行几何。
               (:file "chooser-card")
               ;; NY1：与视图无关的 prompt/source/session 模型；chooser-pane 消费它。
               (:file "prompt")
               (:file "gui")
               ;; FM3 F3.1：ASK-PANE 自绘表单的字段模型 + FORM-CURSOR（纯层）。
               (:file "ask-form")
               (:file "gui-layout")
               ;; APP1：frame 内的 Chat / Editor 顶层 app 单例与状态所有权。
               (:file "top-level-apps")
               ;; GM2.2：非阻塞列表选择卡宿主（身份/主题/包/restart 共用）。
               (:file "chooser-pane")
               ;; FM2 S3：modal 宿主 enter/leave 记进 frame 的焦点管理器。
               (:file "focus-modal-manager")
               ;; FM2 S2：GUI frame 的 pane 级焦点管理器（frame root + 每个
               ;; surface pane 的保存位置/history）；要在 GUI 之后、窗口命令之前。
               (:file "focus-pane-manager")
               ;; Cut 2：命令结果协议（一条命令路径 + outcome/restart 词汇）。
               (:file "command-outcome")
               ;; 焦点对象：PRESENT-WINDOW / 光标窗格 / 命令表都从它派生（见文件头）。
               ;; 必须在 GUI 之后（要用 frame 槽），在 GUI-EVENTS/GUI-FRAME/GUI-COMMANDS 之前。
               (:file "focus-target")
               ;; 逻辑浮层栈（z-order / modal / 关闭焦点回退）：见 overlay-layer.lisp。
               (:file "overlay-layer")
               (:file "gui-events")
               (:file "frame-layout")
               (:file "gui-frame")
               (:file "gui-commands")
               (:file "lisp-indent-command")
               ;; DL1 D2：最近 N 次输入事件 + 焦点/状态迁移的环形记录（只在内存）。
               ;; 接在 FOCUS-TARGET 与 GUI 之后：条目要读焦点对象与 frame 槽。
               (:file "input-trace")
               ;; 只读的 document 窗口：把 buffer/document 按节点画出来（M-x
               ;; show-document-window），见 document-window.lisp。
               (:file "document-window")))


(defsystem "eikonal.editor/editing"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/surface")
  :serial t
  :components (
               ;; dired 的文件系统层与 document 构造（不依赖 frame）。
               (:file "dired-ops")
               ;; 共享文本编辑表（编辑区 + 聊天输入框都继承）；表先建，命令与键位在
               ;; document-editor 之后加载（见 text-editing-commands.lisp）。
               (:file "text-editing-table")
               ;; 可编辑的 document 窗口：节点布局 + 光标 + 文本 run 编辑（M-x
               ;; yank 片段进 session（对象/注解），从 document-editor 拆出。
               (:file "document-yank")
               ;; show-document-editor），见 document-editor.lisp。
               (:file "document-editor")
               (:file "document-editor-commands")
               ;; M-y：用上一次 yank 的事务做 surface 侧的 yank-pop。
               (:file "document-yank-pop")
               ;; EX2：把窗格当前 layout 导出成 SVG（懒加载 eikonal.export）。
               (:file "document-export-commands")
               ;; 对外暴露 document-editor 的命令表对象（math 做子表用）。
               (:file "document-editor-table")
               ;; Tab/Shift-Tab 换格：要在 DOCUMENT-EDITOR 之后（命令表与 session 取用都在那）。
               (:file "document-surface-table-navigation")
               (:file "document-block-actions")
               ;; CP2：标题/列表/块移动/代码语言/link-open 命令与 M-<方向键>。
               (:file "document-structure-actions")
               (:file "document-structure-heading")
               (:file "document-structure-move")
               (:file "document-structure-code")
               ;; CP2b：heading/list-item 折叠（C-c TAB/命令/右侧 `…`）。
               (:file "document-block-fold")
               ;; P1 typed-argument 用例：table-insert-row 收一个 TABLE-CELL
               ;; presentation 参数（M-x 点单元格 / 右键 translator 同一条命令）。
               ;; 晚于 structure-actions：表格重建共用 PLIST-WITHOUT-KEY。
               (:file "document-table-actions")
               ;; C-k 按视觉行杀（从 document-editor 拆出，见文件头）。
               (:file "document-editor-kill")
               ;; 共享文本编辑命令/键位（M-d / M-BS 与整张 text-editing-table 的绑定）。
               (:file "text-editing-commands")
               ;; dired 的界面层（依赖 open-document-session 与只读 session）。
               (:file "dired")
               (:file "dired-actions")
               ;; 顶上那条 AI 状态栏（原菜单栏那一行）：身份 / 模式 / 模型 / 子代理 /
               ;; 后台 / 回合状态，见 ai-status-bar.lisp
               (:file "ai-status-bar")
               ;; 页面切换；TB1 的 frame 标签表与标签条在它之后装载。
               (:file "buffer-switch")
               ;; TB1：frame 级标签表、切页/关闭与标签条。标签是页面的索引，不是
               ;; 内容或布局；bar 只画表，不拥有页面状态。
               (:file "tabs")
               (:file "tab-bar")))


(defsystem "eikonal.editor/windows"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/editing")
  :serial t
  :components (
               ;; 窗口分区（分/合窗格）：见 windows.lisp
               (:file "windows")
               (:file "windows-layout")
               (:file "windows-tree")
               ;; 共享的「上列表、下详情」宿主与 source 协议；dired/聊天清单都用它。
               (:file "detail-pane")
               ;; dired 临时页底部的摘要窗格。
               (:file "dired-info")
               ;; 临时窗口（整页、一次性、关闭销毁）：main-surface 与 chats 共用。
               (:file "temporary-window")
               (:file "windows-ops")
               (:file "windows-commands")
               (:file "windows-events")
               ;; 窗口在屏幕上的位置（上次开在哪儿，下次开回哪儿）：见 window-position.lisp。
               ;; 接在 gui 之后 —— 它给 eikonal frame 挂窗口事件方法；与 windows 同属窗口
               ;; 几何这一摊。
               (:file "window-position")
               ;; 切模式：换掉各窗格上的视图，见 mode.lisp
               (:file "mode")
               ;; 注释命令（M-; / C-M-;）：前缀来自模式的 :COMMENT-SYNTAX，见 comment-commands.lisp
               (:file "comment-commands")
               ;; 键盘宏：C-x ( / C-x ) / C-x C-k，接到 global-table，见 keyboard-macros.lisp
               (:file "keyboard-macros")))


(defsystem "eikonal.editor/chat"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/windows"
               ;; CHAT-PACKAGES.LISP directly imports these.
               "eikonal.editor/surface"
               "eikonal.editor.base"
               "eikonal.base")
  :serial t
  :components (
               ;; 运行状态那只鲸鱼的逐帧折线（dsh web 的 APNG 抽出来的数据），见
               ;; chat-whale-frames.lisp。**接在 chat-icons 之前**：画图标的那几个函数要读它。
               (:file "chat-packages")
               (:file "chat/chat-whale-frames")
               ;; 有 eikonal.image 时直接播 APNG；没有就退回上面的向量帧。
               (:file "chat/chat-whale-apng")
               ;; 过程行/工具行的行首图标：照 dsh web 的线稿在 16×16 网格上画，
               ;; 见 chat-icons.lisp。**接在 chat 之前**：chat.lisp 的折叠行要用它。
               (:file "chat/chat-icons")
               ;; 主题化的聊天外观：用户气泡/代码卡/表格框/右侧时间，以及用户消息的
               ;; 右对齐段落样式。**接在 chat 之前**：chat.lisp 造窗格时要装这些钩子。
               (:file "chat/chat-presentation")
               ;; 绘制层：气泡/代码卡/表格框/右侧时间/复制按钮（LF1 从 chat-presentation 拆出）。
               (:file "chat/chat-presentation-paint")
               ;; 折叠状态适配：把 EIKONAL.FOLD 的 FOLD-STATE 包装成 CHAT.LISP 与旧审计
               ;; 在用的函数名。**接在 chat 之前**：chat.lisp 的摘要/画框与命令层都要用。
               (:file "chat/chat-fold-state")
               ;; 聊天框：面板与对话绘制，见 chat.lisp
               (:file "chat/chat")
               (:file "chat/chat-transcript-follow")
               ;; 实时思考/回答的独立小窗格：流式期间只重画它，转录区不再每片都整篇
               ;; 重排（见 CHAT-LIVE-PANE.LISP）。**接在 compose 之前**：make-chat-rack
               ;; 要把它挂进聊天列。
               (:file "chat/chat-live-pane")
               ;; 目标 / 计划 / 待办的命令与键位；显示在 AI 顶栏，不占输入框上方。
               (:file "chat/chat-goal-commands")
               ;; 输入框收起后原位那条任务条（目标/待办/计划 + 图标动作），格式照 dsh web
               ;; 的 composer dock。**接在 composer 之前**：卡片的 COMPOSE-SPACE 要问
               ;; 「现在显示任务条吗」。
               (:file "chat/chat-task-bar")
               ;; 对话区上方那条「当前任务」卡片（思考/工作期间显示）。
               (:file "chat/chat-task-header")
               (:file "chat/chat-composer")
               ;; 收起/展开、任务条重画与卡片上的点击（从 composer 拆出，文件大小 ratchet）。
               (:file "chat/chat-composer-state")
               (:file "chat/chat-draw")
               ;; 聊天 surface 的刷新/焦点/锁：T8c-3③ 之后旧自绘窗格的实现已删除。
               ;; 流式刷新让路（输入优先）的判定与补拍；surface-support 要用。
               (:file "chat/chat-live-throttle")
               (:file "chat/chat-surface-support")
               (:file "chat/chat-live-refresh")
               ;; 聊天锚点：这一页挂哪个工作区。身份来自 session 的路径
               ;; （code/base/document-session.lisp 的 DOCUMENT-PATHNAME），
               ;; 不再按 document 类型分支。
               (:file "chat/chat-anchor")
               ;; 布局/焦点状态快照与「输入框现在收得了字吗」的唯一判断。
               (:file "chat/chat-layout-state")
               ;; 用户消息 / 实时思考 / Markdown / 代码块 / 标题，见 chat-render.lisp
               (:file "chat/chat-render")
               ;; 缓冲区窗格的富文本视图：把对话排成带样式的行（Markdown、代码卡、
               ;; 当前页面正文（buffer 或 tree document），从 chat-input 拆出。
               (:file "chat/chat-page")
               ;; 读一行、输入框、历史与发送，见 chat-input.lisp
               (:file "chat/chat-input-minibuffer")
               (:file "chat/chat-input")
               (:file "chat/chat-input-history")
               (:file "chat/chat-input-edit")
               ;; CP1 P1：pending presentation accept（点击/键盘路径）+ 候选高亮。
               ;; 放在 CHAT-INPUT 之后：它复用那里的 GESTURE-CHAR-OR-KEY-NAME /
               ;; GESTURE-CONTROL-KEY-P；早于 EXTENDED-COMMAND-READ（参数读取调用它）。
               (:file "gesture-read")
               ;; 输入框的失效接口（:line / :text / :focus），从 chat-input 拆出（ratchet）。
               (:file "chat/chat-input-invalidate")
               ;; 切会话时的输入框草稿（从 chat-input 拆出，ratchet）。
               (:file "chat/chat-input-drafts")
               ;; M-x goal 的输入框用途（占位提示 / 回车提交目标 / Esc 恢复草稿）。
               ;; 拆出是为了 chat-input.lisp 不再长过文件大小棘轮。
               (:file "chat/chat-goal-input")
               ;; 底下那行状态（回合计时 / token 用量 / 回到底部），见 chat-status.lisp。
               ;; 放在 chat 之后：它用 chat 里的会话槽与 frame 访问器。
               (:file "chat/chat-status")
               (:file "chat/chat-status-render")
               ;; 命令表与按键，见 chat-commands.lisp。放在 status 之后：命令会调状态函数。
               (:file "chat/chat-commands-transcript")
               (:file "chat/chat-commands-presentation")
               (:file "chat/chat-commands")
               ;; G5：present-block（聊天里的可点块呈现）。
               (:file "chat/chat-present")
               (:file "chat/chat-commands-focus")
               (:file "chat/chat-commands-document")
               ;; 把编辑区光标/选区引用进聊天输入框（C-.；C-, 同义）。
               (:file "chat/chat-reference")
               ;; 身份选择命令（M-x chat-persona）：从 chat-commands 拆出（文件大小棘轮）。
               (:file "chat/chat-persona-commands")
               ;; 在工作区里切换对话（C-x l）：从 chat-commands 拆出（文件大小 ratchet）。
               (:file "chat/chat-switch")
               ;; 对话清单 *Chats*（M-x list-chats / C-x l）：模式 + 渲染 + 行↔会话，
               ;; 以及它自己的命令与键位（切/新/重命名/归档/软删除/恢复/范围）。
               ;; 折叠状态 + 子行（org 那样 TAB 展开/收起）；渲染要用，所以排在
               ;; chat-list 前面。
               (:file "chat/chat-list-fold")
               (:file "chat/chat-list")
               ;; 清单底部详情：复用共享 DETAIL-PANE 宿主（MD1.2）。
               (:file "chat/chat-list-detail")
               (:file "chat/chat-list-commands")
               ;; 清单的 M-x 入口、用户命令与键位（从 chat-list-commands 拆出）。
               (:file "chat/chat-list-keys")))


(defsystem "eikonal.editor/files"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/chat"
               "eikonal.selfmod")
  :serial t
  :components (
               ;; 查询替换的「从光标处开始」起点（从 isearch 拆出，ratchet）。
               (:file "isearch-session-replace")
               ;; C-s / C-r 字面量增量搜索（输入框为空时搜对话历史），见 isearch.lisp。
               (:file "isearch")
               (:file "isearch-document")
               ;; surface 上的正则查询替换（从 isearch 拆出，ratchet）。
               (:file "isearch-regexp-session")
               (:file "isearch-query-replace")
               ;; 页面位置（关掉时记光标/滚动，再次打开时恢复）：见 page-position.lisp。
               ;; 要早于 main-surface：打开 tree 文档与切换缓冲区时都从这里取位置。
               (:file "page-position")
               ;; Phase F：主编辑区 ↔ document surface 的 view state 迁移与切窗格。
               (:file "main-surface")
               (:file "main-surface-commands")
               ;; 窗口销毁清理，见 chat-lifecycle.lisp。放最后：要引用上面几张按窗口索引的表。
               (:file "chat/chat-lifecycle")
               ;; 模型向人提问（面板上问、迷你缓冲读答案）：接着 chat.lisp，它要用那里的
               ;; 会话→窗口表与 READ-MINIBUFFER-LINE，见 questions.lisp。
               (:file "chat/questions")
               ;; FM1.2：问题框的 modal binding（list cursor + port focus 唯一写点）。
               (:file "question-focus")
               (:file "chat/questions-ask")
               ;; 按名字切缓冲区（C-x b）：读名字用的是 chat.lisp 的 READ-MINIBUFFER-LINE，
               ;; 所以必须排在它后面，见 buffers.lisp。
               (:file "buffers")
               ;; 缓冲区清单（M-x list-buffers / C-x C-b）：一次性整页窗口。
               (:file "buffer-list")
               ;; 文件的读与写：打开路径、存回盘上，见 files.lisp。**接在 chat 之后**：
               ;; 它问路径用的是 chat.lisp 里的 READ-MINIBUFFER-LINE。
               (:file "files")
               (:file "files-open")
               (:file "source-pager")
               (:file "files-commands")
               ;; kill-ring 查看器：C-c C-y 把环里的片段按 document 画出来，来源行
               ;; 带缓冲区/模式/位置链接，点一下跳回去。接在 files 之后：它要用
               ;; open-path / find-buffer-for-object（以及 document-window 的
               ;; open-document-window）。
               (:file "kill-ring-view")
               ;; 模型改缓冲区那一半：回合线程 → frame 线程的 EDITOR_EDIT。
               ;; editor-edit.lisp 是 document 侧（revision CAS、快照 ops、事务、对象/tree
               ;; 边界）；editor-tools.lisp 是 frame 交接与命令入口。接在 files 之后：
               ;; 它们要用 chat-input 的 BUFFER-OBJECT-BEARING-P 与 gui 的
               ;; EDITOR-BUFFER-BY-DESIGNATOR。
               (:file "editor-edit")
               (:file "editor-edit-apply")
               (:file "editor-tools")
               ;; RP1 A2：agent 的 inspect（buffer / decoration / chat message）；
               ;; 接在 buffers / gui / chat 之后才能解析它们的访问器。
               (:file "inspector")
               (:file "read-only-command")
               (:file "chat/chat-transcript-render")))


(defsystem "eikonal.editor/commands"
  :license "BSD"
  :depends-on ("eikonal.editor/files")
  :serial t
  :components (
               ;; M-x（执行扩展命令）：先问选择器 provider（核心 smex 默认注册），
               ;; 没有就走核心的迷你缓冲回落，再逐个读必填参数；也要盖掉 ESA 那条走
               ;; ACCEPT 的绑定（accept 在本树的迷你缓冲上报 undefined）。
               (:file "extended-command")
               (:file "extended-command-read")
               ;; NY1.2：多 source 的 open anything（files/buffers/commands/symbols/chats）。
               (:file "open-anything")))


(defsystem "eikonal.editor/help"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/commands")
  :serial t
  :components (
               ;; 帮助系统的数据层：符号/命令来源/键位扫描/模式所在缓冲区。
               ;; 接在 extended-command 之后：FIND-COMMAND-BY-NAME 与命令表已经在。
               ;; 必须在 help 之前：帮助的渲染与 help-commands 消费这一层。
               (:file "help-data")
               ;; xref 的数据层（引用扫描 + M-, 回跳栈），从 help-data 拆出（ratchet）。
               ;; 接在 help-data 之后：help/xref 的渲染与命令消费这一层。
               (:file "xref-data")
               ;; 帮助系统（C-h 一族）：帮助缓冲区、可点链接、describe-*/apropos/where-is。
               ;; 接在 help-data 之后：数据查询由它提供。
               (:file "help")
               (:file "help-render")
               (:file "help-keys")
               ;; B10：按需仪表盘（输入/重画采样 + 资源快照）；在 help-topics
               ;; 之前加载，:resources 主题才能直接调 HELP-RENDER-RESOURCES。
               (:file "gui-resources")
               (:file "help-topics")
               (:file "help-topics-patterns")
               (:file "help-document")
               ;; 帮助的交互命令（读按键、C-h 一族、apropos/describe、帮助模式键）：
               ;; 从 help.lisp 拆出，见 help-commands.lisp。
               (:file "help-commands")
               (:file "help-describe-commands")
               (:file "help-buffer-commands")
               (:file "help-buffer-commands-log")
               ;; xref：M-. 跳定义，复用 help 的来源数据与 HELP-OPEN-SOURCE。
               (:file "xref")
               ;; A2：最小 Info 阅读器（C-h i），依赖 help 的只读 document 窗口。
               (:file "info")))


(defsystem "eikonal.editor/runtime"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/help"
               ;; SE1: boundary/audit/pending-restart/capability registry.
               "eikonal.selfmod"
               ;; EDITOR-SNAPSHOT writes the CLIM mirror as PNG; the encoder is
               ;; a real dependency, not a runtime ASDF surprise.
               "zpng")
  :serial t
  :components (
               ;; 平台查询面：命令/模式/缓冲区/选区/节点/文档摘要的 plist 出口。
               ;; 接在 info 之后：命令清单要包含此时已登记的全部用户命令。
               (:file "platform-runtime")
               ;; Image generation is read by EVAL, and PLATFORM-WRITE uses
               ;; PLATFORM-NOTE-IMAGE-LOAD, so the generation counter moves
               ;; before both; EVAL sits between the read/write halves.
               (:file "platform-self")
               ;; IS1.0：live image 写事务（一个 change 记录 / code-generation /
               ;; verified-generation）。要早于 EVAL / platform-write：两边都走它。
               (:file "image-transaction")
               ;; RP1 A2：失败结果的 (:index :function :source ...) 帧；EVAL 用。
               (:file "eval-backtrace")
               (:file "eval-diagnostics")
               (:file "eval")
               ;; 子镜像求值 / 审计 / 测试运行器；依赖 EVAL 的 helper。
               (:file "eval-child")
               ;; *Lisp* 结果 buffer 与展示。
               (:file "eval-results")
               ;; C-M-x / eval-defun / region / source jump：求值仍走 EVAL-STRING。
               (:file "eval-commands")
               (:file "eval-commands-batch")
               ;; NB1: executable code cells (output capture, queue, Lisp runner,
               ;; document-editor commands).  Needs EVAL and the chat input table.
               (:file "code-cell-commands")
               ;; RP1 A4：失败求值的 *Debugger* 事后视图与 M-x retry。
               (:file "debugger")
               ;; 迷你缓冲 REPL 与 *Lisp REPL* 输入 buffer。
               (:file "eval-repl")
               ;; A3：core metadata / image-status；EVAL 的 core 选择用
               ;; IMAGE-STATUS 的 source hash。
               (:file "image")
               (:file "platform-write")
               (:file "platform")
               (:file "platform-ui")
               (:file "platform-command")
               ;; PJ1：M-x project-describe-file 的一行人类入口。
               (:file "project-command")
               ;; RP1 A4：人的 *Inspector* pane；放在 platform 之后，目标解析
               ;; 会用到 PLATFORM-CURRENT-STATE / PLATFORM-CURRENT-DOCUMENT。
               (:file "inspector-ui")
               ;; RP1 A5：共享 eval log（默认关，EIKONAL_EVAL_LOG=1 开）。
               (:file "eval-log")
               ;; LD1.1：condition/restarts/backtrace/input-trace/document/evals
               ;; 合并成一份有界报告；要接在 eval-log 与 eval-backtrace 之后。
               (:file "debug-report")
               ;; DL1 后续：AI 开发面——编译诊断、内省、会话（socket 之前加载）。
               (:file "eval-agent")
               ;; RP1 A5 第一片：本地 eval socket（代码默认关，EIKONAL_REPL_SOCKET=1 开；
               ;; run.sh 自 2026-11-21 起默认设 EIKONAL_REPL_SOCKET=1）。
               ;; 接在 platform-write / platform-command / image / eval-agent 之后。
               (:file "eval-socket")
               (:file "eval-socket-server")))


(defsystem "eikonal.editor/packages"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/runtime")
  :serial t
  :components (
               ;; 主题界面（M-x list-themes / load-theme / disable-theme /
               ;; describe-theme）：主题系统是 editor.base 的依赖，这里直接调，
               ;; 见 themes.lisp。放在 packages 之后：两者都开只读 document 窗口。
               (:file "themes")
               ;; 包管理器界面（M-x list-packages / install-package / ...）：按运行时
               ;; 符号调 EIKONAL.PACKAGE，核心构建不依赖它，见 packages.lisp。
               (:file "packages")
               (:file "packages-menu")
               (:file "packages-menu-commands")
               (:file "packages-document")
               (:file "packages-commands")))


(defsystem "eikonal.editor/finish"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.editor/packages")
  :serial t
  :components (
               ;; 缓冲区内的补全命令（C-M-i / M-TAB）：候选来源在 BASE 的
               ;; COMPLETION-FUNCTIONS，这里只取候选、补公共前缀、循环，见 completion.lisp。
               (:file "completion")
               (:file "completion-request")
               (:file "completion-hooks")
               ;; 焦点感知的 Esc：所有交互表共用一个转移点（见 escape-command.lisp）。
               (:file "escape-command")
               ;; 自动保存：改过的纯文本文件缓冲区定期快照，崩溃后 M-x recover-autosave。
               ;; 接在 files 之后：它要用 buffer-file / show-buffer / unique-buffer-name。
               (:file "autosave")
               ;; Supervisor 发 TERM 时的落盘/续验记录，以及重启后的续验入口。
               (:file "restart-lifecycle")
               ;; 所有核心命令表加载完。旧 COM- 命令的可见性收口已删除：命令一律在
               ;; 定义处显式登记 :USER / :INTERNAL，没有历史 legacy 桶。
               ))

(defsystem "eikonal.editor"
  :version "1.0.0"
  :license "BSD"
  :description "Editor umbrella: loads the feature systems in their original order."
  :depends-on ("eikonal.editor/surface"
               "eikonal.editor/editing"
               "eikonal.editor/windows"
               "eikonal.editor/chat"
               "eikonal.editor/files"
               "eikonal.editor/commands"
               ;; SM1：M-x 增强选择器是 core 组件（`code/smex/`）。它依赖
               ;; eikonal.editor/commands（注册表/状态目录/浮层宿主），所以排在
               ;; commands 之后加载；不再是可安装的运行时包。
               "eikonal.smex"
               "eikonal.editor/help"
               "eikonal.editor/runtime"
               "eikonal.editor/packages"
               "eikonal.editor/finish")
  ;; (asdf:test-system "eikonal.editor") runs the 4 core data-integrity checks
  ;; in this image; see code/test/eikonal.checks.asd.
  :in-order-to ((test-op (test-op "eikonal.checks")))
  ;; Executable
  :build-operation asdf:program-op
  :build-pathname  "eikonal"
  :entry-point     "eikonal.editor.base:eikonal")
