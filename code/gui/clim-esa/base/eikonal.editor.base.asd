(defsystem "eikonal.editor.base"
  :version "1.0.0"
  :license "BSD"
  :depends-on ("eikonal.clim"
               "eikonal.base"
               ;; PACKAGES.LISP 直接 import 这两个包；不能靠传递依赖。
               "eikonal.conditions"
               "eikonal.document"
               ;; EX1.1: 度量、绘制遍历与行内对象协议下沉到共享 CLIM 后端；
               ;; GUI 只保留 presentation 记录与编辑区绘制。
               "eikonal.typesetting.clim"
               ;; 折叠状态机制（纯 CL）：编辑器折叠 heading/list-item 的 view state。
               "eikonal.fold"
               ;; Node -> presentation projection (handles/kinds, CLIM-free).
               "eikonal.presentation"
               "eikonal.typesetting"
               ;; 命名 face / 主题系统：编辑器只消费 face，不定义主题文件。
               "eikonal.theme"
               "eikonal.appearance"
               ;; 直接引用的包必须在 :depends-on 里写全，不能指望别人传递过来 ——
               ;; 换个加载顺序就会断（INFO.PANE 那次就是这么炸的）。下面三个是
               ;; 从实际引用里对出来的：TEXT.EDITING（PACKAGES.LISP 的
               ;; edit 这一个 nickname 与 DOCUMENT.LISP 的引用）
               ;; 和 CLUFFER 以前靠 EIKONAL.BASE 传递，ALEXANDRIA 靠 CLIM 传递。
               "alexandria"
               "eikonal.text.editing"
               "eikonal.esclados.standard-key-bindings"
               "eikonal.clim.esa.command-table-manipulation"
               ;; PACKAGES.LISP 里的 #:cmd nickname 指的就是它（没人绑的按键交给谁，
               ;; 见 CHAT.LISP 的「输入行」一节）。注意系统名是 `...command.processing`，
               ;; 包名才是 `...command.processor`。
               "eikonal.esclados.command-processing"
               "eikonal.esclados.minibuffer"
               "eikonal.esclados.frame"
               "eikonal.clim.esa.pane"
               "eikonal.esclados.top-level"
               "eikonal.clim.esa.buffer"
               ;; PACKAGES.LISP 里的 #:info nickname 指的就是它，必须显式声明：
               ;; 以前是靠 esclados.io → eikonal.esclados（伞系统）顺带加载进来的。
               "eikonal.clim.esa.info-pane"
               "eikonal.clim.esa.utilities")
  :serial t
  :components ((:file "packages")
               ;; 文件/显示元数据：base:buffer 的槽 + esclados 协议转发。
               (:file "buffer-metadata")
               ;; 命令来源：包在 CLIM 的 DEFINE-COMMAND 外面，记定义文件（见 §4）。
               (:file "command-source")
               ;; 缺字（汉字、全角标点）由系统里的 Noto Sans CJK SC 黑体补：
               ;; 字体层的 FreeType 逐字退回在这里定「用哪一份」，见 cjk-font.lisp。
               (:file "appearance-fonts")
               (:file "cjk-font")
               ;; 界面文字（:UI 族）单独一套比例字体：正文等宽网格不动，状态栏/顶栏/
               ;; 标签改由这里注册的 Inter 画，见 ui-font.lisp。
               (:file "ui-font")
               (:file "inline-object")
               (:file "inline-object-box")
               (:file "inline-object-copy")
               (:file "inline-object-keys")
               (:file "link")
               (:file "document")
               ;; 节点渲染注册表：text-run / line-break / inline-object / block 的
               ;; 度量与绘制，以及从一个 document 直接画（见 RENDERER.LISP）。
               (:file "renderer")
               ;; 节点 -> presentation 的 CLIM 胶水：六个默认呈现类型、每段盒的
               ;; :SINGLE-BOX record、accept 状态协议与候选缓存。
               (:file "presentation")
               ;; EX1.1: 绘制层在 eikonal.typesetting.clim；这里只挂 GUI 钩子
               ;; （presentation 记录、样式流环境）。要晚于 PRESENT-NODE-SEGMENT。
               (:file "typeset-hooks")
               (:file "ui-scale")
               (:file "appearance-ui")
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
