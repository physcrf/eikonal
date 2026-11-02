;;; 启动、命令执行、重画与命令表/高亮。
;;; frame 协议见 GUI-FRAME.LISP。
(cl:in-package #:eikonal.editor.base)

(defun run-package-startup ()
  "跑包系统的启动钩子（`PACKAGE-STARTUP`）；没有包系统就什么都不做，返回 T。

FIND-SYMBOL 的第二个参数是**包指示符**：包不存在时它会直接报 PACKAGE-DOES-NOT-EXIST，
而不是答 NIL。核心编辑器本来就不加载包系统（见 DEV/CHECK-STRUCTURE.LISP），所以先
FIND-PACKAGE 兜住 —— 否则启动第一下就崩（用户 2026-10-26 报
「The name "EIKONAL.PACKAGE" does not designate any package」）。"
  (let* ((package (find-package "EIKONAL.PACKAGE"))
         (startup (and package (find-symbol "PACKAGE-STARTUP" package))))
    (when (and startup (fboundp startup))
      (handler-case (funcall startup)
        (error (condition)
          (warn "包启动初始化失败：~a" condition))))
    t))

(defun eikonal (&key new-process (process-name "Eikonal"))
  ;; 用户初始化文件（~/.eikonal.d/config.lisp，像 .emacs）：在造 frame 之前读，配置才来得及生效。
  ;; 里面可以设凭据、改键表等；出错只报告不挡启动（见 init-file.lisp）。
  (load-init-file)
  ;; 初始化文件可以自己 (load-theme ...)；EIKONAL_THEME 是启动时的环境入口，放在
  ;; init-file 之后读，环境变量因此能盖过配置文件里的默认主题。
  (load-configured-theme)
  ;; 包系统只在 EIKONAL_PACKAGES=1 等按需场景下存在。它自己决定 selected/all/none，
  ;; 单个包加载失败只 warn，不挡编辑器启动。
  (run-package-startup)
  ;; 把上次的会话接回来（见 code/chat/store.lisp）。放在这儿的理由：初始化文件已经读完，
  ;; dsh 后端也已经被 run.lisp 加载并登记好了 —— 这时 DEFAULT-CHAT-BACKEND 才是 harness，恢复
  ;; 出来的会话才接得上真后端。文件不在/读不动都当没有，不挡启动。
  (eikonal.chat:chat-store-load)
  ;; 日常保存按会话分文件；旧版单文件只在退出时镜像一次（见 CHAT:SHUTDOWN-CHAT）。
  (setf eikonal.chat::*chat-store-write-legacy-p* nil)
  ;; 上次退出时窗口在屏幕上的位置（见 window-position.lisp）：分两道摆。先交给 frame 的
  ;; 几何槽 `:LEFT` / `:TOP`，让窗口**显示时就靠近**目标位置；再由窗口位置那一层在窗口
  ;; 显示出来后精确摆一次。只走几何槽会被窗口管理器按标题栏加一道偏移，每重启一次就往下漂
  ;; 一点；只等显示出来再摆则窗口会先从窗口管理器的默认位置跳过去。两道都做，起点近、
  ;; 终点准。没有上次的位置（第一次开、或文件读不回来）就什么都不做，照旧由窗口管理器摆。
  (let ((position (read-window-position)))
    (restore-window-position-at-startup position)
    (let ((frame (if position
                     (eikonal.clim:make-application-frame 'eikonal
                                                          :left (first position)
                                                          :top (second position))
                     (eikonal.clim:make-application-frame 'eikonal))))
      ;; 让模型能读到/改**没落盘**的缓冲区。多窗口时按会话找 frame，全局那只作回落。
      (let ((bridge (editor-bridge-for-frame frame)))
        (setf eikonal.chat:*editor-bridge* bridge)
        (note-editor-bridge frame bridge)
        (install-editor-bridge-selector))
      (flet ((run ()
               ;; 退出前给聊天后端一次整体收尾的机会（dsh 在这里拆掉它装过的树、删掉临时
               ;; 文件）；放 UNWIND-PROTECT 里，窗口异常关掉也不会漏。核心只依赖
               ;; EIKONAL.CHAT 的协议，具体后端注册在那边。窗口位置也在这时兜底写一次：
               ;; 拖动时按秒节流，最后一下可能还没落盘（见 FLUSH-WINDOW-POSITION）。
               (unwind-protect (eikonal.clim:run-frame-top-level frame)
                 (flush-window-position)
                 (eikonal.chat:shutdown-chat))))
        (if new-process
            (eikonal.clim.sys:make-process #'run :name process-name)
            (run))))))

(defmethod eikonal.clim:frame-standard-input ((frame eikonal))
  (eikonal.clim:find-pane-named frame 'minibuffer))

(defmethod eikonal.clim:redisplay-frame-panes :after ((frame eikonal) &key force-p)
  (declare (ignore force-p))
  ;; T8d-3：主窗格与聊天输入框都是 document surface，显示由
  ;; DOCUMENT-SURFACE-DISPLAY 自己完成；这里不再有旧分析器要同步。
  frame)
  ;; 缓冲区面板的 UPDATE-VIEW 不放在这里：它是整块长文本，每次按键/光标移动都
  ;; 重新分析会把编辑区拖卡。只在聊天内容真的变了时由 CHAT-COMMANDS 显式调用
  ;; REFRESH-CHAT-BUFFER-PANE。

(defmethod eikonal.clim:redisplay-frame-panes :around ((frame eikonal) &key force-p)
  (declare (ignore force-p))
  ;; 重画期间不记撤销：这里跑的是分析器与扩展（重新着色、重算布局），改的是**派生**
  ;; 状态，不是用户的编辑。富文本扩展就会在这条路上重新铺装饰（见 RICH-TEXT.LISP），
  ;; 记进历史的话，一次 C-_ 会撤出一堆用户根本没做过的「编辑」。
  (base:with-undo-suppressed
    (call-next-method)))

(defmethod eikonal.clim:execute-frame-command :around ((frame eikonal) command)
  ;; 命令边界就是 document 事务/撤销的分组边界（见 CODE/BASE/DOCUMENT-EDITS.LISP
  ;; 与 documentation/document-contract.md）：命令期间记，结束时封口。连续打字的普通
  ;; 字符不封口 —— 于是打一个词再 C-_ 撤的是整个词。命令报错也要封口
  ;; （UNWIND-PROTECT）：报错前已经改掉的那部分照样得是一条能撤销的历史。
  (let ((base:*undo-recording*      t)
        ;; 模式生命周期（MODE-ENTER/LEAVE、状态创建）出错时报到迷你缓冲，别只落在
        ;; stderr —— 见 BASE:*MODE-ERROR-REPORTER*。
        (base:*mode-error-reporter*
          (lambda (control &rest arguments)
            (apply #'mini:display-message control arguments))))
    (unless (undo-amalgamating-command-p command)
      ;; 打字攒着那一组要在命令**执行之前**封口：不然这条命令自己的编辑会先并进
      ;; 「上一段打字」，再在末尾连它一起封成一组 —— 实测「打 ab、回车、再打 cd」，
      ;; 第二次 C-_ 会把 ab 也撤掉。
      (let ((buffer (ignore-errors (current-buffer))))
        (when buffer (base:seal-undo-group buffer))))
    (unwind-protect
         (handler-case
             (progn
               ;; 命令里的 document 编辑并进一个事务（一次通知、一个 document 撤销
               ;; 条目）；出错不回滚，交给 Cluffer 的 undo（与旧行为一致）。
               (labels ((run-command () (call-next-method)))
                 (let ((buffer (ignore-errors (current-buffer))))
                   (cond
                     ((null buffer) (run-command))
                     ;; 撤销/重做自己重放编辑，不能再包事务（否则反向编辑会被记进
                     ;; 新事务）。COM-EDITOR-APPLY-EDIT 同理：它自己按**目标文档**
                     ;; 开 `:commit-on-error nil` 的事务（非当前缓冲区也有撤销条目，
                     ;; 失败整批回滚）；外面再套当前缓冲区的事务就错了。
                     ;; COM-EDITOR-BRIDGE-READ 是帧交接的通用入口：读不写文档，而
                     ;; 它跑的 thunk 里可能调 COM-EDITOR-APPLY-EDIT（编辑也会自己开
                     ;; 事务），所以同样不能预先套当前缓冲区的事务。
                     ((member (first command)
                              '(undo redo com-undo com-redo
                                com-editor-apply-edit com-editor-bridge-read)
                              :test #'eq)
                      (run-command))
                     (t
                      (let ((base:*document-command-context-p* t))
                        (eikonal.document:call-with-document-command-transaction
                         buffer #'run-command
                         :amalgamate (undo-amalgamating-command-p command)
                         :commit-on-error t))))))
               ;; 这里大概是错的：可能所有窗口都该照顾到，不只是当前那个。
               ;; CURRENT-WINDOW 在布局早期、或者窗格树正在重排时可能是 NIL（同文件别处也为它
               ;; 设过防），而 MOVE-VIEWPORT-TO-CURSOR 对 NIL 没有方法 —— 那个错误不在下面
               ;; handler-case 捕获的类型里，会逃出命令循环把窗口冻住。
               (let ((pane (frame:current-window)))
                 (when pane (move-viewport-to-cursor pane))))
           ((or eikonal.cluffer:cluffer-error
                eikonal.text.editing:editing-condition
                base:eikonal.error)
                (condition)
             (mini:display-message "~a" condition)))
      ;; 每条命令之后给扩展一个观察点；钩子出错不能把命令循环带崩。
      (let ((name (first command)))
        ;; kill ring 的「连续 kill 才接上」靠这一条：命令执行时读到的
        ;; *LAST-COMMAND* 还是上一条，执行完才换成这一条（见 KILL-RING.LISP）。
        (setf base:*last-command* name)
        ;; C-M-w（APPEND-NEXT-KILL）只对紧接着的**下一条**命令有效；那条命令不是
        ;; kill 就把旗子放掉。COM-APPEND-NEXT-KILL 自己刚立起旗子，不能在这里清。
        (unless (or (eikonal.editor.base::kill-command-p name)
                    (eq name 'eikonal.editor.base::com-append-next-kill))
          (setf base:*kill-ring-append-next* nil))
        (ignore-errors
          (base:run-hook base:after-command-hook name frame))))))

(defmethod frame:find-applicable-command-table ((frame eikonal))
  ;; 按键查哪张表，由**当前窗格的 session/模式与焦点**决定（T8d 之后没有视图层）：
  ;; 主编辑区按 session 的 mode command-table 查，聊天输入框那块 session 带
  ;; CHAT-INPUT-MODE。于是「人待在聊天输入框里就查聊天那张表」不用在这里判 ——
  ;; 当前窗格换到输入框时 PRESENT-WINDOW 自然换了答案（见 PRESENT-WINDOW）。
  ;; 这条方法**每轮命令循环都会被调一次**（esclados 顶层把
  ;; `(command-table frame:applicable-command-table)` 写在循环体里）。
  ;;
  ;; **输出面板是例外**：它不接管 PRESENT-WINDOW（那里仍指向输入框/编辑区，
  ;; frame:present-buffer 与光标可见性照旧），所以焦点在面板上时
  ;; 直接查它自己的那张表。表在 CHAT.LISP 里定义（比本文件后加载），因此按名字找，
  ;; 找不到就落回原来的答案 —— 启动早期那一轮不能因为表还没建就报错。
  (let ((session (frame-completion-session frame)))
    (cond
      ;; 补全会话活着：按键先归 completion-table。它继承 fundamental-table，所以打字、
      ;; 退格照旧；RET/TAB/C-n/C-p/ESC 被会话命令盖掉。
      ((and session
            (eq (frame:present-window frame)
                (base:completion-session-pane session)))
       (or (ignore-errors (eikonal.clim:find-command-table 'completion-table))
           (eikonal.clim:frame-command-table frame)))
      ;; 帮助占满窗口时，按键必须回到帮助页自己的表；surface 激活标记是常驻的
      ;; （它表示主聊天面板用 surface，不表示焦点现在在聊天上）。
      ((frame-help-full-window-p frame)
       ;; 帮助页现在显示在主 surface 里（没有视图）：按 session 的模式取表 —— 这一条
       ;; **必须返回非 NIL**，否则 cond 会在这一支返回 NIL，整张表没了（q 就完全没人处理）。
       (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
              (session (and pane (eikonal.editor.base:document-surface-session pane)))
              (mode (and session (eikonal.base:session-mode session))))
         (or (and mode (eikonal.base:mode-command-table mode))
             (eikonal.clim:find-command-table
              'eikonal.editor.base::document-surface-table))))
      ;; 帮助整幅时**帮助页优先于聊天输入框**：q / RET / 链接绑在 help-mode 的表上，
      ;; 焦点还记在输入框时（help 保留了原焦点）不能让输入框把 q 当普通输入吃掉。
      ((and (frame-help-full-window-p frame)
            (eikonal.editor.base::main-surface-current-pane frame)
            (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
                   (session (eikonal.editor.base:document-surface-session pane))
                   (mode (and session (eikonal.base:session-mode session))))
              (and mode (eikonal.base:mode-command-table mode))))
       (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
              (session (eikonal.editor.base:document-surface-session pane))
              (mode (eikonal.base:session-mode session)))
         (eikonal.base:mode-command-table mode)))
      ((and (frame-chat-transcript-surface-active-p frame)
            (frame-chat-transcript-active frame))
       (or (ignore-errors
            (eikonal.clim:find-command-table 'chat-surface-table))
           (eikonal.clim:frame-command-table frame)))
      ;; 字交给聊天输入框（T8b-2c：它是 document surface）：按键查输入框自己的表。
      ((and (frame-chat-input frame)
            (or (frame-chat-input-active frame)
                (eq (frame:present-window frame) (frame-chat-input frame))))
       (or (ignore-errors
             (eikonal.clim:find-command-table 'chat-input-table))
           (eikonal.clim:frame-command-table frame)))
      ;; 主窗格已经是 document surface（T8b-2a）：按键表按**这块窗格的 session** 选，
      ;; 不再去问它背后那块早已不在 scroller 里的 text-pane 的视图。
      ((and (eikonal.editor.base::main-surface-current-pane frame)
            (eikonal.editor.base:document-surface-session
             (eikonal.editor.base::main-surface-current-pane frame)))
       ;; surface 的 session 也有**模式**：帮助页要查 help-mode 那张表（q/链接/RET），
       ;; 不能一律用可编辑表，否则 q 会被当成普通输入。
       (or (ignore-errors
             (eikonal.editor.base::document-editor-command-table-override frame))
           (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
                  (session (eikonal.editor.base:document-surface-session pane))
                  (mode (and session (eikonal.base:session-mode session))))
             (or (and mode (eikonal.base:mode-command-table mode))
                 (if (eikonal.editor.base:document-surface-editable-p pane)
                     (eikonal.clim:find-command-table
                      'eikonal.editor.base::main-document-surface-table)
                     (eikonal.clim:find-command-table
                      'eikonal.editor.base::document-surface-table))))))
      ((frame-chat-transcript-active frame)
       ;; 焦点在输出面板上、但没有 surface（理论上不再发生）：用 frame 自己的表。
       (eikonal.clim:frame-command-table frame))
      (t
       ;; 兜底：surface 没有 eikonal 视图，用 frame 自己的表。
       (eikonal.clim:frame-command-table frame)))))

;;; 文本窗格四周那圈 1 像素黑框，是 CLIM 的 presentation 高亮，不是重画留下的。
;;;
;;; 指针在窗格上时，CLIM 会挑出指针下最内层的 presentation 并高亮它。文本区没有被
;;; PRESENT 过的东西，挑中的就是它给「没有 presentation 的地方」准备的那个
;;; BLANK-AREA，它的区域正是整块可视文本区。CLIM 的 SET-HIGHLIGHTED-PRESENTATION
;;; 直接调 HIGHLIGHT-OUTPUT-RECORD（不走按 presentation 类型分派的
;;; HIGHLIGHT-PRESENTATION），于是 BLANK-AREA 自己那个「什么都不画」的方法
;;; （见 STANDARD-PRESENTATIONS.LISP 的 DEFINE-PRESENTATION-METHOD HIGHLIGHT-PRESENTATION）
;;; 被绕过了，落到默认实现上：在记录的形状上描一圈前景色 —— 就是那圈黑框。
;;;
;;; 编辑器不需要这种提示，而且在文本区里它永远只是 BLANK-AREA（行内对象的高亮
;;; 另有 presentation 类型，不在这里被挡掉）。所以只把 BLANK-AREA 的高亮吃掉。
(defmethod eikonal.clim:highlight-output-record :around
    ((record eikonal.clim:standard-presentation) stream state)
  (if (eikonal.clim:presentation-subtypep
       (eikonal.clim:presentation-type record)
       'eikonal.clim:blank-area)
      nil
      (call-next-method)))
