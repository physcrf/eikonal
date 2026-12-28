;;; 焦点对象：聊天输入框 / 对话区 / 编辑器，只有一个答案。
;;;
;;; 以前「现在焦点在谁身上」由四处各自推导：PRESENT-WINDOW（GUI-FRAME）、
;;; DOCUMENT-SURFACE-FOCUS-PANE（GUI-FRAME）、CARET-SHOWN-P（GUI-EVENTS /
;;; DOCUMENT-SURFACE-PAINT）与 FIND-APPLICABLE-COMMAND-TABLE（GUI-COMMANDS）各写一遍
;;; `cond`，帮助页还要再写一遍。任何一处漏改，光标、方向键、命令表就会各指一个窗格。
;;;
;;; 这个文件把那次推导收敛成 FOCUS-TARGET：KIND / PANE / SESSION / COMMAND-TABLE /
;;; CARET-PANE / BUFFER 一次算清，其余访问器从它派生（见 GUI-FRAME / GUI-EVENTS /
;;; GUI-COMMANDS）。帮助与补全是**覆盖层**：它们叠在焦点之上决定命令表，但不改写焦点
;;; 本身；关掉覆盖层，焦点还是原来那个。
(cl:in-package #:eikonal.editor.surface)

;; 这些函数在本文件之后加载（GUI-EVENTS / MAIN-SURFACE / BUFFER-SWITCH 等）。这里只声明
;; 签名，运行时才调用；不声明的话编译期会报一堆「undefined function」。
(declaim (ftype (function (t) t) editor-window)
         (ftype (function (t) t) editor-area-visible-p)
         (ftype (function (t) t) eikonal.editor.surface:main-surface-current-pane)
         (ftype (function (t) t) buffer-of-pane)
         (ftype (function (t) t) document-editor-command-table-override))

(defun focus-frame-on (frame target)
  "Set FRAME's focus target to TARGET (:input / :transcript / :editor).

The one writer of the focus target outside the FOCUS-TARGET class machinery.
Every former direct focus-target write now comes here, so a later
instrumentation or an invariant check has a single place to hook (D5 P2a).
The value is validated by the writer exactly as before."
  (setf (focus-target frame) target)
  frame)

;;; D5 P2b：可见性标志的唯一写点。以前 chat/*、gui-commands、帮助/临时页各自
;;; `(setf (frame-…-visible-p …))`，刷新时机与焦点归属因此有两套；现在都走这里，
;;; 布局刷新仍由 RELAYOUT-FRAME 负责（SEE WINDOWS-TREE.LISP）。

(defun set-chat-visible-flag (frame value)
  "Set FRAME's chat-column visibility flag; the only direct writer (D5 P2b)."
  (setf (frame-chat-visible-p frame) (and value t)))

(defun set-editor-visible-flag (frame value)
  "Set FRAME's editor-column visibility flag; the only direct writer (D5 P2b)."
  (setf (frame-editor-visible-p frame) (and value t)))

(defun set-help-full-window-flag (frame value)
  "Set FRAME's help-full-window flag; the only direct writer (D5 P2b)."
  (setf (frame-help-full-window-p frame) (and value t)))

(defclass focus-target ()
  ((frame :initarg :frame :reader focus-target-frame)
   (pane :initarg :pane :initform nil :reader focus-target-pane)
   (present-pane :initarg :present-pane :initform nil :reader focus-target-present-pane)
   (session :initarg :session :initform nil :reader focus-target-session)
   (command-table :initarg :command-table :initform nil
                  :accessor %focus-target-command-table)
   (caret-pane :initarg :caret-pane :initform nil :reader focus-target-caret-pane)
   (buffer :initarg :buffer :initform nil :reader focus-target-buffer)
   (overlays :initarg :overlays :initform '() :accessor focus-target-overlays)
   (owner :initarg :owner :initform :editor :accessor focus-target-owner))
  (:documentation
   "一次焦点解析的结果（GB1：KIND 由子类分派，不再靠槽 + CASE）。

FRAME / PANE / PRESENT-PANE / SESSION / CARET-PANE / BUFFER 来自当次解析；
COMMAND-TABLE / OVERLAYS / OWNER 由 FOCUS-TARGET 构造后填入。"))

(defclass editor-focus (focus-target) ())
(defclass input-focus (focus-target) ())
(defclass transcript-focus (focus-target) ())

(defgeneric focus-target-kind (target)
  (:documentation "逻辑焦点种类；由 FOCUS-TARGET 的具体子类回答。")
  (:method ((target editor-focus)) :editor)
  (:method ((target input-focus)) :input)
  (:method ((target transcript-focus)) :transcript))

(defgeneric focus-target-default-owner (target)
  (:documentation "不带覆盖层时，这个焦点类别的命令 owner。")
  (:method ((target editor-focus)) :editor)
  (:method ((target input-focus)) :chat-input)
  (:method ((target transcript-focus)) :chat-transcript))

(defun %chat-input-pane-usable-p (frame)
  "聊天输入窗格是不是真的可用（停用时焦点不能落进看不见的输入框）。"
  (let ((input (frame-chat-input frame)))
    (and input (eikonal.clim:sheet-enabled-p input))))

(defun %focus-target-kind (frame)
  "逻辑焦点。和旧 PRESENT-WINDOW 的 `cond` 同序，但只写这一次。

对话区优先于输入框（两者同时为真时对话区赢）；聊天列收起来时焦点回编辑区 —— 输入框
看不见，字不能打进一块看不见的窗格。编辑区「想显示」但宽度是 0 时（窗口比聊天列还窄）
焦点落回输入框。"
  (cond
    ((not (frame-chat-visible-p frame)) :editor)
    ((and (eq (frame-chat-focus frame) :transcript)
          (frame-chat-transcript-surface-pane frame))
     :transcript)
    ((and (%chat-input-pane-usable-p frame)
          (or (eq (frame-chat-focus frame) :input)
              (not (frame-editor-visible-p frame))
              (not (editor-area-visible-p frame))))
     :input)
    ;; 输入框停用（例如没有 DeepSeek 凭据）且编辑区收着时，焦点留在只读对话区；
    ;; 不要落进一个已经不可见的输入窗格。
    ((and (frame-chat-transcript-surface-pane frame)
          (not (editor-area-visible-p frame)))
     :transcript)
    (t :editor)))

(defun %focus-target-present-pane (frame)
  "「字会打到哪里」：旧 FRAME:PRESENT-WINDOW 的答案，逐条照搬。

它和 PANE 分开：焦点在对话区时光标在对话区，但字仍打到输入框/编辑区。"
  (cond
    ((not (frame-chat-visible-p frame))
     (editor-window frame))
    ((and (%chat-input-pane-usable-p frame)
          (or (eq (frame-chat-focus frame) :input)
              (not (frame-editor-visible-p frame))
              ;; 编辑区“想显示”但宽度是 0：不能把字送进看不见的窗格。
              (not (editor-area-visible-p frame))))
     (frame-chat-input frame))
    ((and (frame-chat-transcript-surface-pane frame)
          (not (editor-area-visible-p frame)))
     (frame-chat-transcript-surface-pane frame))
    (t (editor-window frame))))

(defun %focus-target-table (name frame)
  "按名字取命令表；还没建出来时回落到 frame 自己的表（启动早期那一轮）。"
  (or (with-noted-errors () (eikonal.clim:find-command-table name))
      (eikonal.clim:frame-command-table frame)))

(defun %focus-target-help-table (frame fallback)
  "帮助页占整窗时它自己的表：主 surface 的 session 模式表，没有就只读 surface 表。"
  (let* ((pane (or (with-noted-errors () (eikonal.editor.surface:main-surface-current-pane frame))
                   (with-noted-errors () (editor-window frame))))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (mode (and session (base:session-mode session)))
         (table (and mode
                     (with-noted-errors ()
                       (eikonal.clim:find-command-table
                        (base:mode-command-table mode))))))
    (or table
        (%focus-target-table 'document-surface-table frame)
        fallback)))

(defun %focus-target-document-editor-p (frame)
  "FRAME 是不是 DOCUMENT-EDITOR。

本文件比 DOCUMENT-EDITOR.LISP 先加载，编译时那个类还不存在，所以运行时再找类；
主 frame 也是 frame，不能直接问 DOCUMENT-EDITOR-COMMAND-TABLE-OVERRIDE（它只对
document-editor 有方法）。"
  (let ((class (find-class 'document-editor nil)))
    (and class (typep frame class))))

(defun %focus-target-session-table (session)
  "SESSION 自己要求的那张表（临时编辑上下文），没有就 NIL。

公式编辑是第一个用户：焦点在公式里时 SESSION-COMMAND-TABLE-OVERRIDE 返回
FORMULA-EDITOR-TABLE，Tab / C-c C-] 这些公式键才解析得到。**编辑区和聊天输入框
都要问**：输入框也是 document session，公式插进去以后不给这张表，字符还能进公式，
但 Tab、C-c C-/、C-c C-] 全都落到文档键上（用户 2026-11-29 要求输入框能数学输入）。"
  (let ((override (and session
                       (with-noted-errors ()
                         (base:session-command-table-override session))))
        (plugin (and session
                     (with-noted-errors ()
                       (base:session-plugin-command-table session)))))
    (and (or override plugin)
         (with-noted-errors ()
           (eikonal.clim:find-command-table (or override plugin) :errorp nil)))))

(defun %focus-target-editor-table (frame fallback)
  "编辑区的表：session 编辑上下文 > 命令表覆盖项 > session 模式表 > surface 表。

公式这类“对象内部的临时编辑上下文”由 session 自己声明要哪张表（见
SESSION-COMMAND-TABLE-OVERRIDE）；它比模式表更具体，必须在模式表之前问。"
  (let* ((pane (or (with-noted-errors () (eikonal.editor.surface:main-surface-current-pane frame))
                   (with-noted-errors () (editor-window frame))))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (mode (and session (base:session-mode session)))
         (mode-table (and mode
                          (with-noted-errors ()
                            (base:mode-command-table mode))))
         (session-table (%focus-target-session-table session)))
    (or session-table
        (and (%focus-target-document-editor-p frame)
             (with-noted-errors ()
               (document-editor-command-table-override frame)))
        (and mode-table
             (with-noted-errors ()
               (eikonal.clim:find-command-table mode-table)))
        (if (and pane (eikonal.editor.surface:document-surface-editable-p pane))
            (%focus-target-table 'main-document-surface-table frame)
            ;; 主编辑区的只读 surface（line view / 只读缓冲区）：Esc 不能落回只读窗口那张
            ;; 表的 COM-DOCUMENT-SURFACE-QUIT —— 那一下会把整个 eikonal 关掉（见
            ;; MAIN-LINE-VIEW-TABLE）。这一支只服务主 frame 的编辑区；独立只读文档窗口
            ;; 走的是 frame-command-table 的回落，仍用 DOCUMENT-SURFACE-TABLE。
            (%focus-target-table 'main-line-view-table frame))
        fallback)))

(defun %focus-target-overlays (frame target)
  "当前叠在焦点上的覆盖层，最上层在前。

CH1-E 之后先取逻辑浮层栈（OVERLAY-LAYER.LISP），再把仍然直接由标志表示的
补全/帮助并进来；重复的 KIND 只保留栈里的位置。补全在帮助之上。"
  (declare (ignore target))
  (remove-duplicates
   (append (mapcar (lambda (entry) (getf entry :kind))
                   (frame-chat-overlays frame))
           (when (frame-completion-session frame) '(:completion))
           (when (frame-help-full-window-p frame) '(:help)))
   :test #'eq))

(defun %focus-target-overlay-table (target)
  "聊天浮层自带的命令表；没有给 NIL。"
  (loop for entry in (frame-chat-overlays (focus-target-frame target))
        for table = (getf entry :command-table)
        when table return table))

(defun %focus-target-fallback-table (target)
  (eikonal.clim:frame-command-table (focus-target-frame target)))

(defgeneric focus-target-command-table (target)
  (:documentation
   "TARGET 的按键该查哪张表；覆盖层（浮层/补全/帮助）在 :AROUND 里先算。")
  (:method ((target editor-focus))
    (%focus-target-editor-table (focus-target-frame target)
                                (%focus-target-fallback-table target)))
  (:method ((target transcript-focus))
    (%focus-target-table 'chat-surface-table (focus-target-frame target)))
  (:method ((target input-focus))
    ;; 输入框里的公式（C-c C-m 插进去的）也要拿到公式表，见
    ;; %FOCUS-TARGET-SESSION-TABLE。
    (or (%focus-target-session-table (focus-target-session target))
        (%focus-target-table 'chat-input-table (focus-target-frame target))))
  (:method :around ((target focus-target))
    (let* ((frame (focus-target-frame target))
           (overlays (focus-target-overlays target))
           (completion (frame-completion-session frame)))
      (or (%focus-target-overlay-table target)
          (and (member :completion overlays)
               completion
               (eq (focus-target-present-pane target)
                   (base:completion-session-pane completion))
               (%focus-target-table 'completion-table frame))
          (and (member :help overlays)
               (%focus-target-help-table frame
                                         (%focus-target-fallback-table target)))
          (call-next-method)))))

(defun frame-top-focus-owner (frame)
  "FRAME 当前覆盖层 owner；F4.7 起从 UI 标志派生，不再单独压 owner 栈。

help 由 FRAME-HELP-FULL-WINDOW-P 表达，temporary 由
%TEMPORARY-WINDOW-OF-FRAME 表达；两者都是已有的 UI 状态，不再维护第二份
KIND 栈。"
  (when (typep frame 'eikonal)
    (cond
      ((frame-help-full-window-p frame) :help)
      ((and (fboundp '%temporary-window-of-frame)
            (with-noted-errors ()
              (%temporary-window-of-frame frame)))
       :temporary)
      (t nil))))

(defun push-focus-owner (frame kind &key pane)
  "兼容入口：F4.7 起 owner 由 UI 标志派生，不再写栈。返回 KIND。"
  (declare (ignore frame pane))
  kind)

(defun pop-focus-owner (frame kind)
  "兼容入口：F4.7 起 owner 由 UI 标志派生，不再写栈。返回 T。"
  (declare (ignore frame kind))
  t)

(defun %focus-target-owner (frame target)
  "按键/命令当前归谁：模态层优先，其次聊天焦点，最后编辑区。"
  (let ((overlays (focus-target-overlays target))
        (top (frame-top-focus-owner frame)))
    (cond
      ((eq top :temporary) :temporary)
      ((eq top :help) :help)
      ((member :completion overlays) :completion)
      ((or (member :help overlays)
           (frame-help-full-window-p frame))
       :help)
      ((and (fboundp '%temporary-window-of-frame)
            (with-noted-errors ()
              (%temporary-window-of-frame frame)))
       :temporary)
      (t (focus-target-default-owner target)))))

(defun focus-target (frame)
  "FRAME 现在的焦点对象；非 EIKONAL frame 给 NIL。

每次调用都重算（焦点、布局、覆盖层都可能在两次调用之间变），不缓存：缓存要靠一堆
invalidate 调用，漏一处就回到「四个答案」。"
  (when (typep frame 'eikonal)
    (let* ((kind (%focus-target-kind frame))
           (present (or (%focus-target-present-pane frame)
                        (with-noted-errors () (editor-window frame))))
           (transcript (frame-chat-transcript-surface-pane frame))
           (pane (if (eq kind :transcript)
                     transcript
                     present))
           (session (and pane (eikonal.editor.surface:document-surface-session pane)))
           (transcript-session (and transcript
                                    (eikonal.editor.surface:document-surface-session
                                     transcript)))
           (transcript-empty-p
             (or (null transcript-session)
                 (zerop (eikonal.document:document-node-count
                         (base:session-document transcript-session)))))
           (class (ecase kind
                    (:editor 'editor-focus)
                    (:input 'input-focus)
                    (:transcript 'transcript-focus)))
           (target (make-instance class
                                  :frame frame
                                  :pane pane
                                  :present-pane present
                                  :session session
                                  ;; 空对话上只有品牌占位，不画光标。
                                  :caret-pane (if (eq kind :transcript)
                                                  (and (not transcript-empty-p)
                                                       transcript)
                                                  present)
                                  :buffer (cond ((eq kind :input)
                                                 (frame-chat-input-buffer frame))
                                                ((eq kind :editor)
                                                 (with-noted-errors ()
                                                   (buffer-of-pane present)))
                                                (t nil)))))
      ;; FM4 F4.5：manager 的 active path 是策略的第一来源。context 显式声明了
      ;; command-table/owner 时以 path 为准；没有声明（普通 pane/scope）才回落到
      ;; 解析器的 mode/overlay 推导。这样 modal 的 command-table/owner 不再是
      ;; 第二份独立状态。
      ; swallow-ok: 焦点目标查询回落；命令循环继续
      (let* ((manager (ignore-errors (frame-focus-manager frame)))
             (path (and manager
                        ; swallow-ok: 焦点目标查询回落；命令循环继续
                        (ignore-errors (eikonal.focus:focus-manager-path manager))))
             (policies (and path
                            ; swallow-ok: 焦点目标查询回落；命令循环继续
                            (ignore-errors
                              (eikonal.focus:focus-path-policies manager path))))
             (path-table (and policies (getf policies :command-table)))
             (path-owner (and policies (getf policies :owner))))
        (setf (focus-target-overlays target)
              (%focus-target-overlays frame target)
              (%focus-target-command-table target)
              (or path-table (focus-target-command-table target))
              (focus-target-owner target)
              (or path-owner (%focus-target-owner frame target))))
      target)))

(defun %focus-target-sync-editor-point (frame)
  "焦点回到编辑区时，把 buffer point 对齐到当前 surface 的 caret。

多窗格下每个 session 有自己的 view-state caret，buffer point 只有一份；后台窗格
编辑过以后，切回编辑区如果不同步，模式行/搜索读到的 point 还是旧位置。"
  (when (and (fboundp 'eikonal.editor.surface:main-surface-current-pane)
             (fboundp 'eikonal.editor.surface:document-surface-caret))
    (let* ((pane (with-noted-errors ()
                    (eikonal.editor.surface:main-surface-current-pane frame)))
           (session (and pane
                         (with-noted-errors ()
                           (eikonal.editor.surface:document-surface-session pane))))
           (caret (and session
                       (with-noted-errors ()
                         (eikonal.editor.surface:document-surface-caret pane)))))
      (when (and session caret)
        (base::%session-note-caret session caret)))))

(defun (setf focus-target) (kind frame)
  "把焦点切到 KIND（:EDITOR / :INPUT / :TRANSCRIPT），返回 KIND。

DL1 D2：焦点迁移记进 INPUT-TRACE（如果那一层已加载），hover/焦点类 bug 能回看
「什么时候、从谁、到谁」；不记按键内容。

旧代码仍可写 FRAME-CHAT-INPUT-ACTIVE / FRAME-CHAT-TRANSCRIPT-ACTIVE；这两个访问器
（见 GUI.LISP）也落到同一个 FRAME-CHAT-FOCUS 槽。"
  (when (typep frame 'eikonal)
    (let ((before (frame-chat-focus frame)))
      (setf (frame-chat-focus frame)
            (case kind
              ((:editor nil) nil)
              (:input :input)
              (:transcript :transcript)
              (t (error "未知的焦点种类：~s" kind))))
      (when (and (fboundp 'eikonal.editor.surface:note-input-trace-transition)
                 (not (eq before (frame-chat-focus frame))))
        (eikonal.editor.surface:note-input-trace-transition frame :focus
                                     :detail (list :from before
                                                   :to (frame-chat-focus frame)))))
    (when (eq kind :editor)
      (%focus-target-sync-editor-point frame)
      (eikonal.editor.base::remember-editor-focus frame)))
  kind)

;;; ---------------------------------------------------------------------------
;;; 焦点切换的重绘：只画两块窗格 + 模式行
;;; ---------------------------------------------------------------------------
;;;
;;; 焦点切换以前走 `REDISPLAY-FRAME-PANES :FORCE-P T`：长会话里整帧重放要 4 秒，
;;; 而真正变的只有「旧焦点窗格的光标灭掉 / 新焦点窗格的光标亮起」和模式行那两个
;;; info 窗格。这里只重画这三处；布局本身（开/收编辑区）仍由 SET-EDITOR-VISIBLE /
;;; SET-CHAT-VISIBLE 负责，它们有自己的整块重排。
;;;
;;; 2026-12-13：连这三处里的文档窗格也不再整块重画 —— 编辑区整块 106ms、对话转录
;;; 40ms，ESC 开面板后按 M-方向键就是「卡一下光标才动」。文档窗格改走
;;; `DOCUMENT-SURFACE-REPAINT-FOCUS-PANE`（只排光标那一块，整行窗格仍退回整块）。

(defun refresh-focus-panes (frame old-pane new-pane)
  "焦点从 OLD-PANE 换到 NEW-PANE 之后的局部重绘。"
  (when (typep frame 'eikonal)
    (dolist (pane (remove-duplicates
                   (remove nil (list old-pane new-pane))
                   :test #'eq))
      ;; 文档窗格只看光标那一块；别的窗格不归这里管，仍整块重画。
      (unless (document-surface-repaint-focus-pane pane)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
    ;; 模式行/状态行：显示的是「当前缓冲区」，换焦点就该跟着变。
    (dolist (pane (remove nil (list (frame-chat-info frame)
                                    (frame-editor-info frame))))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
  frame)
