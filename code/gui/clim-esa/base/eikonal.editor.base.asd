(defsystem "eikonal.editor.base"
  :license "BSD"
  :depends-on ("eikonal.clim"
               "eikonal.base"
               ;; 折叠状态机制（纯 CL）：编辑器折叠 heading/list-item 的 view state。
               "eikonal.fold"
               ;; Node -> presentation projection (handles/kinds, CLIM-free).
               "eikonal.presentation"
               "eikonal.typesetting"
               ;; 命名 face / 主题系统：编辑器只消费 face，不定义主题文件。
               "eikonal.theme"
               ;; 直接引用的包必须在 :depends-on 里写全，不能指望别人传递过来 ——
               ;; 换个加载顺序就会断（INFO.PANE 那次就是这么炸的）。下面三个是
               ;; 从实际引用里对出来的：TEXT.EDITING（PACKAGES.LISP 的
               ;; edit 这一个 nickname 与 DOCUMENT.LISP 的引用）
               ;; 和 CLUFFER 以前靠 EIKONAL.BASE 传递，ALEXANDRIA 靠 CLIM 传递。
               "alexandria"
               "eikonal.text.editing"
               "eikonal.esclados.standard-key-bindings"
               "eikonal.esclados.command-table-manipulation"
               ;; PACKAGES.LISP 里的 #:cmd nickname 指的就是它（没人绑的按键交给谁，
               ;; 见 CHAT.LISP 的「输入行」一节）。注意系统名是 `...command.processing`，
               ;; 包名才是 `...command.processor`。
               "eikonal.esclados.command-processing"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.frame"
               "eikonal.esclados.pane"
               "eikonal.esclados.top-level"
               "eikonal.esclados.buffer"
               ;; PACKAGES.LISP 里的 #:info nickname 指的就是它，必须显式声明：
               ;; 以前是靠 esclados.io → eikonal.esclados（伞系统）顺带加载进来的。
               "eikonal.esclados.info-pane"
               "eikonal.esclados.utilities")
  :serial t
  :components ((:file "packages")
               ;; 查询出错时的去重上报（WITH-NOTED-ERRORS）；所有只读查询共用。
               (:file "query-errors")
               ;; 文件/显示元数据：base:buffer 的槽 + esclados 协议转发。
               (:file "buffer-metadata")
               ;; 命令来源：包在 CLIM 的 DEFINE-COMMAND 外面，记定义文件（见 §4）。
               (:file "command-source")
               ;; 缺字（汉字、全角标点）由系统里的 Noto Sans CJK SC 黑体补：
               ;; 字体层的 FreeType 逐字退回在这里定「用哪一份」，见 cjk-font.lisp。
               (:file "cjk-font")
               (:file "inline-object")
               (:file "inline-object-box")
               (:file "inline-object-copy")
               (:file "inline-object-keys")
               (:file "link")
               (:file "document")
               ;; 节点渲染注册表：text-run / line-break / inline-object / block 的
               ;; 度量与绘制，以及从一个 document 直接画（见 RENDERER.LISP）。
               (:file "renderer")
               ;; 按 document 节点量版面：文本框/对象框/块框与像素 ↔ 节点位置。
               (:file "typeset-metrics")
               ;; 节点 -> presentation 的 CLIM 胶水：六个默认呈现类型、每段盒的
               ;; :SINGLE-BOX record、accept 状态协议与候选缓存。必须在 TYPESET-PAINT
               ;; 之前：绘制时调 PRESENT-NODE-SEGMENT。
               (:file "presentation")
               (:file "typeset-paint")
               ;; 块的外框/底色（UD1 Stage 3.2）：要晚于 TYPESET-PAINTER 的定义。
               (:file "block-presentation")
               (:file "ui-scale")
               (:file "with-current-cursor")
               ;; 结构化文本折叠的纯逻辑：状态/隐藏范围/layout 谓词（无 CLIM）。
               (:file "block-fold")
               (:file "cursor-visibility")
               ;; Command tables
               (:file "macros")
               (:file "insert-table")
               (:file "delete-table")
               (:file "delete-table-kill")
               ;; 词边界协议与默认 provider（WB1）：C-左/右、M-d/M-BS、M-@ 共用。
               ;; 要在 MOTION-TABLE 之前 —— 命令表里的词位移命令只做位置适配，判定在这里。
               (:file "word-boundary")
               (:file "motion-table")
               (:file "global-command-table")
               ;; 撤销/重做命令与按键；要在 GLOBAL-COMMAND-TABLE 之后（命令进的就是
               ;; 那张表）。
               (:file "undo-table")
               ;; HX1：URI 超链接作为 core 组件默认加载（不再是 eikonal.link 包）。
               ;; 数据/渲染/命令都在 eikonal.hyperlink 包里；放在 GLOBAL-COMMAND-TABLE
               ;; 之后，命令表与 define-user-command 此时都已定义。
               (:file "hyperlink-packages")
               (:file "hyperlink-objects")
               (:file "hyperlink-render")
               (:file "hyperlink-commands")
               ;; 按缓冲区的模式挑视图（MAKE-VIEW-FOR-BUFFER）；切模式在
               ;; EIKONAL.EDITOR 的 MODE.LISP 里。
               (:file "mode")))
