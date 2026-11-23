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
(cl:in-package #:eikonal.editor.base)

;; 这些函数在本文件之后加载（GUI-EVENTS / MAIN-SURFACE / BUFFER-SWITCH 等）。这里只声明
;; 签名，运行时才调用；不声明的话编译期会报一堆「undefined function」。
(declaim (ftype (function (t) t) editor-window)
         (ftype (function (t) t) editor-area-visible-p)
         (ftype (function (t) t) main-surface-current-pane)
         (ftype (function (t) t) buffer-of-pane)
         (ftype (function (t) t) document-editor-command-table-override))

(defstruct (focus-target (:constructor %make-focus-target))
  "一次焦点解析的结果，见文件头。

KIND 是逻辑焦点：:EDITOR / :INPUT / :TRANSCRIPT。
PANE 是焦点所在的那块 document surface（对话区没有缓冲区，但仍是 surface）。
PRESENT-PANE 是「字会打到哪里」：T8d 的 PRESENT-WINDOW 从它派生；焦点在对话区时
它仍指向输入框/编辑区（对话区只读，不收字）。
SESSION / BUFFER 来自 PANE；COMMAND-TABLE 已经把帮助/补全覆盖层叠上去。
CARET-PANE 是唯一该画光标的窗格（对话区焦点下就是对话区）。
OVERLAYS 是当前叠在焦点上的覆盖层，最上层在前：:COMPLETION / :HELP。"
  (frame nil :read-only t)
  (kind :editor :read-only t)
  (pane nil :read-only t)
  (present-pane nil :read-only t)
  (session nil :read-only t)
  (command-table nil)
  (caret-pane nil :read-only t)
  (buffer nil :read-only t)
  (overlays '())
  ;; 当前按键/命令的 owner：:EDITOR / :CHAT-INPUT / :CHAT-TRANSCRIPT /
  ;; :TEMPORARY / :HELP / :COMPLETION。KIND 只回答「光标画在哪一类面上」，
  ;; OWNER 回答「Esc/命令表归谁」；两者在临时窗口/帮助/补全时不同。
  (owner :editor))

(defun %focus-target-kind (frame)
  "逻辑焦点。和旧 PRESENT-WINDOW 的 `cond` 同序，但只写这一次。

对话区优先于输入框（两者同时为真时对话区赢）；聊天列收起来时焦点回编辑区 —— 输入框
看不见，字不能打进一块看不见的窗格。编辑区「想显示」但宽度是 0 时（窗口比聊天列还窄）
焦点落回输入框。"
  (cond
    ((not (frame-chat-visible-p frame)) :editor)
    ((and (frame-chat-transcript-active frame)
          (frame-chat-transcript-surface-pane frame))
     :transcript)
    ((and (frame-chat-input frame)
          (or (frame-chat-input-active frame)
              (not (frame-editor-visible-p frame))
              (not (editor-area-visible-p frame))))
     :input)
    (t :editor)))

(defun %focus-target-present-pane (frame)
  "「字会打到哪里」：旧 FRAME:PRESENT-WINDOW 的答案，逐条照搬。

它和 PANE 分开：焦点在对话区时光标在对话区，但字仍打到输入框/编辑区。"
  (cond
    ((not (frame-chat-visible-p frame))
     (editor-window frame))
    ((and (frame-chat-input frame)
          (or (frame-chat-input-active frame)
              (not (frame-editor-visible-p frame))
              ;; 编辑区“想显示”但宽度是 0：不能把字送进看不见的窗格。
              (not (editor-area-visible-p frame))))
     (frame-chat-input frame))
    (t (editor-window frame))))

(defun %focus-target-table (name frame)
  "按名字取命令表；还没建出来时回落到 frame 自己的表（启动早期那一轮）。"
  (or (with-noted-errors ("%focus-target-table:77") (eikonal.clim:find-command-table name))
      (eikonal.clim:frame-command-table frame)))

(defun %focus-target-help-table (frame fallback)
  "帮助页占整窗时它自己的表：主 surface 的 session 模式表，没有就只读 surface 表。"
  (let* ((pane (or (with-noted-errors ("%focus-target-help-table:82") (main-surface-current-pane frame))
                   (with-noted-errors ("%focus-target-help-table:83") (editor-window frame))))
         (session (and pane (document-surface-session pane)))
         (mode (and session (base:session-mode session)))
         (table (and mode
                     (with-noted-errors ("%focus-target-help-table:87")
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

(defun %focus-target-editor-table (frame fallback)
  "编辑区的表：session 编辑上下文 > 命令表覆盖项 > session 模式表 > surface 表。

公式这类“对象内部的临时编辑上下文”由 session 自己声明要哪张表（见
SESSION-COMMAND-TABLE-OVERRIDE）；它比模式表更具体，必须在模式表之前问。"
  (let* ((pane (or (with-noted-errors ("%focus-target-editor-table:96") (main-surface-current-pane frame))
                   (with-noted-errors ("%focus-target-editor-table:97") (editor-window frame))))
         (session (and pane (document-surface-session pane)))
         (mode (and session (base:session-mode session)))
         (mode-table (and mode
                          (with-noted-errors ("%focus-target-editor-table:100")
                            (base:mode-command-table mode))))
         (session-table
           (and session
                (with-noted-errors ("%focus-target-editor-table:session")
                  (let ((override (base:session-command-table-override session)))
                    (and override
                         (eikonal.clim:find-command-table override :errorp nil)))))))
    (or session-table
        (and (%focus-target-document-editor-p frame)
             (with-noted-errors ("%focus-target-editor-table:101")
               (document-editor-command-table-override frame)))
        (and mode-table
             (with-noted-errors ("%focus-target-editor-table:103")
               (eikonal.clim:find-command-table mode-table)))
        (if (and pane (document-surface-editable-p pane))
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

(defun %focus-target-command-table (frame target)
  (let ((overlays (focus-target-overlays target))
        (fallback (eikonal.clim:frame-command-table frame))
        (completion (frame-completion-session frame))
        (overlay-table
          (loop for entry in (frame-chat-overlays frame)
                for table = (getf entry :command-table)
                when table return table)))
    (cond
      ;; 浮层自带命令表时它最优先（例如以后给补全/提问框挂专用表）。
      (overlay-table overlay-table)
      ;; 补全会话活着、而且就在 PRESENT-PANE 上：按键先归 completion-table。它继承
      ;; fundamental-table，所以打字、退格照旧；RET/TAB/C-n/C-p/ESC 被会话命令盖掉。
      ((and (member :completion overlays)
            completion
            (eq (focus-target-present-pane target)
                (base:completion-session-pane completion)))
       (%focus-target-table 'completion-table frame))
      ((member :help overlays)
       (%focus-target-help-table frame fallback))
      ((eq (focus-target-kind target) :transcript)
       (%focus-target-table 'chat-surface-table frame))
      ((eq (focus-target-kind target) :input)
       (%focus-target-table 'chat-input-table frame))
      (t
       (%focus-target-editor-table frame fallback)))))

(defun frame-top-focus-owner (frame)
  "FRAME 模态 owner 栈顶的 KIND；栈空给 NIL。"
  (and (typep frame 'eikonal)
       (getf (first (frame-focus-owners frame)) :kind)))

(defun push-focus-owner (frame kind &key pane)
  "把 KIND 压到 FRAME 的模态 owner 栈顶；同 KIND 先移除旧项。"
  (when (typep frame 'eikonal)
    (setf (frame-focus-owners frame)
          (cons (list :kind kind :pane pane)
                (remove kind (frame-focus-owners frame)
                        :key (lambda (entry) (getf entry :kind))))))
  kind)

(defun pop-focus-owner (frame kind)
  "从 FRAME 的模态 owner 栈里移除 KIND；返回有没有移除。"
  (when (typep frame 'eikonal)
    (let ((before (frame-focus-owners frame)))
      (setf (frame-focus-owners frame)
            (remove kind before :key (lambda (entry) (getf entry :kind))))
      (not (eq before (frame-focus-owners frame))))))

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
            (with-noted-errors ("%focus-target-owner:temporary")
              (%temporary-window-of-frame frame)))
       :temporary)
      ((eq (focus-target-kind target) :transcript) :chat-transcript)
      ((eq (focus-target-kind target) :input) :chat-input)
      (t :editor))))

(defun focus-target (frame)
  "FRAME 现在的焦点对象；非 EIKONAL frame 给 NIL。

每次调用都重算（焦点、布局、覆盖层都可能在两次调用之间变），不缓存：缓存要靠一堆
invalidate 调用，漏一处就回到「四个答案」。"
  (when (typep frame 'eikonal)
    (let* ((kind (%focus-target-kind frame))
           (present (or (%focus-target-present-pane frame)
                        (with-noted-errors ("focus-target:158") (editor-window frame))))
           (transcript (frame-chat-transcript-surface-pane frame))
           (pane (if (eq kind :transcript)
                     transcript
                     present))
           (session (and pane (document-surface-session pane)))
           (target (%make-focus-target
                    :frame frame
                    :kind kind
                    :pane pane
                    :present-pane present
                    :session session
                    :caret-pane (if (eq kind :transcript) transcript present)
                    :buffer (cond ((eq kind :input) (frame-chat-input-buffer frame))
                                  ((eq kind :editor)
                                   (with-noted-errors ("focus-target:173") (buffer-of-pane present)))
                                  (t nil)))))
      (setf (focus-target-command-table target)
            (%focus-target-command-table frame target)
            (focus-target-overlays target)
            (%focus-target-overlays frame target)
            (focus-target-owner target)
            (%focus-target-owner frame target))
      target)))

(defun %focus-target-sync-editor-point (frame)
  "焦点回到编辑区时，把 buffer point 对齐到当前 surface 的 caret。

多窗格下每个 session 有自己的 view-state caret，buffer point 只有一份；后台窗格
编辑过以后，切回编辑区如果不同步，模式行/搜索读到的 point 还是旧位置。"
  (when (and (fboundp 'main-surface-current-pane)
             (fboundp 'document-surface-caret))
    (let* ((pane (with-noted-errors ("%focus-target-sync-editor-point:pane")
                    (main-surface-current-pane frame)))
           (session (and pane
                         (with-noted-errors ("%focus-target-sync-editor-point:session")
                           (document-surface-session pane))))
           (caret (and session
                       (with-noted-errors ("%focus-target-sync-editor-point:caret")
                         (document-surface-caret pane)))))
      (when (and session caret)
        (eikonal.base::%session-note-caret session caret)))))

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
      (when (and (fboundp 'note-input-trace-transition)
                 (not (eq before (frame-chat-focus frame))))
        (note-input-trace-transition frame :focus
                                     :detail (list :from before
                                                   :to (frame-chat-focus frame)))))
    (when (eq kind :editor)
      (%focus-target-sync-editor-point frame)))
  kind)

;;; ---------------------------------------------------------------------------
;;; 焦点切换的重绘：只画两块窗格 + 模式行
;;; ---------------------------------------------------------------------------
;;;
;;; 焦点切换以前走 `REDISPLAY-FRAME-PANES :FORCE-P T`：长会话里整帧重放要 4 秒，
;;; 而真正变的只有「旧焦点窗格的光标灭掉 / 新焦点窗格的光标亮起」和模式行那两个
;;; info 窗格。这里只重画这三处；布局本身（开/收编辑区）仍由 SET-EDITOR-VISIBLE /
;;; SET-CHAT-VISIBLE 负责，它们有自己的整块重排。

(defun refresh-focus-panes (frame old-pane new-pane)
  "焦点从 OLD-PANE 换到 NEW-PANE 之后的局部重绘。"
  (when (typep frame 'eikonal)
    (dolist (pane (remove-duplicates
                   (remove nil (list old-pane new-pane))
                   :test #'eq))
      (with-noted-errors ("refresh-focus-panes:210")
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
    ;; 模式行/状态行：显示的是「当前缓冲区」，换焦点就该跟着变。
    (dolist (pane (remove nil (list (frame-chat-info frame)
                                    (frame-editor-info frame))))
      (with-noted-errors ("refresh-focus-panes:215")
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
  frame)
