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
    ;; UD3 起包系统随 eikonal.api 进入 core 闭包，所以 PACKAGE 总是存在；
    ;; EIKONAL_PACKAGES=0 仍要能关闭启动自动加载（旧行为）。
    (let ((mode (uiop:getenv "EIKONAL_PACKAGES")))
      (when (and startup (fboundp startup)
                 (not (and mode
                           (member (string-downcase mode)
                                   '("0" "no" "off" "false")
                                   :test #'string=))))
        ;; 启动边界：包启动（含自动加载）失败只记一条用户可见的 :package/load，
        ;; 不让编辑器打不开；不再另记 note-error-once，避免同一失败在收件箱里出现两次。
        (handler-case (funcall startup)
          (error (condition)
            (eikonal.base:present-user-error :package/load :detail condition)))))
    t))

(defun eikonal (&key new-process (process-name "Eikonal"))
  ;; 用户初始化文件（~/.eikonal.d/config.lisp，像 .emacs）：在造 frame 之前读，配置才来得及生效。
  ;; 里面可以设凭据、改键表等；出错只报告不挡启动（见 init-file.lisp）。窗口位置也写在这份
  ;; 文件里（见 window-position.lisp）：记下实际读了哪一份，退出时只改那一份里的位置行。
  (let ((init-file (load-init-file)))
    (setf *window-position-file* (or init-file (init-file-pathname))))
  ;; 初始化文件可以自己 (load-theme ...)；EIKONAL_THEME 是启动时的环境入口，放在
  ;; init-file 之后读，环境变量因此能盖过配置文件里的默认主题。
  (load-configured-theme)
  ;; 包系统只在 EIKONAL_PACKAGES=1 等按需场景下存在。它自己决定 selected/all/none，
  ;; 单个包加载失败只 warn，不挡编辑器启动。
  (run-package-startup)
  ;; A manual (non-supervised) restart must consume the old pending request before
  ;; the UI starts; the supervisor does the same when it restarts the worker.
  (when (fboundp 'reconcile-restart-state-at-startup)
    (funcall 'reconcile-restart-state-at-startup))
  ;; 把上次的会话接回来（见 code/chat/store.lisp）。放在这儿的理由：初始化文件已经读完，
  ;; dsh 后端也已经被 run.lisp 加载并登记好了 —— 这时 DEFAULT-CHAT-BACKEND 才是 harness，恢复
  ;; 出来的会话才接得上真后端。文件不在/读不动都当没有，不挡启动。
  (eikonal.chat:chat-store-load)
  ;; 上次退出时窗口在屏幕上的位置与大小（见 window-position.lisp）：位置分两道摆。
  ;; 先交给 frame 的几何槽 `:LEFT` / `:TOP`（以及 `:WIDTH` / `:HEIGHT`），让窗口
  ;; **显示时就靠近**目标；再由窗口位置那一层在窗口显示出来后精确摆一次。只走几何槽会被
  ;; 窗口管理器按标题栏加一道偏移，每重启一次就往下漂一点；只等显示出来再摆则窗口会先从
  ;; 窗口管理器的默认位置跳过去。两道都做，起点近、终点准。大小同时记进布局用的全局量，
  ;; 第一次排版就按它来。没有上次的位置（第一次开、或文件读不回来）就什么都不做，照旧
  ;; 由窗口管理器摆。
  (let* ((position (read-window-position))
         (size (read-window-size)))
    (restore-window-position-at-startup position)
    (restore-window-size-at-startup size)
    (let* ((geometry (append (when position
                               (list :left (first position)
                                     :top (second position)))
                             (when size
                               (list :width (first size)
                                     :height (second size)))))
           (frame (apply #'eikonal.clim:make-application-frame
                         'eikonal geometry)))
      ;; 上次拖出来的聊天列宽：在 ADOPT-FRAME 之前设好（那边会按它 SYNC-PANE-WIDTHS），
      ;; 否则第一帧先按默认 392 排、之后再跳一下。
      ;; TX1.3：frame 的编辑入口绑定到创建它的线程。
      (note-editor-thread)
      ;; TERM handler + the one-shot post-restart continuation record.  The
      ;; lifecycle file loads after this one (editor/finish), so resolve it at
      ;; runtime rather than compile time.
      (when (fboundp 'install-restart-lifecycle)
        (funcall 'install-restart-lifecycle frame))
      (let ((width (read-chat-column-width)))
        (when width
          (setf (frame-chat-column-width frame) width)))
      ;; `eikonal FILE`：像 `emacs a.md` 一样打开文件，编辑面板与聊天列默认都显示
      ;; （用户 2026-12-25：这种打开方式默认把聊天面板打开）。
      (when (uiop:getenv "EIKONAL_OPEN_FILE")
        ;; 启动早于窗格树/布局：只设可见性标志，不做 RELAYOUT-FRAME。
        (eikonal.editor.surface:set-editor-visible-flag frame t)
        (eikonal.editor.surface:set-chat-visible-flag frame t))
      ;; 让模型能读到/改**没落盘**的缓冲区。多窗口时按会话找 frame，全局那只作回落。
      (let ((bridge (editor-bridge-for-frame frame)))
        (setf eikonal.chat:*editor-bridge* bridge)
        (%chat-call "NOTE-EDITOR-BRIDGE" frame bridge)
        (%chat-call "INSTALL-EDITOR-BRIDGE-SELECTOR"))
      ;; DL1 D0：socket 线程读不到 `*application-frame*`（那只在命令循环里绑），
      ;; 所以造好 frame 就登记；退出时在 unwind-protect 里注销。
      (when (fboundp 'eikonal.editor.platform:register-eval-frame)
        (eikonal.editor.platform:register-eval-frame frame))
      ;; RP1 A5：本地 eval socket **代码**默认关；run.sh 自 2026-11-21 起默认
      ;; 设 EIKONAL_REPL_SOCKET=1（自开发回路；--no-dev / EIKONAL_DEV=0 关）。
      (when (fboundp 'eikonal.editor.platform:maybe-start-eval-socket)
        (eikonal.editor.platform:maybe-start-eval-socket))
      (flet ((run ()
               ;; 退出前给聊天后端一次整体收尾的机会（dsh 在这里拆掉它装过的树、删掉临时
               ;; 文件）；放 UNWIND-PROTECT 里，窗口异常关掉也不会漏。核心只依赖
               ;; EIKONAL.CHAT 的协议，具体后端注册在那边。窗口位置也在这时兜底写一次：
               ;; 拖动时按秒节流，最后一下可能还没落盘（见 FLUSH-WINDOW-POSITION）。
               (unwind-protect (eikonal.clim:run-frame-top-level frame)
                 (when (fboundp 'eikonal.editor.platform:unregister-eval-frame)
                   (eikonal.editor.platform:unregister-eval-frame frame))
                 (flush-window-position)
                 (flush-page-positions frame)
                 (when (fboundp 'eikonal.editor.platform:stop-eval-socket)
                   (eikonal.editor.platform:stop-eval-socket))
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
  ;;
  ;; 但浮层（M-x 候选框）不在布局里：REDISPLAY-FRAME-PANES 走 MAP-OVER-SHEETS，
  ;; 浮层是 rack 的第一个孩子，先被重画，后面画上去的聊天输入框就把它盖住了 ——
  ;; 用户看到的就是「候选框停在输入框后面」。所以整轮重画**结束后**再把浮层落一遍笔。
  (redisplay-frame-overlays frame)
  ;; 第一次整窗重画后布局/窗格已经就绪；`eikonal FILE` 在这里打开一次。
  (when (fboundp 'open-startup-file)
    (open-startup-file frame))
  frame)

(defmethod eikonal.clim:redisplay-frame-pane :around ((frame eikonal) pane
                                                       &rest args &key &allow-other-keys)
  "**不重画已经离开布局的窗格**：`SHEET-GRAFTED-P` 为假时 `TEXT-METRICS` 会直接
报「Sheet ... is not grafted」，一条命令就崩在重画里。聊天列被收起来（`SET-CHAT-VISIBLE
NIL` 把整列从窗格树上摘掉）之后，任何「刷新输入框/对话区/状态行」的路径都会撞上它 ——
比如收起聊天列时切会话（`SHOW-CHAT-SESSION` → `CHAT-INPUT-INVALIDATE`），或者清单这种
占满整页、聊天列一直收着的视图（用户 2026-11-16 报）。
重画一块看不见的窗格本来也没有意义：等它接回布局时自然会画。

这里同时是**重画的 L2 错误边界**（2026-12-01）：一个窗格画不出来，不能让整帧/
事件循环陪葬。失败按位置记一次（`NOTE-ERROR-ONCE`），strict 下重抛；默认返回 NIL
只跳过这个窗格。内层 paint/layout 因此不需要再各自 `WITH-NOTED-ERRORS` 吞错；
已有的包装逐步删（人工只减不增），错误先到这里，再由这里决定降级。"
  (cond
    ((and pane (not (eikonal.clim:sheet-grafted-p pane))) nil)
    (t (handler-case (apply #'call-next-method frame pane args)
         (error (condition)
           (eikonal.conditions:note-error-once
            (format nil "重画窗格 ~a" (if pane (type-of pane) "frame"))
            condition)
           (when (eikonal.conditions:strict-mode-p)
             (error condition))
           nil)))))

;;; Document surfaces own their output history: DOCUMENT-SURFACE-REDRAW tears it
;;; down, records one page, wraps it and replays it.  Letting CLIM's
;;; REDISPLAY-FRAME-PANE call DOCUMENT-SURFACE-DISPLAY directly clears the
;;; history behind that protocol's back: the wrapper slot keeps pointing at a
;;; detached record, CONTENT-RECORD-KEY still matches, and the next local
;;; repaint / retained replay erases or scrolls the wrong coordinates (the
;;; 2026-12-11 blank and ghost reports).  Route every CLIM redisplay of a
;;; document surface through the app-owned redraw instead.
(defmethod eikonal.clim:redisplay-frame-pane :around
    ((frame eikonal) (pane eikonal.editor.surface:document-surface-pane)
     &key force-p)
  (cond
    ((not (eikonal.clim:sheet-grafted-p pane)) nil)
    (t
     (let ((needed (eikonal.clim:pane-needs-redisplay pane)))
       (when (or force-p needed)
         ;; FORCE-P means "the frame changed underneath the cached page" (theme,
         ;; relayout, rotate).  Invalidate the content key so a re-enabled page
         ;; cache cannot replay a page recorded with the old metrics/colors.
         (when force-p
           (setf (eikonal.editor.surface::document-surface-content-record-p pane) nil
                 (eikonal.editor.surface::document-surface-content-record-key pane) :none))
         (handler-case
             (progn
               (eikonal.editor.surface:document-surface-refresh pane)
               ;; The generic :after method paints the logical overlay stack.
               ;; We bypass it by not calling CALL-NEXT-METHOD, so do that here.
               (unless (or *redisplaying-overlays* (overlay-pane-p frame pane))
                 (redisplay-frame-overlays frame))
               ;; Only clear the flag after a complete pass; a failed redraw must
               ;; stay pending so the next redisplay retries it.
               (setf (eikonal.clim:pane-needs-redisplay pane) nil))
           (error (condition)
             (eikonal.conditions:note-error-once
              (format nil "重画窗格 ~a" (type-of pane))
              condition)
             (when (eikonal.conditions:strict-mode-p)
               (error condition))
             nil)))))))

(defmethod eikonal.clim:redisplay-frame-pane :after ((frame eikonal) pane
                                                      &key force-p)
  (declare (ignore force-p))
  ;; 浮层没有自己的 mirror（见 OVERLAY-LAYER.LISP）：谁重画都会盖掉它，所以任何窗格
  ;; 重画之后都把浮层再落一遍笔。正在重画浮层时跳过，避免自递归。
  (unless (or *redisplaying-overlays* (overlay-pane-p frame pane))
    (redisplay-frame-overlays frame)))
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

(defvar *eikonal-command-repeat-expansion-p* nil
  "True while one coalesced key-repeat event is expanding into commands.")

(defun %eikonal-command-repeat-count ()
  "The key-repeat count of the gesture that invoked the current command."
  (let ((gesture eikonal.clim.esa.command-processor:*current-gesture*))
    (if (typep gesture 'eikonal.clim:key-press-event)
        (max 1 (or (eikonal.clim:key-press-event-repeat-count gesture) 1))
        1)))

(defmethod eikonal.clim:execute-frame-command :around ((frame eikonal) command)
  (let ((repeat-count (%eikonal-command-repeat-count)))
    (if (and (not *eikonal-command-repeat-expansion-p*)
             (> repeat-count 1))
        (let ((*eikonal-command-repeat-expansion-p* t)
              (result nil))
          (dotimes (index repeat-count result)
            (declare (ignore index))
            (setf result (eikonal.clim:execute-frame-command frame command))))
  ;; 命令边界就是 document 事务/撤销的分组边界（见 documentation/document-contract.md）：
  ;; 命令期间记，结束时封口。连续打字的普通字符不封口 —— 于是打一个词再 C-_ 撤的是
  ;; 整个词。命令报错也要封口（UNWIND-PROTECT）：报错前已经改掉的那部分照样得是一条
  ;; 能撤销的历史。
  ;;
  ;; 同一条边界也产出 COMMAND-OUTCOME（Cut 2）：键盘/脚本没有外部绑定就存进 frame
  ;; 槽，`EXECUTE-COMMAND` 绑了 `*COMMAND-OUTCOME*` 就往它里面填。撤销分组、事务、
  ;; after-command-hook 因此仍然只有一套。
  (let* ((external (and (eq *command-outcome-command* (first command))
                        *command-outcome*))
         (outcome (or external
                      (make-command-outcome
                       :command (first command) :args (rest command)))))
    (let (;; 模式生命周期（MODE-ENTER/LEAVE、状态创建）出错时报到迷你缓冲，别只落在
          ;; stderr —— 见 BASE:*MODE-ERROR-REPORTER*。
          (base:*mode-error-reporter*
            (lambda (control &rest arguments)
              (apply #'display-message control arguments)))
          ;; LD1.5：人侧 live restart；默认 NIL，M-x
          ;; eikonal.editor.platform:lisp-command-restart-toggle 打开。execute-command 自己绑的 chooser
          ;; 优先（agent 明确选了 recovery）。
          (*command-restart-chooser*
            (or *command-restart-chooser*
                (and *command-restart-prompt-p* :prompt))))
      ;; 读桥观测要能回答“超时时 frame 线程正在跑哪条命令”。:AROUND
      ;; 覆盖所有键盘/脚本/agent 命令，所以放在命令边界的最外层；嵌套的
      ;; 执行（retry/repeat）恢复前一个值，不把内层名字漏到外层。
      (let ((previous-command (frame-current-command frame))
            (previous-command-start (frame-current-command-started frame)))
        (setf (frame-current-command frame) (first command)
              (frame-current-command-started frame)
              (float (/ (get-internal-real-time)
                        internal-time-units-per-second)))
        (unwind-protect
           (let ((value
                   (handler-case
                       (handler-bind ((error (lambda (condition)
                                               (record-command-failure outcome condition)
                                               (maybe-recover-command outcome))))
                         (let ((command-value nil))
                           ;; 命令里的 document 编辑并进一个事务（一次通知、一个 document
                           ;; 撤销条目）；出错不回滚，交给 document 的 undo（与旧行为一致）。
                           (labels ((run-command ()
                                      (setf command-value (call-next-method))))
                             (let* ((buffer (with-noted-errors () (current-buffer)))
                                    ;; 文档页（.eikon/.md）的 document 不是 BUFFER，
                                    ;; CURRENT-BUFFER 返回 NIL。命令循环同样要给它开事务：
                                    ;; 公式键入/结构编辑只走 NOTE-DOCUMENT-OBJECT-EDIT，
                                    ;; 没有打开的事务就记不进撤销栈，Undo 毫无反应
                                    ;; （用户 2026-12-25：数学公式的操作按 undo 没有响应）。
                                    (document
                                      (or buffer
                                          (let ((session (with-noted-errors ()
                                                           (eikonal.editor.surface:current-document-session))))
                                            (and session
                                                 (with-noted-errors ()
                                                   (base:session-document session)))))))
                               (cond
                                 ((null document) (run-command))
                                 ;; 撤销/重做自己重放编辑，不能再包事务（否则反向编辑会被记进
                                 ;; 新事务）。COM-EDITOR-APPLY-EDIT 同理：它自己按**目标文档**
                                 ;; 开 `:commit-on-error nil` 的事务（非当前缓冲区也有撤销条目，
                                 ;; 失败整批回滚）；外面再套当前缓冲区的事务就错了。
                                 ;; COM-EDITOR-BRIDGE-READ 是帧交接的通用入口：读不写文档，而
                                 ;; 它跑的 thunk 里可能调 COM-EDITOR-APPLY-EDIT（编辑也会自己开
                                 ;; 事务），所以同样不能预先套当前缓冲区的事务。
                                 ((member (first command)
                                          '(undo redo com-undo com-redo
                                            eikonal.editor.surface:com-document-editor-undo
                                            eikonal.editor.surface:com-document-editor-redo
                                            ;; M-y 先撤销上一次 yank 的事务再插入下一条；包着
                                            ;; 事务时 DOCUMENT-UNDO 会拒绝（见 DOCUMENT-YANK-POP）。
                                            eikonal.editor.surface::com-document-editor-yank-pop
                                            eikonal.editor.platform:com-editor-apply-edit eikonal.editor.platform:com-editor-bridge-read)
                                          :test #'eq)
                                  (run-command))
                                 (t
                                  (let ((base:*document-command-context-p* t))
                                    (doc:call-with-document-command-transaction
                                     document #'run-command
                                     ;; Owner 必须在这里就写上：公式键入只记
                                     ;; object-edit，不走 SESSION-EDIT，没人给事务盖章，
                                     ;; 结果 top transaction 的 owner 是 NIL，C-_ 的
                                     ;; SESSION-UNDO 会拒绝（用户 2026-11-24：
                                     ;; “不能在打开的 document 事务进行”）。
                                     :owner (with-noted-errors ()
                                              (eikonal.editor.surface:current-document-session))
                                     :amalgamate (undo-amalgamating-command-p command)
                                     :commit-on-error t))))))
                           command-value))
                     (error (condition)
                       ;; 后端自己的错误（text-document）和编辑协议/编辑器错误
                       ;; 都报给迷你缓冲；
                       ;; 别的错误继续往上抛。应用层不写 (or 具体后端错误 ...)：
                       ;; 后端错误由 EDIT:BUFFER-ERROR-P 判断。
                       (if (or (edit:buffer-error-p condition)
                               (typep condition
                                      'eikonal.text.editing:editing-condition)
                               (typep condition 'base:eikonal.error))
                           (display-message "~a" condition)
                           (error condition))))))
            (when (eq (command-outcome-status outcome) :ok)
              (setf (command-outcome-value outcome) value))
            value)
          (setf (frame-current-command frame) previous-command
                (frame-current-command-started frame) previous-command-start)
        ;; 每条命令之后给扩展一个观察点；钩子出错不能把命令循环带崩。
        (let ((name (first command)))
          ;; kill ring 的「连续 kill 才接上」靠这一条：命令执行时读到的
          ;; *LAST-COMMAND* 还是上一条，执行完才换成这一条（见 KILL-RING.LISP）。
          (setf base:*last-command* name)
          ;; C-M-w（APPEND-NEXT-KILL）只对紧接着的**下一条**命令有效；那条命令不是
          ;; kill 就把旗子放掉。COM-APPEND-NEXT-KILL 自己刚立起旗子，不能在这里清。
          (unless (or (kill-command-p name)
                      (eq name 'com-append-next-kill))
            (setf base:*kill-ring-append-next* nil))
          (with-noted-errors ()
            (base:run-hook base:after-command-hook name frame)))
        ;; 键盘/脚本没有外部结果对象：把这条命令的结果留在 frame 上，供自省/审计读。
        ;; 帧交接命令（agent 的 COM-EDITOR-BRIDGE-READ）跳过，别把里面那条盖掉。
        (unless (or external
                    (member (first command) +command-handoff-command-names+
                            :test #'eq))
          (setf (frame-last-command-outcome frame) outcome)))))))))

(defmethod eikonal.clim.esa.frame:find-applicable-command-table ((frame eikonal))
  ;; 按键查哪张表：**唯一答案是 FOCUS-TARGET 的 COMMAND-TABLE**（见 FOCUS-TARGET.LISP）。
  ;; 以前这里是一条 7 分支的 `cond`，把帮助、补全、对话区、输入框、主 surface 各判一遍，
  ;; 其中帮助的第二条分支还永远不可达；现在补全/帮助作为**覆盖层**叠在焦点对象上算一次，
  ;; 其余分支由 (eikonal.editor.surface:focus-target frame) 的 kind 决定。
  ;;
  ;; 这条方法**每轮命令循环都会被调一次**（esclados 顶层把
  ;; `(command-table eikonal.clim.esa.frame:applicable-command-table)` 写在循环体里）；表在 CHAT 等文件里
  ;; 按名字找，找不到回落 frame 自己的表 —— 启动早期那一轮不能因为表还没建就报错。
  (or (eikonal.editor.surface:focus-target-command-table (eikonal.editor.surface:focus-target frame))
      (eikonal.clim:frame-command-table frame)))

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
;;;
;;; **块也一样**（表格 / 代码卡 / 引用）：节点的 presentation 是按**每一段盒**记的，
;;; 表格行挨得紧，默认高亮在指针下描的那一圈看着就是「上一行亮了」
;;; （用户 2026-11-19：「鼠标指到 notes.md 那一行，起一个黑框的是 *scratch* 那一行」）。
;;; 指针扫过表格/正文本来就不需要视觉反馈；右键、块命令走 presentation/translator。
;;; 仍按记录指认，不受影响。行内对象用的是别的类型（`INLINE-OBJECT-PRESENTATION-TYPE`），
;;; 不在这条抑制里，悬停高亮照旧。
(defun %presentation-highlight-suppressed-p (type)
  "TYPE 的悬停高亮要不要吃掉：文本区空白与所有节点 handle 类型。"
  (or (eikonal.clim:presentation-subtypep type 'eikonal.clim:blank-area)
      (eikonal.clim:presentation-subtypep
       type 'eikonal.presentation.types:document-node)))

(defmethod eikonal.clim:highlight-output-record :around
    ((record eikonal.clim:standard-presentation) stream state)
  (if (%presentation-highlight-suppressed-p
       (eikonal.clim:presentation-type record))
      nil
      (call-next-method)))
