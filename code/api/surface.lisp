;;;; eikonal.api 的共享 / 实验 / 内部三层，加一层不导出的历史出口（LM1-D；C1a，2026-11-10）。
;;;;
;;;; 契约面只由这张表决定，不靠每个 `DEFPACKAGE` 的导出顺序：
;;;;   :stable       被两个以上同级包共用、或 `documentation/extending.md` 写到的面；
;;;;                 这是“未来的自己与共享包”可以依赖的承诺；
;;;;   :experimental 为未来协议留的面，可以变，包要用必须显式声明；
;;;;   :internal     仍从 eikonal.api 导出：有消费者的单包私有管道，不承诺兼容；
;;;;   :private      不导出：没有同级包、文档或门禁断言在用（C1a 从 :internal 摘出）。
;;;;
;;;; 规则由 `check-api-surface` 执行：三层导出与 `EIKONAL.API` 的实际导出一一对应
;;;; （多一个少一个都红）；:internal 只能被一个包引用，第二个包开始用它就必须升
;;;; :stable；:private 只登记、不导出，新增导出必须先过 manifest。
;;;;
;;;; 字段版本：分层本身变化（重新归类、增删条目）时 +1，见 `API-SURFACE-VERSION`。

(cl:in-package #:eikonal.api)

(defparameter +api-surface-version+ 31
  "分层表的版本；重新归类或增删条目时 +1。")


(setf (documentation 'placeholder-provider 'function)
      "The provider package name recorded on a PLACEHOLDER-OBJECT, or NIL.

The write side uses it to add that provider to the page header's
`eikonal-requires`; the reader set it when the form named a declared but
unloaded provider (EF1 §3.4).")

(setf (documentation 'document-range-start 'function)
      "The START position of a DOCUMENT-RANGE (a DOCUMENT-POSITION).

Ranges are half-open [START, END); this accessor and MAKE-DOCUMENT-RANGE are the
pair a package needs to build or take apart one without touching the structure
representation.")

(setf (documentation 'document-position-internal 'function)
      "The optional object-internal coordinate of a DOCUMENT-POSITION.

CORE treats it as an ordered integer vector and does not interpret its
segments; an inline object (a formula) does.  NIL means the position is just
node + character offset.")

(setf (documentation 'document-surface-session 'function)
      "The document session displayed by a document surface pane, or NIL.

A package that needs to redraw the pane owning a session (instead of every
current pane) can scan FRAME-CURRENT-PANES and compare this value.")

(setf (documentation 'frame-main-surface-pane 'function)
      "The main document surface pane of an editor FRAME, or NIL.

This is the pane the frame opened for its primary document; auxiliary windows
have their own panes and are not returned here.")

(setf (documentation 'view-state-selection 'function)
      "The document selection range of a VIEW-STATE, or NIL when there is none.")

(defparameter *api-surface*
  '((:stable
     ADD-DECORATION ADD-HOOK API-STABILITY API-STABLE-P API-SYMBOLS BIND-KEY
     BIND-USER-KEY BUFFER CLIPBOARD-CURRENT-INLINE-OBJECTS
     CLIPBOARD-CURRENT-TEXT CLIPBOARD-PUSH-INLINE-OBJECT
     CLIPBOARD-PUSH-TEXT BUFFER-FILE BUFFER-LINE-STRING BUFFER-LOCAL-VALUE
     BUFFER-MODE BUFFER-READ-ONLY-P BUFFER-TEXT COMMAND-KEY-STRING
     CURRENT-BUFFER CURRENT-DOCUMENT-SESSION DEFFACE DEFINE-COMMAND
     DEFINE-FILE-ASSOCIATION DEFINE-FILE-TYPE DEFINE-GLOBAL-MINOR-MODE
     DEFINE-INTERNAL-COMMAND DEFINE-INTERPRETER-MODE DEFINE-MINOR-MODE
     DEFINE-MODE DEFINE-PAGE-OPERATOR DEFINE-RUNTIME-PACKAGE DEFINE-USER-COMMAND
     DISPLAY-MESSAGE
     DOCUMENT-DELETE DOCUMENT-ELEMENTS DOCUMENT-END-POSITION DOCUMENT-FILE-P
     DOCUMENT-FORM DOCUMENT-NODE-AT DOCUMENT-NODE-AT-PATH
     DOCUMENT-NODE-COUNT DOCUMENT-OBJECT-KIND
     DOCUMENT-OBJECT-PLAIN-TEXT DOCUMENT-OPERATION-NOT-ALLOWED
     DOCUMENT-POSITION-INDEX DOCUMENT-POSITION-PATH DOCUMENT-POSITION-INTERNAL
     DOCUMENT-RANGE-START DOCUMENT-SURFACE-SESSION DOCUMENT-VALUE-FORM
     DRAW-INLINE-OBJECT
     EDITOR-WINDOW FIND-COMMAND-BY-NAME FIND-MODE FIND-MODE-FOR-PATHNAME
     FRAME-MAIN-SURFACE-PANE
     FUNDAMENTAL-TABLE GLOBAL-TABLE INLINE-OBJECT-CLICK
     INLINE-OBJECT-COPY-OBJECT INLINE-OBJECT-ENTER INLINE-OBJECT-POSITION-AT
     INLINE-OBJECT-SELECT-INTERNAL
     INLINE-OBJECT-METRICS
     INLINE-OBJECT-P INLINE-OBJECT-PRESENTATION-TYPE INSERT-DOCUMENT
     INSERT-DOCUMENT-OBJECT INSERT-NODES-AT-CURSOR ITEM-AT-POINT LAYOUT
     LOAD-DOCUMENT-FROM-STREAM MAKE-BLOCK MAKE-CLIM-METRICS
     MAKE-DOCUMENT-POSITION MAKE-DOCUMENT-POSITION-PATH
     MAKE-DOCUMENT-RANGE MAKE-DOCUMENT-SESSION MAKE-SIMPLE-DOCUMENT
     MAKE-EDITOR-FRAME MAKE-EMPTY-STANDARD-BUFFER MAKE-INLINE-OBJECT
     MAKE-LINE-BREAK MAKE-TEXT-RUN MAKE-VIEW-STATE MODE-DOCUMENT-CAPABILITIES
     MODE-LIGHTER MODE-PARSE-DOCUMENT MODE-SERIALIZE-DOCUMENT NODE
     NODE-ATTRIBUTES NODE-CHILDREN NODE-KIND NODE-OBJECT NODE-PLAIN-TEXT
     NODE-TEXT NOTE-DOCUMENT-OBJECT-EDIT OPEN-DOCUMENT-WINDOW OPEN-LINK POINT
     PAGE-OPERATOR-P PLACEHOLDER-PROVIDER READ-MINIBUFFER-LINE REFRESH-CURRENT-PANE
     REGISTER-DOCUMENT-OBJECT-KIND
     REGISTER-FOCUS-ESCAPE-HANDLER REGISTER-INLINE-RESOLVER REGISTER-PACKAGE-LIFECYCLE RENDER-NODE
     RENDER-TEXT RULE SESSION-COMMAND-TABLE-OVERRIDE SESSION-DOCUMENT
     SESSION-EDIT SESSION-OBJECT-AT
     SESSION-READ-ONLY-P SESSION-REDO SESSION-UNDO SESSION-VIEW-STATE
     SET-BUFFER-MODE SET-FACE-ATTRIBUTE THEME-FACE-INK THEME-FACE-TEXT-STYLE
     UNREGISTER-DOCUMENT-OBJECT-KIND UNREGISTER-INLINE-RESOLVER
     USER-COMMAND-P VIEW-STATE-CARET VIEW-STATE-PACKAGE-STATE
     VIEW-STATE-SELECTION
     WRITE-DOCUMENT-TO-STREAM
     EVAL-FORM EVAL-STRING EVAL-BATCH EVAL-RESULT-PLIST EVAL-RESULT-SUMMARY
     BUFFER-PACKAGE BUFFER-CHARACTER-OFFSET MODE-EVALUATE MODE-DEFUN-BOUNDS
     MODE-SYMBOL-AT-POINT
     IMAGE-STATUS IMAGE-STATUS-PLIST)
    (:experimental
     BLOCK-BOX BLOCK-BOX-BACKGROUND BLOCK-BOX-COLUMNS BLOCK-BOX-INDENT
     BLOCK-BOX-KIND BLOCK-BOX-PADDING BLOCK-BOX-SPACING-AFTER
     BLOCK-BOX-SPACING-BEFORE BOX BOX-SOURCE CUSTOM-ENABLED-THEMES
     CUSTOM-SET-FACES CUSTOM-THEME-SET-FACES CUSTOM-THEME-SET-VARIABLES
     DEFTHEME DISABLE-THEME ENABLE-THEME FACE-ATTRIBUTE FACE-BACKGROUND
     FACE-BACKGROUND-INK FACE-FOREGROUND FACE-INK FACE-TEXT-STYLE
     FIND-PLATFORM-PROVIDER FIND-THEME GLUE HBOX HBOX-CHILDREN
     HBOX-FROM-BOXES KERN LAYOUT-HEIGHT LAYOUT-WIDTH LINE-BOX
     LINE-BOX-DESCENT LINE-BOX-NODE-FIRST LINE-BOX-NODE-LAST LOAD-THEME
     MAKE-TEXT-BOX MAKE-VBOX PAGE PAGE-Y1 PLATFORM-BUFFER-STATE
     PLATFORM-CALL-COMMAND PLATFORM-COMMAND PLATFORM-COMMAND-POLICY
     PLATFORM-COMMANDS PLATFORM-DOCUMENT-SUMMARY PLATFORM-IMAGE-GENERATION
     PLATFORM-LISP-ARGLIST PLATFORM-LISP-BUILD-SYSTEM PLATFORM-LISP-CALLERS
     PLATFORM-LISP-CLASS PLATFORM-LISP-COMPILE PLATFORM-LISP-DESCRIBE
     PLATFORM-LISP-EVAL PLATFORM-LISP-LOAD-FILE PLATFORM-LISP-LOAD-SYSTEM
     PLATFORM-LISP-MACROEXPAND PLATFORM-LISP-SYSTEM
     PLATFORM-LISP-WRITE-ENABLED-P PLATFORM-MODES PLATFORM-NODE-AT
     PLATFORM-NODE-AT-POINT PLATFORM-QUERY PLATFORM-RENDER-PAGE
     PLATFORM-RUNTIME-AVAILABLE-P PLATFORM-SELECTION PLATFORM-WHERE-IS
     TEXT-BOX-END TEXT-BOX-NODE-INDEX TEXT-BOX-OFFSETS TEXT-BOX-P
     TEXT-BOX-START THEME-ENABLED-P THEME-FACE-BACKGROUND-INK TYPESET-CONTEXT
     TYPESET-CONTEXT-METRICS TYPESET-CONTEXT-WIDTH TYPESET-NODE VBOX
     VBOX-CHILDREN VBOX-FROM-BOXES)
    (:internal
    *LINK-OPENED-HOOK* *OPEN-LINK-FUNCTION* +DOCUMENT-FILE-TYPE+
    +DOCUMENT-FORMAT-VERSION+ +DOCUMENT-READ-ONLY-HEADER+
    ANIMATED-INLINE-OBJECT-FRAME-TOKEN ANIMATED-INLINE-OBJECT-NEXT-DELAY
    ANIMATED-INLINE-OBJECT-P ANNOTATION ANNOTATION-ATTRIBUTES
    BEFORE-SAVE-HOOK BLOCK-PAGE-ELEMENT-P BOX-DEPTH BOX-HEIGHT BOX-WIDTH
    BOX-X BUFFER-CLOSED-HOOK BUFFER-DECORATIONS CALL-INLINE-RESOLVER
    CLEAR-DECORATIONS CLOSE-BUFFER COMMAND-LINE-ENTRIES-OF-TABLE
    COMMAND-LINE-NAMES-OF-TABLE COMMAND-NAME CURRENT-LINE-NUMBER
    CURRENT-VIEW-STATE DECORATION-ATTRIBUTES DEFINE-HOOK DOCUMENT
    DOCUMENT-ADD-CHANGE-LISTENER DOCUMENT-ANNOTATIONS
    DOCUMENT-CLEAR-UNDO-HISTORY DOCUMENT-FORMAT-FOR-PATH
    DOCUMENT-FROM-ELEMENTS DOCUMENT-INSERT
    DOCUMENT-LINE-COLUMN-POSITION DOCUMENT-NODES DOCUMENT-OBJECT-DETAILS
    DOCUMENT-OBJECT-LINK-TARGET DOCUMENT-PARSE DOCUMENT-PLAIN-TEXT
    DOCUMENT-POSITION-OFFSET DOCUMENT-RANGE-END
    DOCUMENT-READ-ONLY-P DOCUMENT-REMOVE-CHANGE-LISTENER DOCUMENT-REPLACE
    DOCUMENT-SERIALIZE DOCUMENT-SESSION DOCUMENT-SURFACE-PANE
    DOCUMENT-SURFACE-SYNC-COMMAND-TABLE
    DOCUMENT-SURFACE-TABLE DOCUMENT-EDITOR-COMMAND-TABLE
    EDITOR-STATE-DIRECTORY ENABLE-MINOR-MODE
    EXTENDED-COMMAND-HISTORY EXTENDED-COMMAND-OVERLAY-PARENT
    EXTENDED-COMMAND-PROVIDER FILE-FORMAT-FOR-PATH FIND-HOOK
    FRAGMENT-DOCUMENT-ELEMENTS FRAME-EDITOR-VISIBLE-P
    FRAME-MAIN-SURFACE-EXTRA-PANES INLINE-OBJECT
    INLINE-OBJECT-DELETE INLINE-OBJECT-EXTEND-SELECTION
    INLINE-OBJECT-INSERT-CHARACTER INLINE-OBJECT-MOVE
    INLINE-OBJECT-NEWLINE INLINE-OBJECT-CARET-P INLINE-OBJECT-REDO
    INLINE-OBJECT-SUB-BOX-SOURCE-AT INLINE-OBJECT-TYPESET-BOX
    INLINE-OBJECT-UNDO INLINE-RESOLVER INLINE-RESOLVER-CONTEXT-BASE-DIRECTORY
    INSERT-CHARACTERS LAYOUT-LINES LINE-BOX-ASCENT LINE-BOX-BOXES LINE-BOX-Y
    LINE-BREAK LIST-RUNTIME-PACKAGES LOAD-DOCUMENT LOAD-PACKAGE
    MAKE-BLOCK-PAGE MAKE-BOX MAKE-BUFFER-DOCUMENT-SESSION MAKE-HBOX
    MAKE-INLINE-RESOLVER-CONTEXT MAKE-RENDER-CONTEXT
    MAKE-TEXT-DOCUMENT MODE-ALLOWS-OPERATION-P MODE-WORD-BOUNDARY-KIND
    MOVE-CURSOR-TO-LINE NODE-BLOCK-KIND NODE-METRICS NODE-WITH-ATTRIBUTES
    OPEN-DOCUMENT-SESSION OPEN-MAIN-DOCUMENT-SURFACE OPEN-PATH PAGE-END-LINE
    PAGE-START-LINE PAGE-Y0 PAGINATE PAINT-TYPESET-LAYOUT
    PRESENT-INLINE-OBJECT READ-ONLY-MODE REGISTER-DOCUMENT-FORMAT
    REGISTER-EXTENDED-COMMAND-PROVIDER REGISTER-PLATFORM-PROVIDER REMOVE-HOOK
    RETURN-MAIN-DOCUMENT-SURFACE RUN-HOOK-FOR-BUFFER SAVE-BUFFER
    SESSION-BACKEND SESSION-MODE SET-EDITOR-VISIBLE SHOW-BUFFER
    SIMPLE-DOCUMENT SPLIT-WINDOW-IN-FRAME TEXT-BOX TEXT-BOX-STRING
    TEXT-RENDER-METRICS TEXT-RUN TEXT-RUN-ELEMENTS TREE-DOCUMENT
    TREE-DOCUMENT-FORMAT TREE-DOCUMENT-PATH TREE-DOCUMENT-READ-ONLY-P
    TREE-DOCUMENT-SAVE TYPESET-DOCUMENT TYPESET-OBJECT-BOX
    TYPESET-OBJECT-BOX-CHILDREN UNIQUE-BUFFER-NAME UNLOAD-PACKAGE
    UNREGISTER-DOCUMENT-FORMAT UNREGISTER-EXTENDED-COMMAND-PROVIDER
    UNREGISTER-FILE-TYPE UNREGISTER-PLATFORM-PROVIDER VIEW-DOCUMENT-SESSION
    WITH-DOCUMENT-TRANSACTION
    EVAL-RESULT EVAL-RESULT-STATUS EVAL-RESULT-VALUES EVAL-RESULT-PRINTED
    EVAL-RESULT-OUTPUT EVAL-RESULT-CONDITION EVAL-RESULT-RESTARTS
    EVAL-RESULT-BACKTRACE EVAL-RESULT-WARNINGS EVAL-RESULT-IMAGE
    EVAL-RESULT-DURATION EVAL-RESULT-SOURCE EVAL-RESULT-FORM EVAL-RESULT-BATCH
    EVAL-REQUEST MAKE-EVAL-REQUEST EVAL-IN-CHILD)
    (:private ; 不导出：没有同级包、文档或门禁断言在用（C1a/C1b，2026-11-11）。
    ; 符号仍在镜像里、也仍从 home 包导出；api-stability 记成 :PRIVATE。
    +DEFAULT-DOCUMENT-CAPABILITIES+ +DOCUMENT-CAPABILITY-KEYWORDS+
    +DOCUMENT-OPERATION-CAPABILITIES+ +DOCUMENT-UNDO-LIMIT+ AFTER-SAVE-HOOK
    ANNOTATION-ATTRIBUTES-AT ANNOTATION-COVERS-P ANNOTATION-EMPTY-P
    ANNOTATION-END ANNOTATION-START BUFFER-FRAGMENT
    CALL-WITH-DOCUMENT-TRANSACTION CHAT-SESSION-DOCUMENT
    COMMAND-KEY-SEQUENCES COMMAND-VISIBILITY COMMAND-VISIBLE-P CURRENT-COLUMN
    CURSOR-COLUMN CURSOR-LINE-NUMBER DEACTIVATE-MARK DECORATION-COVERS-P
    DECORATION-END-COLUMN DECORATION-END-LINE DECORATION-START-COLUMN
    DECORATION-START-LINE DOCUMENT-ADD-ANNOTATION DOCUMENT-BOUNDARY-ERROR
    DOCUMENT-BOUNDARY-ERROR-POSITION DOCUMENT-CHARACTER-COUNT
    DOCUMENT-CLEAR-ANNOTATIONS DOCUMENT-DECORATION-OBJECT
    DOCUMENT-DECORATION-PRESENTATION-P DOCUMENT-ERROR DOCUMENT-ERROR-DOCUMENT
    DOCUMENT-FORMAT DOCUMENT-FORMAT-FOR-TYPE DOCUMENT-FORMAT-FORM-FUNCTION
    DOCUMENT-FORMAT-MODE DOCUMENT-FORMAT-NAME
    DOCUMENT-FORMAT-READER DOCUMENT-FORMAT-SERIALIZER
    DOCUMENT-FORMAT-SUGGESTED-EXTENSION DOCUMENT-FORMAT-TYPES
    DOCUMENT-FORMAT-WRITER DOCUMENT-FRAGMENT DOCUMENT-FRAGMENT-ANNOTATIONS
    DOCUMENT-FRAGMENT-NODES DOCUMENT-FRAGMENT-ORIGINS DOCUMENT-FRAGMENT-P
    DOCUMENT-FRAGMENT-PLAIN-TEXT DOCUMENT-IMMUTABLE-ERROR
    DOCUMENT-IMMUTABLE-ERROR-OPERATION DOCUMENT-NODE-CAPABILITY
    DOCUMENT-OBJECT-KIND-PACKAGE DOCUMENT-OBJECT-KIND-REGISTERED-P
    DOCUMENT-OPERATION-CAPABILITY DOCUMENT-OPERATION-NOT-ALLOWED-CAPABILITY
    DOCUMENT-OPERATION-NOT-ALLOWED-MODE DOCUMENT-OPERATION-NOT-ALLOWED-NODE
    DOCUMENT-OPERATION-NOT-ALLOWED-OPERATION DOCUMENT-OPERATION-READ-ONLY-P
    DOCUMENT-OPERATION-UNSUPPORTED DOCUMENT-OPERATION-UNSUPPORTED-MODE
    DOCUMENT-OPERATION-UNSUPPORTED-OPERATION DOCUMENT-POSITION DOCUMENT-RANGE
    DOCUMENT-REDO DOCUMENT-REDOABLE-P DOCUMENT-REVISION DOCUMENT-TRANSACTION
    DOCUMENT-TRANSACTION-DOCUMENT DOCUMENT-TRANSACTION-EDITS DOCUMENT-UNDO
    DOCUMENT-UNDOABLE-P DOCUMENT-VIEW-STATE ENSURE-DOCUMENT-OPERATION
    FOREIGN-OBJECT FOREIGN-OBJECT-ARGUMENTS FOREIGN-OBJECT-NAME
    FOREIGN-OBJECT-SOURCE FRAGMENT-CHARACTER-COUNT FRAGMENT-CONCATENATE
    FRAGMENT-EMPTY-P FRAGMENT-NODE-COUNT FRAGMENT-WITH-ORIGINS
    INLINE-OBJECT-SUB-BOXES INLINE-RESOLVER-CONTEXT
    INLINE-RESOLVER-CONTEXT-MODE INLINE-RESOLVER-CONTEXT-SOURCE
    INSERT-FRAGMENT INTERNAL-COMMAND-P KILL-RING-CURRENT-ORIGIN
    KILL-RING-CURRENT-ORIGINS KILL-RING-ORIGIN KILL-RING-ORIGIN-BUFFER
    KILL-RING-ORIGIN-DESCRIPTION KILL-RING-ORIGIN-END
    KILL-RING-ORIGIN-END-COLUMN KILL-RING-ORIGIN-END-LINE
    KILL-RING-ORIGIN-MODE KILL-RING-ORIGIN-NAME KILL-RING-ORIGIN-P
    KILL-RING-ORIGIN-PATH KILL-RING-ORIGIN-START
    KILL-RING-ORIGIN-START-COLUMN KILL-RING-ORIGIN-START-LINE
    LEGACY-COMMAND-P LINE-DECORATION-LIST MAKE-ANNOTATION MAKE-DECORATION
    MAKE-DOCUMENT-FRAGMENT MAKE-DOCUMENT-PAGE MAKE-FOREIGN-OBJECT
    MAKE-KILL-RING-ORIGIN MAKE-MESSAGE-NODE MAKE-NODE-FROM-ELEMENT
    MAKE-TREE-DOCUMENT MARK MARK-ACTIVE-P MESSAGE-NODE MESSAGE-NODE-MESSAGE
    MODE-DOCUMENT-EDITABLE-P NODE-EQUAL OPEN-KILL-RING-ORIGIN
    OPEN-LINK-AT-POSITION OPEN-LINK-EXTERNALLY POSITION< POSITION<= POSITION=
    RANGE-EMPTY-P RENDER-CONTEXT RENDER-CONTEXT-ATTRIBUTES
    RENDER-CONTEXT-BACKGROUND-INK RENDER-CONTEXT-INK
    RENDER-CONTEXT-PRESENTATION RENDER-CONTEXT-TEXT-STYLE
    RENDER-INLINE-OBJECT REPLACE-DECORATIONS RICH-TEXT-OBJECT
    RUNTIME-API-VERSION SESSION-PARSE SESSION-SERIALIZE SITE SLICE-NODES
    TEXT-DOCUMENT-HAS-OBJECTS TEXT-DOCUMENT-HAS-OBJECTS-DOCUMENT
    TEXT-DOCUMENT-HAS-OBJECTS-P TEXT-MODE TREE-DOCUMENT-COMPARABLE-FORM
    TREE-DOCUMENT-FORMAT-P TREE-DOCUMENT-LOAD TREE-DOCUMENT-MODIFIED-P
    TREE-DOCUMENT-NOTE-SAVED TREE-DOCUMENT-SAVE-AS TREE-DOCUMENT-SAVED-FORM
    VIEW-STATE-MARK VIEW-STATE-SCROLL WITH-DOCUMENT-EDIT))
  "eikonal.api 的符号分层。键是 :STABLE / :EXPERIMENTAL / :INTERNAL / :PRIVATE。
  :PRIVATE 是不再导出的历史出口：仍在镜像里，但没有任何消费者，也不承诺。")

(defun api-stability (symbol)
  "SYMBOL 在 `EIKONAL.API` 契约面里的层级：:STABLE / :EXPERIMENTAL / :INTERNAL /
  :PRIVATE（历史出口，不从 eikonal.api 导出）。

  不在表里给 NIL（未分类 = 审计失败，不静默当成内部）。"
  (check-type symbol symbol)
  (block found
    (dolist (group *api-surface*)
      (when (member symbol (rest group) :test #'eq)
        (return-from found (first group))))
    nil))

(defun api-stable-p (symbol)
  "SYMBOL 是否属于共享面（:STABLE）。"
  (eq :stable (api-stability symbol)))

(defun api-symbols (stability)
  "某一层（:STABLE / :EXPERIMENTAL / :INTERNAL / :PRIVATE）的全部符号。"
  (let ((group (assoc stability *api-surface*)))
    (unless group
      (error "未知的 API 层：~s" stability))
    (copy-list (rest group))))

;;; 分层查询本身也从 EIKONAL.API 导出：工具与审计要问「这个符号稳不稳」。
;;; 导出由 `code/api/api-manifest.sexp` 生成（Cut 3c），tested by `--check`。
;;; ---------------------------------------------------------------------------
;;; 稳定面的文档字符串
;;; ---------------------------------------------------------------------------
;;;
;;; 共享面是承诺：每个 :STABLE 符号都要有一句「它保证什么」。这些符号的文档字符串
;;; 放在这里而不是各自的包，是因为分层属于 API 层；`CHECK-API-SURFACE` 要求每个
;;; :STABLE 符号都有文档，缺一个就红。部分 :INTERNAL 符号也留了文档，方便未来的自己。

(dolist (entry
         '((read-only-mode :type "只读 minor mode：打开后缓冲区拒绝正文写。")
           (buffer :type "编辑器缓冲区：一段可编辑文本 + 模式/变量/文件路径。")
           (layout :type "排版结果的根（页 → 段 → 行 → 盒）；LAYOUT-* 读它的槽。")
           (rule :type "水平分隔线盒（typeset 的 RULE）。")
           (box-depth :function "盒的下伸（基线以下的像素）。")
           (box-height :function "盒的高度（基线以上的像素）。")
           (box-width :function "盒的宽度（像素）。")
           (box-x :function "盒在父盒里的 x 偏移。")
           (layout-lines :function "把一段 document 排成行盒列表。")
           (line-box-ascent :function "行盒基线以上的高度。")
           (line-box-boxes :function "行盒里的子盒，按绘制顺序。")
           (line-box-y :function "行盒在容器里的 y 偏移。")
           (make-box :function "构造一个盒；扩展用它与 HBOX-FROM-BOXES 打包对象。")
           (make-hbox :function "构造水平盒：子盒从左到右排列。")
           (page-end-line :function "页面最后一行的行号（0 起）。")
           (page-start-line :function "页面第一行的行号（0 起）。")
           (page-y0 :function "页面在版面里的 y 起点。")
           (text-box-string :function "文本盒对应的字符串。")
           (buffer-mode :function "缓冲区的 major mode 对象。")
           (buffer-read-only-p :function "缓冲区是否只读（major/minor mode 的结果）。")
           (current-buffer :function "frame 线程上的当前缓冲区；没有给 NIL。")
           (decoration-attributes :function "装饰（annotation 投影）的属性 plist。")
           (document-elements :function "document 的元素序列（文本运行/对象/换行）。")
           (document-read-only-p :function "document 是否只读。")
           (document-surface-session :function "document surface 窗格显示的 session。")
           (frame-editor-visible-p :function "frame 的编辑区是否显示。")
           (frame-main-surface-extra-panes :function "主 surface 分区出来的额外窗格。")
           (frame-main-surface-pane :function "frame 的主编辑 surface 窗格；没有给 NIL。")
           (make-clim-metrics :function "用 CLIM 文本样式构造一个度量器。")
           (make-empty-standard-buffer :function "空缓冲区（兼容名；等同 MAKE-EMPTY-TEXT-BUFFER）。")
           (mode-lighter :function "模式在状态行上的 lighter 字符串。")
           (render-node :function "把 document 节点画到 stream 上（扩展的绘制入口）。")
           (session-backend :function "session 的后端类型（:buffer / :tree / :builder）。")
           (session-document :function "session 对应的 document。")
           (session-mode :function "session 的 mode。")
           (session-read-only-p :function "session 是否只读。")
           (session-view-state :function "session 的 view state（光标/选区/滚动）。")
           (tree-document-format :function "tree document 的格式描述（.eikon 等）。")
           (tree-document-path :function "tree document 的来源路径；内存投影给 NIL。")
           (tree-document-read-only-p :function "tree document 是否只读。")
           (typeset-object-box-children :function "typeset 对象盒的子盒（provider 返回 hbox 时）。")
           (view-state-caret :function "view state 的光标（document position）。")
           (document-node-at-path :function "按路径（子节点下标链）取 document 节点。")
           (document-position-index :function "document position 的根层节点下标。")
           (document-position-path :function "document position 的完整路径（子节点下标链）。")
           (make-document-position-path :function "构造带路径的 document position（块内/行内对象内部位置）。")
           (inline-resolver-context-base-directory :function "解析行内对象时允许的根目录。")
           (make-document-position :function "构造 document position（index + offset）。")
           (make-simple-document :function "用节点序列构造一个 document（包/测试的通用入口）。")
           (document-line-column-position :function "把 (行, 列) 换成 document position（text-buffer 的行索引）。")
           (make-document-range :function "构造 document range（start/end position）。")
           (node-attributes :function "节点自己的属性 plist。")
           (theme-face-ink :function "主题里某个 face 的前景色。")
           (document-surface-table :variable "document surface 的命令表。")
           (fundamental-table :variable "纯文本命令表（帮助/补全/line view 共用）。")
           (global-table :variable "编辑器全局命令表（用户键绑定的根）。")
           (before-save-hook :variable "保存之前的钩子（RUN-HOOK）。")
           (buffer-closed-hook :variable "缓冲区关闭之后的钩子。")))
  (let ((symbol (first entry))
        (kind (second entry))
        (text (third entry)))
    ;; SBCL 对「符号」直接 SETF DOCUMENTATION 不支持（会 warning 并丢弃）；
    ;; 函数挂到函数对象，类挂到 class 对象，变量走 SBCL 的 info 数据库。
    (labels ((try (object doc-type)
               (handler-case
                   (progn (setf (documentation object doc-type) text) t)
                 (condition () nil))))
      (cond
        ((and (eq kind :function) (fboundp symbol))
         (try (fdefinition symbol) 'function))
        ((eq kind :type)
         (try (find-class symbol nil) 'type))
        ((eq kind :variable)
         #+sbcl (setf (sb-int:info :variable :documentation symbol) text)
         #-sbcl (try symbol 'variable))
        (t (try symbol kind))))))
