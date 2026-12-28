(defsystem "eikonal.base"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.conditions"
               "eikonal.text.editing"
               "eikonal.buffer"
               "eikonal.mode"
               "eikonal.file-io"
               "eikonal.page"
               "eikonal.buffer-storage"
               ;; The node/position/annotation/fragment protocol.
               "eikonal.document"
               ;; NB1: executable code-cell model and page/validation hooks.
               "eikonal.code-cell"
               ;; FM1.4：补全/候选的选中项是 eikonal.focus 的 list cursor。
               "eikonal.focus"
               ;; RG1: registry state providers are registered with selfmod.
               "eikonal.selfmod")
  :serial t
  :components ((:file "packages")
               ;; T1: spacing/type/radius design tokens (unitless).
               (:file "design-tokens")
               ;; T4: user-facing error contract (id/summary/detail/action).
               (:file "user-error")
               ;; EF1：页面操作符白名单与解释器。放在文件 IO 之前，CORE 的构造器
               ;; 在 FILE-IO-PAGE 里登记时需要它。
               ;; UD2: backend-independent document operations (size-ratchet split).
               ;; 定义来源：模式/扩展的注册表要记「这个定义从哪来」。
               ;; 钩子：模式钩子、minor 开关钩子都建在它上面，所以排在 MODE 前面。
               ;; 模式：要在 STANDARD-BUFFER 之前（那个类把 MODE-MIXIN 混进去），
               ;; 在 BUFFER 之后（默认方法要特化到 BUFFER 上）。
               ;; Host eval protocol (buffer-package / mode-evaluate /
               ;; mode-defun-bounds); core-shipped modes specialize it without
               ;; depending on the GUI.
               ;; 文件类型 → 模式的关联表（见 §4 的 auto-mode）。
               (:file "file-type")
               ;; 目录级覆盖：项目目录里的 `.eikonal-modes`。
               (:file "directory-modes")
               ;; text-mode：纯文本是核心能力，也是没有后缀的文件/`.txt` 的默认模式。
               (:file "text-mode")
               ;; kill ring：Emacs 那种全局剪切/复制环。纯文本，不认识 CLIM；命令层
               ;; 往里放、往外取（见 KILL-RING.LISP）。
               (:file "kill-ring")
               ;; Cluffer adapter 删除后剩余的中立入口（insert-nodes-at-cursor /
               ;; buffer-fragment）；正文存储与 document cursor 在 eikonal.buffer。
               (:file "document-page-compat")
               ;; DI1：严格模式下的行索引检查（结构检查在 eikonal.document）。
               (:file "document-invariants")
               ;; TEXT-DOCUMENT / TEXT-BUFFER / DOCUMENT-CURSOR / DERIVED-BUFFER
               ;; 现在都在 eikonal.buffer（buffer/storage/）；base 只留 session 与
               ;; 兼容入口。
               ;; document session：surface 与 backend 之间的唯一一层（见
               ;; DOCUMENT-SESSION.LISP）。排在 MODE（要读能力）之后。
               (:file "document-session")
               (:file "document-session-positions")
               (:file "document-session-inline-slice")
               (:file "document-session-tree")
               (:file "document-session-range")
               (:file "document-session-edit")
               (:file "document-session-undo")
               ;; FM2 S4b/S4c CE1：位置派生 scope（表格在 base 注册；公式在
               ;; eikonal.math 注册）。顺序：表格类 → scope 入口 → document 适配器
               ;; （enter 用 scope）。
               (:file "document-focus-table")
               (:file "document-focus-scope")
               ;; FM2 S4a：document 实现 eikonal.focus 的 navigable 协议
               ;; （character/word/line/paragraph）。
               (:file "document-focus-navigable")
               ;; 补全：光标处区间的候选与替换；模式只挂 provider，不认识 UI
               ;; （见 COMPLETION.LISP）。排在 STANDARD-BUFFER 之后：它要动缓冲区与装饰。
               (:file "completion")
               (:file "completion-sources")
               ;; 对象（一个目录或一个文件）：只记路径，与界面管理器无关。
               (:file "object")
               ;; 文件的读与写：正文怎么取、改没改，以及页面（:DOCUMENT）的编解码。
               ;; UD2: page elements <-> nodes, one mapping (size-ratchet split).
               ;; EF1：页头与缺包空壳。页头在 FILE-IO-PAGE 之后：写入端要问
               ;; DOCUMENT-FORM；缺包读取在 FILE-IO-READ 之前。
               ;; 通用 tree document + 文件格式注册表。具体格式（.eikon）由
               ;; eikonal.eikon 包注册；核心不引用任何格式类。
               ;; fragment → 缓冲区：粘贴时把节点变成 item、注解变成 decorations。
               ;; 排在 FILE-IO 之后：富文本的 :PRESENTATION 重建要用那里的
               ;; DOCUMENT-DECORATION-OBJECT。
               (:file "fragment-buffer")
               ;; RG1: register mode/hook/file-type/document-format/page/document
               ;; object registry providers with selfmod.
               (:file "registry-state")))
