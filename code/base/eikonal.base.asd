(defsystem "eikonal.base"
  :license "BSD"
  :depends-on ("eikonal.text.editing"
               ;; The node/position/annotation/fragment protocol.
               "eikonal.document")
  :serial t
  :components ((:file "packages")
               ;; 条件：EIKONAL.ERROR 是各层错误的共同祖先，DOCUMENT-SESSION 里的
               ;; DOCUMENT-OPERATION-NOT-ALLOWED 要继承它，所以排在前面。
               (:file "conditions")
               ;; EF1：页面操作符白名单与解释器。放在文件 IO 之前，CORE 的构造器
               ;; 在 FILE-IO-PAGE 里登记时需要它。
               (:file "page-whitelist")
               (:file "buffer")
               ;; UD2: backend-independent document operations (size-ratchet split).
               (:file "document-backend")
               ;; 定义来源：模式/扩展的注册表要记「这个定义从哪来」。
               (:file "source")
               ;; 钩子：模式钩子、minor 开关钩子都建在它上面，所以排在 MODE 前面。
               (:file "hooks")
               ;; 模式：要在 STANDARD-BUFFER 之前（那个类把 MODE-MIXIN 混进去），
               ;; 在 BUFFER 之后（默认方法要特化到 BUFFER 上）。
               (:file "mode")
               (:file "mode-state")
               (:file "mode-active")
               (:file "mode-hooks")
               (:file "mode-variables")
               (:file "mode-document")
               ;; Host eval protocol (buffer-package / mode-evaluate /
               ;; mode-defun-bounds); core-shipped modes specialize it without
               ;; depending on the GUI.
               (:file "mode-eval")
               (:file "mode-define")
               (:file "read-only-mode")
               ;; 文件类型 → 模式的关联表（见 §4 的 auto-mode）。
               (:file "file-type")
               ;; 目录级覆盖：项目目录里的 `.eikonal-modes`。
               (:file "directory-modes")
               ;; text-mode：纯文本是核心能力，也是没有后缀的文件/`.txt` 的默认模式。
               (:file "text-mode")
               (:file "decorations")
               (:file "decorations-edit")
               ;; kill ring：Emacs 那种全局剪切/复制环。纯文本，不认识 CLIM；命令层
               ;; 往里放、往外取（见 KILL-RING.LISP）。
               (:file "kill-ring")
               ;; Cluffer adapter 删除后剩余的中立入口（insert-nodes-at-cursor /
               ;; buffer-fragment）；document cursor 由后面的 TEXT-DOCUMENT 提供。
               (:file "buffer-document-neutral")
               ;; DS1 P1 的行级 text 后端：document 自己拥有正文（见
               ;; TEXT-DOCUMENT.LISP）。与 DOCUMENT-ADAPTER 并列，不依赖 buffer；
               ;; 行索引与 (行,列) 换算在它自己身上。
               (:file "text-document")
               ;; DI1：严格模式下的行索引检查（结构检查在 eikonal.document）。
               (:file "document-invariants")
               ;; 含行内对象的行：节点级重建的插入/删除（对象不丢）。
               (:file "text-document-edit-mixed")
               ;; 文本编辑前后的装饰平移挂点（默认 no-op；text-buffer 给方法）。
               (:file "text-document-decoration-hooks")
               ;; 光标位置的文本编辑（插入/删除/替换 + 注解平移）：排在
               ;; TEXT-DOCUMENT 之后，用它的行索引与位置换算。
               (:file "text-document-edit")
               ;; DS1 P2 主体：TEXT-DOCUMENT 的 text-editing cursor（见
               ;; DOCUMENT-CURSOR.LISP）。排在 TEXT-DOCUMENT 之后：用它的行索引与
               ;; 位置换算；generic 来自 eikonal.text.editing，base 只加方法。
               (:file "document-cursor")
               ;; document cursor 的插入/删除原语（排在 cursor 类之后）。
               (:file "document-cursor-edit")
               (:file "document-cursor-move")
               ;; DS1 P3 第一步：正文存在 document 里的 buffer（见 TEXT-BUFFER.LISP）。
               ;; 不接界面；P3 后续把 standard-buffer 切过来。
               (:file "text-buffer")
               ;; decorations 当 truth、annotations 当投影；编辑后装饰随事务平移。
               (:file "text-buffer-decorations")
               ;; 派生缓冲区的整体重建原语（RAW-WRITE 的唯一允许处；见
               ;; DERIVED-BUFFER.LISP）。排在 TEXT-BUFFER 之后。
               (:file "derived-buffer")
               ;; document session：surface 与 backend 之间的唯一一层（见
               ;; DOCUMENT-SESSION.LISP）。排在 MODE（要读能力）与
               ;; TEXT-BUFFER 之后。
               (:file "document-session")
               (:file "document-session-positions")
               (:file "document-session-tree")
               (:file "document-session-edit")
               ;; 补全：光标处区间的候选与替换；模式只挂 provider，不认识 UI
               ;; （见 COMPLETION.LISP）。排在 STANDARD-BUFFER 之后：它要动缓冲区与装饰。
               (:file "completion")
               (:file "completion-sources")
               ;; 对象（一个目录或一个文件）：只记路径，与界面管理器无关。
               (:file "object")
               ;; 文件的读与写：正文怎么取、改没改，以及页面（:DOCUMENT）的编解码。
               (:file "file-io")
               (:file "file-io-page")
               ;; UD2: page elements <-> nodes, one mapping (size-ratchet split).
               (:file "file-io-page-codec")
               ;; EF1：页头与缺包空壳。页头在 FILE-IO-PAGE 之后：写入端要问
               ;; DOCUMENT-FORM；缺包读取在 FILE-IO-READ 之前。
               (:file "page-header")
               (:file "placeholder")
               (:file "file-io-read")
               (:file "file-io-write")
               ;; 通用 tree document + 文件格式注册表。具体格式（.eikon）由
               ;; eikonal.eikon 包注册；核心不引用任何格式类。
               (:file "tree-document")
               ;; fragment → 缓冲区：粘贴时把节点变成 item、注解变成 decorations。
               ;; 排在 FILE-IO 之后：富文本的 :PRESENTATION 重建要用那里的
               ;; DOCUMENT-DECORATION-OBJECT。
               (:file "fragment-buffer")))
