;;; 主窗格几何与启动 session。
;;;
;;; CLIPPING-SLOT-PANE 已收进 EIKONAL.CLIM（CG1.6，见 panes/composition.lisp），
;;; 本文件不再定义 pane 类，只留 frame 的启动/布局辅助。
(cl:in-package #:eikonal.editor.base)

;; PAGE-POSITION.LISP（files 系统，较晚加载）在启动 session 造好后恢复上次位置。
(declaim (ftype (function (t &key (:path t)) t) restore-session-page-position))

;;; ---------------------------------------------------------------------------
;;; 通用的外层“视口槽”
;;; ---------------------------------------------------------------------------
;;;
;;; `EIKONAL.CLIM:CLIPPING-SLOT-PANE`（CG1.6）：槽可以为 0 宽，child 保持自然
;;; 宽度并被 region 裁剪。类与 compose/allocate 已从本文件移到 CLIM——
;;; 它是通用 pane 机制，应用不再引用 `EIKONAL.CLIM.INTERNALS::` 的 mixin。
(defvar *startup-file-opened-p* nil
  "EIKONAL_OPEN_FILE 是否已经处理过（启动时新建缓冲区也算处理过）。")

(defun make-startup-main-session (frame)
  "FRAME 初始主 session：`eikonal FILE` 有文件就打开它，否则 scratch。

树文档（`.md` / `.eikon`）在布局阶段就把 reader 读出来的 document 装成 session，
不能等 redisplay 里 SHOW-BUFFER：那时窗格还没建好（用户 2026-11-25 报
`eikonal quapi.eikon` 只看到 scratch/fundamental）。"
  (declare (ignore frame))
  (let* ((startup (uiop:getenv "EIKONAL_OPEN_FILE"))
         (path (and startup (pathname startup))))
    (cond
      ((null path)
       (base:make-buffer-document-session
        (base:make-scratch-buffer :mode (default-scratch-mode))))
      ((not (probe-file path))
       (let ((buffer (base:make-scratch-buffer :mode (default-scratch-mode))))
         (setf (eikonal.clim.esa.utils:name buffer) (file-namestring path)
               (buffer-filepath buffer) path
               *startup-file-opened-p* t)
         (base:make-buffer-document-session buffer)))
      (t
       (handler-case
           (let ((format (base:document-format-for-path path)))
             (if (and format (base:tree-document-format-p path))
                 (let* ((document (base:tree-document-load path))
                        (mode (and format
                                   (base:find-mode
                                    (eikonal.file-io:document-format-mode-for-document
                                     format document))))
                        (session (base:make-document-session
                                  document
                                  :mode mode
                                  :backend :tree
                                  :read-only (or (base:tree-document-read-only-p document)
                                                 (not (file-writable-p path))))))
                   (restore-session-page-position session :path path)
                   (setf *startup-file-opened-p* t)
                   session)
                 (let* ((object (base:make-object path :kind :file))
                        (buffer (make-file-buffer object))
                        (session (base:make-buffer-document-session
                                  buffer :mode (base:buffer-mode buffer))))
                   (restore-session-page-position session :path path)
                   (setf *startup-file-opened-p* t)
                   session)))
         (error ()
           ;; 坏页面/空页面：退回普通文件缓冲区（内容仍可读），最后才是 scratch。
           (handler-case
               (let* ((object (base:make-object path :kind :file))
                      (buffer (make-file-buffer object))
                      (session (base:make-buffer-document-session
                                buffer :mode (base:buffer-mode buffer))))
                 (restore-session-page-position session :path path)
                 (setf *startup-file-opened-p* t)
                 session)
             (error ()
               (let ((buffer (base:make-scratch-buffer :mode (default-scratch-mode))))
                 (setf (eikonal.clim.esa.utils:name buffer) (file-namestring path)
                       (buffer-filepath buffer) path
                       *startup-file-opened-p* t)
                 (base:make-buffer-document-session buffer))))))))))

(eikonal.clim:define-application-frame eikonal (eikonal.clim.esa.frame:frame-mixin
                                        eikonal.clim:standard-application-frame)
  ((focus-manager :accessor frame-focus-manager :initform nil
                  :documentation
                  "FM2 全局焦点管理器：frame root + 每个 surface pane 的保存位置/
history。懒建；active pane 是唯一 active context。")
   (split-rack :accessor frame-split-rack :initform nil
               :documentation "装着文本窗格分组的 rack；窗口分区命令往里加分组。")
   (first-window-group :accessor frame-first-window-group :initform nil
                       :documentation "第一块窗格的分组，等 frame 建好再挂进 split-rack。")
   ;; T8d 之后主窗格**从开窗起就是 document surface**（见 main-surface.lisp）；
   ;; 这两个槽记它当前那块窗格与 session，line view 是它的只读逃生口（C-x C-v）。
   (main-surface-pane :accessor frame-main-surface-pane :initform nil)
   (main-surface-session :accessor frame-main-surface-session :initform nil)
   (main-surface-old-window :accessor frame-main-surface-old-window :initform nil)
   (main-surface-old-command-table :accessor frame-main-surface-old-command-table
                                    :initform nil)
   (main-surface-auto-p :accessor frame-main-surface-auto-p :initform t
                        :documentation "显示 txt/md 缓冲区时是否默认走 document surface；line view 回退后置 NIL。")
   ;; tree 文档从 surface 回 line view 时显示一份只读源码；再 C-x C-v 回到同一棵树。
   (main-surface-fallback-buffer :accessor frame-main-surface-fallback-buffer
                                  :initform nil)
   (main-surface-tree-document :accessor frame-main-surface-tree-document
                               :initform nil)
   ;; D1：buffer 文档回只读源码视图时，记住原 buffer，C-x C-v 从源码恢复 surface。
   (main-surface-original-buffer :accessor frame-main-surface-original-buffer
                                  :initform nil)
   ;; surface 分窗出的额外窗格；它们共享主 session，回 line view 时一起摘掉。
   ;; T8b-2a：line view 现在是**同一块 surface 换只读 session**，这里记原 session 与状态。
   (main-surface-line-view-p :accessor frame-main-surface-line-view-p :initform nil)
   (main-surface-original-session :accessor frame-main-surface-original-session
                                  :initform nil)
   (main-surface-extra-panes :accessor frame-main-surface-extra-panes
                              :initform nil)
   ;; 左侧聊天面板（见 chat.lisp）：面板正在显示哪个会话，以及它那两个窗格。
   ;; 窗格在 CHAT.LISP 的 MAKE-CHAT-RACK 里建（`chat' 那一项就是它），槽在这里存，
   ;; 逻辑全在 chat.lisp。
   (chat-session :accessor frame-chat-session :initform nil
                 :documentation "聊天面板正在显示的那个会话。")
   ;; 唯一的对话窗格：只读 document surface（T8c-3③ 之后不再有旧自绘窗格）。
   (chat-buffer-scroller :accessor frame-chat-buffer-scroller :initform nil)
   (chat-transcript-surface-pane :accessor frame-chat-transcript-surface-pane
                                 :initform nil)
   (chat-transcript-surface-session :accessor frame-chat-transcript-surface-session
                                     :initform nil)
   (chat-transcript-surface-active-p :accessor frame-chat-transcript-surface-active-p
                                      :initform nil)
   (chat-transcript-surface-old-command-table
    :accessor frame-chat-transcript-surface-old-command-table :initform nil)
   (ai-status-bar :accessor frame-ai-status-bar :initform nil
                  :documentation "窗口顶上那条 AI 状态栏窗格（见 AI-STATUS-BAR.LISP）。")
   (chat-status :accessor frame-chat-status :initform nil
                :documentation "面板底下那行状态：回合计时 / token 用量（见 chat.lisp）。")
   (chat-clock-thread :accessor frame-chat-clock-thread :initform nil
                      :documentation "回合状态时钟线程；关窗/新回合时要让它退出。")
   (chat-clock-token :accessor frame-chat-clock-token :initform 0
                     :documentation "时钟代次：新回合/关窗递增，旧线程看到就退出。")
   (chat-input :accessor frame-chat-input :initform nil
               :documentation "输入框那块**文本窗格**（不是迷你缓冲，见 chat.lisp）。")
   (chat-composer :accessor frame-chat-composer :initform nil
                  :documentation "输入框外面那张圆角卡片（收起/展开、任务条都画在它上面）。")
   (chat-input-buffer :accessor frame-chat-input-buffer :initform nil
                      :documentation "输入框自己的缓冲区。它不是一个标签页，也没有对象。")
   ;; 输入框当前的「非聊天」用途：NIL = 普通发消息，:GOAL = 正在输入/编辑目标。
   ;; M-x goal 不再开迷你缓冲，而是把焦点交给输入框、只换占位提示；回车提交目标，
   ;; Esc 取消并恢复原有草稿（见 CHAT-INPUT 的 CHAT-GOAL-BEGIN-EDIT）。
   (chat-input-intent :accessor frame-chat-input-intent :initform nil
                      :documentation "输入框用途：NIL 普通消息，:GOAL 输入目标。")
   (chat-input-intent-draft :accessor frame-chat-input-intent-draft :initform nil
                            :documentation "进入 GOAL 用途前的输入框草稿；取消时恢复。")
   ;; 输入框只有一块，会话却有多条：切会话时把当前草稿按会话存起来、把目标会话的
   ;; 草稿放回去，别让 A 的半句话在 B 里被回车发出去（2026-11-16 全量审查）。
   (chat-input-drafts :accessor frame-chat-input-drafts
                      :initform (make-hash-table :test #'eq)
                      :documentation "会话 -> 输入框草稿；切会话时换进换出。")
   ;; 输入框的展开状态：发出去之后收成一行（有目标等任务时那一行换成任务条），
   ;; 点输入框/展开卡片留白 / C-M-R 再展回三行；点任务条不展开。
   ;; 见 CHAT-COMPOSER 与 CHAT-TASK-BAR。
   (chat-composer-expanded-p :accessor frame-chat-composer-expanded-p :initform t
                             :documentation "为真时输入卡片是三行；NIL 时收成一行（任务条或单行输入）。")
   ;; 后端状态（目标 / 计划 / 待办）的缓存：AI 顶栏与任务条共用一份，最多每秒问后端一次。
   (chat-status-cache :accessor frame-chat-status-cache :initform nil
                      :documentation "(:TIME 内部时间 :SESSION 会话 :STATUS 后端状态)。")
   ;; 任务条上一拍的内容指纹：变了才重画 composer，别每秒都重画。
   (chat-task-bar-signature :accessor frame-chat-task-bar-signature :initform nil
                            :documentation "任务条内容的指纹（见 CHAT-TASK-BAR-SIGNATURE）。")
   ;; 聊天面板按窗口索引的状态：以前是三张全局哈希表，2026-10-19 搬进 frame 槽。
   ;; 窗格自己那些更细的缓存在 CHAT-TRANSCRIPT-BUFFER-PANE / CHAT-STATUS-PANE 的槽里。
   (chat-refresh-queued :accessor frame-chat-refresh-queued :initform nil
                        :documentation "是不是已经排了一次面板重画（合并连发的刷新）。")
   (chat-pane-lock :accessor frame-chat-pane-lock
                   :initform (eikonal.clim.sys:make-lock "eikonal chat panel")
                   :documentation "面板整段重画的那把锁；每窗口一把。")
   ;; CH1-E：回合线程与 frame 线程共享的 UI 状态（刷新排队、焦点/浮层开关）用一把
   ;; 专门的锁；CHAT-PANE-LOCK 护的是整段重画，粒度不同，别混用。
   (chat-ui-lock :reader frame-chat-ui-lock
                 :initform (eikonal.clim.sys:make-lock "eikonal chat ui")
                 :documentation "护 CHAT-REFRESH-QUEUED 与浮层/焦点这类 UI 状态。")
   ;; CH1-E：逻辑浮层栈，最上层在前。每项是 plist：
   ;; (:KIND :PANE :MODAL :COMMAND-TABLE :FOCUS-KIND)，由 OVERLAY-LAYER.LISP 维护。
   (chat-overlays :accessor frame-chat-overlays :initform '()
                   :documentation "聊天区浮层栈（最上层在前）；见 OVERLAY-LAYER.LISP。")
   (chat-live-reasoning-seen :accessor frame-chat-live-reasoning-seen :initform nil
                             :documentation "上一拍看到的实时思考/回答正文长度与思考开始时间；只在变了时重画，思考起止时还要补转录的临时思考行。")
   ;; 实时思考/回答的独立小窗格（见 CHAT-LIVE-PANE.LISP）：流式期间只重画它，
   ;; 转录区的 document 不再每片都重投影、整篇重排。
   (chat-live-pane :accessor frame-chat-live-pane :initform nil
                   :documentation "聊天列里的实时思考/回答小窗格；没内容时高度为 0。")
   (chat-live-shown-p :accessor frame-chat-live-shown-p :initform nil
                      :documentation "实时小窗格当前是否展开（决定 COMPOSE-SPACE 报多高）。")
   ;; 实时小窗格的排队标记：和 CHAT-REFRESH-QUEUED **必须分开**。共用的时候，一条
   ;; 落盘消息想排转录区刷新会看到「已经排了」（其实是实时窗格排的），于是不排；
   ;; 实时窗格画完又把标记清掉 —— 那条消息的行就要等到下一条消息或回合收尾才出现
   ;; （用户 2026-11-26 报「要等一会才显示所有动作」）。
   (chat-live-refresh-queued :accessor frame-chat-live-refresh-queued :initform nil
                             :documentation "是不是已经排了一次实时小窗格重画。")
   (chat-caret-activity-at :accessor frame-chat-caret-activity-at :initform 0
                           :documentation "任意 surface 最后一次用户操作（编辑/移光标/滚轮/翻页/拖选/点击）的时刻（内部时间单位）。流式刷新和转录区整段重画据此临时让路。")
   ;; 主聊天 surface 的 document 与它所属的会话：刷新时原地同步节点，让未变的消息
   ;; 复用同一批节点对象（版面段落缓存因此能命中）。
   (chat-transcript-document :accessor frame-chat-transcript-document :initform nil)
   (chat-transcript-document-session :accessor frame-chat-transcript-document-session
                                      :initform nil)
   ;; 字现在打给谁：:INPUT（输入框）/ :TRANSCRIPT（对话区）/ NIL（编辑器）。
   ;;
   ;; **只能有一个焦点**。以前这里存成 CHAT-INPUT-ACTIVE / CHAT-TRANSCRIPT-ACTIVE 两个
   ;; 互斥布尔，但没有任何东西保证互斥：写的人要记得成对写，读的人要记得两个都看。
   ;; 今天修输入框时已经撞到「两个都为 T」的中间态（状态行 ↑ 直接执行 COM-CHAT-SEND，
   ;; 只立了 INPUT-ACTIVE）。现在改成一个槽，下面两个旧访问器由它派生；所有调用点
   ;; 不用改，写入自动互斥。
   (chat-focus :accessor frame-chat-focus :initform nil
               :documentation "聊天焦点：:INPUT / :TRANSCRIPT / NIL（编辑器）。")
   ;; FM1.2：问题框的 modal binding 宿主（EIKONAL.FOCUS:FOCUS-FRAME）。NIL 表示
   ;; 当前没有提问浮动层；打开/关闭走 QUESTION-FOCUS.LISP 的事务，不在各处直接写
   ;; PORT-KEYBOARD-INPUT-FOCUS。
   (question-focus :accessor frame-question-focus :initform nil
                   :documentation "问题框的 modal binding 宿主；见 QUESTION-FOCUS.LISP。")
   ;; FM1.3：OS/frame 焦点。CLIM 目前只在 focus-gained 发事件，focus-lost 被忽略；
   ;; 这里先存状态，失焦暂停 IME/blink 等 FM1.3 后续接。
   (os-focus-state :accessor frame-os-focus-state :initform :active
                   :documentation "OS 焦点：:active / :inactive（F4.4 起不含可见性）。")
   (visibility :accessor frame-visibility :initform :visible
                     :documentation "可见性：:visible/:obscured/:minimized/:hidden；与焦点正交。")
   ;; 当前这一轮补全（见 COMPLETION.LISP）。会话活着时按键查 completion-table，
   ;; 候选框由 VIEW 画在光标下面；NIL 表示没有会话。
   (completion-session :accessor frame-completion-session :initform nil
                       :documentation "正在进行的补全会话，或 NIL（见 COMPLETION.LISP）。")
   ;; 会话变化后要重画的窗格。命令执行期间只记下来，等命令循环把视口挪到光标之后再
   ;; 强制重画一次 —— 否则候选框会按**挪动前**的坐标画一版，滚动/布局再把它挪走，
   ;; 屏幕上就留下两份。
   (completion-repaint-pane :accessor frame-completion-repaint-pane :initform nil
                            :documentation "补全会话变化后待重画的窗格，或 NIL。")
   ;; 右侧编辑区显不显示：NIL 时聊天面板铺满整幅（**开窗默认如此**，见 SET-EDITOR-VISIBLE
   ;; 与 C-x e）。PLACE-WINDOWS 按它摆编辑区，MAKE-CHAT-RACK 按它给聊天面板定宽。
   (editor-visible-p :accessor frame-editor-visible-p :initform nil
                     :documentation "为真时右侧编辑区可见；NIL 时聊天面板铺满整幅。")
   (chat-visible-p :accessor frame-chat-visible-p :initform t
                   :documentation "为真时左侧聊天列可见；NIL 时编辑区铺满整幅（编辑区里按 Escape 关掉它）。")
   (help-full-window-p :accessor frame-help-full-window-p :initform nil
                       :documentation "帮助页临时占满整窗：聊天列不拆树，只在几何上压成 0 宽。")
   ;; 上一次布局用的窗口 (宽 高)：窗口被窗口管理器缩放时按它判断尺寸是否真变了
   ;; （见 WINDOWS.LISP 的 ON-WINDOW-RESIZE）。:MOVED 那类事件很频繁，每次都全量重排会拖慢拖动。
   (window-size :accessor frame-window-size
                :initform (list *window-width* *window-height*)
                :documentation "上一次布局用的窗口 (宽 高)；用来挡住尺寸没变的配置事件。")
   (chat-rack :accessor frame-chat-rack :initform nil
              :documentation "聊天面板那条 vrack（MAKE-CHAT-RACK 建，SET-EDITOR-VISIBLE 调宽）。")
   (chat-slot :accessor frame-chat-slot :initform nil
              :documentation "聊天列外面的视口槽（0 宽时裁剪、child 保持自然宽）。")
   (chat-content-width :accessor frame-chat-content-width :initform nil
                       :documentation "聊天 rack / ai-status 上一次设过的宽度；同宽不重复 CHANGE-SPACE-REQUIREMENTS，减少无谓的缓存失效。")
   (chat-column-width :accessor frame-chat-column-width :initform nil
                      :documentation
                      "用户拖分界线定下的聊天列宽（像素）；NIL = 用默认的 *CHAT-PANEL-WIDTH*。
窗口缩放时只在显示上夹紧，不覆盖用户的选择（见 WINDOW-COLUMN-WIDTHS / SYNC-PANE-WIDTHS）。")
   (editor-column :accessor frame-editor-column :initform nil
                  :documentation "编辑区那一列（split rack 的父容器）；HORIZONTALLY 的一个孩子。")
   (detail-pane :accessor frame-detail-pane :initform nil
                :documentation "列表页下方的通用详情宿主；打开列表页时挂到 EDITOR-COLUMN，关闭时销毁。")
   (detail-source :accessor frame-detail-source :initform nil
                  :documentation "当前详情宿主里挂的 DETAIL-SOURCE；与 DETAIL-PANE 同生共死。")
   (panel-separator :accessor frame-panel-separator :initform nil
                    :documentation
                    "聊天面板与编辑区之间的竖分界线（可拖动的 6 px 抓取槽，中间 1 px 线；
编辑区收起时宽 0。见 +PANEL-SEPARATOR-WIDTH+ / PANEL-SEPARATOR-PANE）。")
   (chat-info :accessor frame-chat-info :initform nil
              :documentation "底部 info 条左半边（聊天面板信息）。")
   (chat-info-slot :accessor frame-chat-info-slot :initform nil
                   :documentation "chat-info 的 0 宽裁剪槽。")
   (editor-info :accessor frame-editor-info :initform nil
                :documentation "底部 info 条右半边（编辑区目录 + 主模式）。")
   (editor-info-slot :accessor frame-editor-info-slot :initform nil
                     :documentation "editor-info 的 0 宽裁剪槽。")
   (info-separator :accessor frame-info-separator :initform nil
                   :documentation "底部 info 条中间那条竖分界（宽度跟主分界线一致）。")
   (chat-layout-column :accessor frame-chat-layout-column :initform nil
                       :documentation "聊天列视口槽（CHAT-SLOT-PANE）的句柄；拆/接树拆的是它。")
   (chat-layout-main :accessor frame-chat-layout-main :initform nil
                     :documentation "主行（聊天列 | 分界线 | 编辑区）的父 pane 句柄。")
   (chat-layout-info-row :accessor frame-chat-layout-info-row :initform nil
                         :documentation "底部 info 行（左段 | 分界 | 右段）的父 pane 句柄。")
   ;; 最近显示过的缓冲区，最近的在前（SHOW-BUFFER 里挪，见 BUFFER-SWITCH.LISP 的
   ;; NOTE-BUFFER-SHOWN）。`C-x b` 空输入时的默认值就是这里第一个不是当前那个 ——
   ;; Emacs 的 other-buffer 用一张全局 MRU 表，我们这张挂在 frame 上（见 BUFFERS.LISP）。
   ;; T8d：主窗格没有视图之后，「显示过的缓冲区」不能再只从 view 表推导。
   (buffer-order :accessor frame-buffer-order :initform '())
   (buffer-history :accessor frame-buffer-history :initform '()
                   :documentation "最近显示过的缓冲区，最近的在前；C-x b 的默认值看它。")
   ;; 模型正在问人的那个问题（没有就是 NIL）：见 QUESTIONS.LISP。回合线程把它填进来、
   ;; 用 EXECUTE-FRAME-COMMAND 请 frame 线程去问，然后自己等答案。
   (user-question :accessor frame-user-question :initform nil
                  :documentation "模型正在问人的问题（PENDING-QUESTION），没有就是 NIL。")
   ;; 同一个窗口可以同时跑几条会话的回合（切缓冲区再发）。第二条问题不能覆盖第一条，
   ;; 否则第一条的回合线程等到超时；排队，一次只显示/回答队头。
   (user-question-queue :accessor frame-user-question-queue :initform '()
                        :documentation "还没轮到显示的 PENDING-QUESTION 队列（FIFO）。")
   (user-question-lock :initform (eikonal.clim.sys:make-lock "eikonal user questions")
                       :reader frame-user-question-lock
                       :documentation "护 USER-QUESTION / USER-QUESTION-QUEUE 的读写。")
   ;; 模型请求改一块缓冲区（EDITOR_WRITE 工具）的那个待办；见 EDITOR-TOOLS.LISP。
   ;; 回合线程填它、用 EXECUTE-FRAME-COMMAND 请 frame 线程改，然后等 done。
   (editor-edit :accessor frame-editor-edit :initform nil
                :documentation "PENDING-EDITOR-EDIT，或 NIL。")
   ;; 模型调用一条编辑器命令（E2）也走 EDITOR-READ 的帧入口（命令/读/编辑同一条交接），
   ;; 不再有独立的 PENDING-EDITOR-COMMAND 槽。
   ;; Cut 2：最近一条命令的结果（COMMAND-OUTCOME）。键盘/脚本没有外部结果对象时
   ;; 由命令边界写这里；agent 走 EXECUTE-COMMAND 时读返回值，不依赖这个槽。
   (last-command-outcome :accessor frame-last-command-outcome :initform nil)
   ;; 编辑器桥的只读查询（列缓冲区 / 读正文 / 当前缓冲区）在 frame 线程上跑；
   ;; 回合线程填它、排队、等 done（见 EDITOR-TOOLS.LISP）。
   (editor-read :accessor frame-editor-read :initform nil
                :documentation "PENDING-EDITOR-READ，或 NIL。"))
  ;; 应用名（窗口标题、窗口管理器里的名字）：默认取 frame 类名 EIKONAL → "Eikonal"，
  ;; 这里显式写成 Eikonal。标题不再带 git hash；要确认跑的是哪份源码，看
  ;; `M-x eikonal.editor.platform:image-status` 或进程命令行，不要靠窗口标题。
  (:pretty-name "Eikonal")
  ;; 聊天列顶上那条不再是菜单栏：用户 2026-10-22 要把它换成 AI 状态栏（身份 / 模式 /
  ;; 模型 / 子代理 / 后台任务 / 回合状态，见 AI-STATUS-BAR.LISP）。所以这里是 NIL，
  ;; 不要再给 BUFFER-MENU 之类填菜单。缓冲区切换仍有 C-x b、C-M-N / C-M-W、C-x C-f
  ;; 这些键，不依赖那条菜单。
  (:menu-bar nil)
  ;; 顶部的浏览器式标签栏也去掉了：缓冲区名由底部 info 那条 mode line 承担（Emacs 惯例）。
  ;; 切缓冲区走 C-x b / C-M-N / C-M-W / C-x C-f / C-M-O 这些命令（见 BUFFER-SWITCH.LISP）。
  (:panes
   ;; AI 状态栏（身份 / 模式 / 模型 / 子代理 / 后台 / 回合状态）。它**只属于左边的
   ;; 聊天列**：宽度跟聊天面板一样，编辑区头顶没有这一条，所以编辑区从窗口顶开始。
   (ai-status
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible *chat-panel-width* *window-width*))
           (pane (eikonal.clim:make-pane 'ai-status-pane
                                         :width width
                                         :min-width width
                                         :max-width width
                                         :height +ai-status-bar-height+)))
      (setf (frame-ai-status-bar eikonal.clim:*application-frame*) pane)
      pane))
   (window
    ;; T8d：主窗格**从创建起就是 document surface**（空 scratch 缓冲区、可编辑
    ;; session），不再有「text-pane + fundamental 视图」这一层。gutter 由 surface
    ;; 自己的页边距代替；滚动仍交给 scroller。
    ;;
    ;; 空 scratch 走 MAKE-SCRATCH-BUFFER：外部表示是 `:DOCUMENT`（eikon 页面），
    ;; 与 MAKE-NEW-BUFFER 造的临时缓冲区一致（见 buffer-switch.lisp）。模式也跟着
    ;; 格式走（DEFAULT-SCRATCH-MODE）：eikon 包在就是 eikon-mode，否则 text-mode。
    (let ((pane (eikonal.clim:make-pane 'eikonal.editor.surface:document-surface-pane
                                        :name 'stuff
                                        :display-function 'eikonal.editor.surface:document-surface-display
                                        :width eikonal.clim:+fill+
                                        :height eikonal.clim:+fill+)))
      ;; 有 `eikonal FILE` 时这一步就把文件读成 session（树文档直接装 document）；
      ;; 没有文件才是 scratch。
      (let ((session (make-startup-main-session eikonal.clim:*application-frame*)))
        (setf (eikonal.editor.base:document-surface-session pane) session
              (frame-main-surface-session eikonal.clim:*application-frame*) session)
        ;; `eikonal mnd.eikon` 这一路不经过 OPEN-PATH：打开后光标默认停到第一行生成
        ;; 编号「1」上。此刻窗格还没 graft/排版，只记待办，第一次 DISPLAY 兑现。
        (eikonal.editor.surface:document-surface-defer-starting-prefix pane))
      ;; 编辑面不显示行号（2026-12-01）：line-numbers-p 默认 NIL，gutter 宽度随之为 0。
      ;; 绘制/宽度代码仍在（DOCUMENT-SURFACE-GUTTER-WIDTH），要恢复就显式置 T。
      (setf (eikonal.clim.esa.frame:windows eikonal.clim:*application-frame*) (list pane))
      (let ((rack (eikonal.clim:make-pane 'eikonal.clim:manual-hrack-pane :width *editor-pane-width*))
            (group (eikonal.clim:make-pane 'hrack-pane)))
        ;; 不套 scroller：document surface 自己按滚动偏移画（聊天 surface 也是这么摆的），
        ;; 套一层 scroller 反而让 CLIM 用 viewport 的首选宽 400 去压 surface。
        (eikonal.clim:sheet-adopt-child group pane)
        (eikonal.clim:sheet-adopt-child rack group)
        (setf (frame-split-rack eikonal.clim:*application-frame*) rack)
        rack)))
   ;; 左侧常驻的聊天面板（逻辑见 chat.lisp）：对话区 + 输入框，竖着摞在 MAKE-CHAT-RACK
   ;; 造的那个 rack 里。
   (chat (%chat-call "MAKE-CHAT-RACK" eikonal.clim:*application-frame*))
   ;; 面板与编辑区之间的竖分界线。编辑区默认收着，所以开局宽度就是 0；C-x e / Escape
   ;; 打开编辑区时由 SYNC-PANE-WIDTHS 放到 +PANEL-SEPARATOR-WIDTH+。
   (separator
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible (ui-panel-separator-width) 0))
           (pane (eikonal.clim:make-pane
                  'panel-separator-pane
                  :role :page
                  :width width
                  :min-width width
                  :max-width width
                  ;; 必须给**具体**高度：+FILL+ 放进 VERTICALLY 的顶层会让整帧高度算成
                  ;; 1e18（实测 set-mirror-geometry 直接报 unsigned-byte 44 溢出）。
                  :height (editor-scroll-height)
                  :min-height (editor-scroll-height)
                  :max-height (editor-scroll-height)
                  :display-time nil)))
      (setf (frame-panel-separator eikonal.clim:*application-frame*) pane)
      pane))
   (editor-column
    ;; 编辑区那一列：现在只装 split rack（dired 临时页会把下半的摘要窗格也挂进来）。
    ;; 留着这一层是因为 windows-tree / dired 都按它拆接树；编辑区顶部那条路径面包屑
    ;; 已经删了（用户 2026-12-06：「编辑面板上面那行路径没必要」），所以 rack 从 y=0
    ;; 开始，不用 PLACE-WINDOWS 再给谁让出顶上一行。
    ;;
    ;; **不能引用 WINDOW 这个名字**：:PANES 的各条之间没有词法绑定
    ;; （实测 UNBOUND-VARIABLE）。这里从 frame 槽里取（前面的条目已经设好）。
    (let ((column (eikonal.clim:make-pane 'vrack-pane))
          (rack (frame-split-rack eikonal.clim:*application-frame*)))
      (eikonal.clim:sheet-adopt-child column rack)
      (setf (frame-editor-column eikonal.clim:*application-frame*) column)
      column))
   (chat-info
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible *chat-panel-width* *window-width*))
           (pane (eikonal.clim:make-pane 'info-pane
                                         :width width
                                         :min-width width
                                         :max-width width
                                         :text-margins '(:left 0 :top 0 :right 0 :bottom 0)
                                         :display-function 'display-chat-info)))
      (setf (frame-chat-info eikonal.clim:*application-frame*) pane)
      pane))
   (info-separator
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible (ui-panel-separator-width) 0))
           (height (if visible (ui-bottom-bar-height) 0))
           (pane (eikonal.clim:make-pane
                  'panel-separator-pane
                  :role :bar
                  :width width
                  :min-width width
                  :max-width width
                  :height height
                  :min-height height
                  :max-height height
                  :display-time nil)))
      (setf (frame-info-separator eikonal.clim:*application-frame*) pane)
      pane))
   (editor-info
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible
                      (- *window-width* *chat-panel-width*
                         (ui-panel-separator-width))
                      0))
           (height (if visible (ui-bottom-bar-height) 0))
           (pane (eikonal.clim:make-pane 'info-pane
                                         :width width
                                         :min-width width
                                         :max-width width
                                         :height height
                                         :min-height height
                                         :max-height height
                                         :text-margins '(:left 0 :top 0 :right 0 :bottom 0)
                                         :display-function 'display-editor-info)))
      (setf (frame-editor-info eikonal.clim:*application-frame*) pane)
      pane))
   ;; 迷你缓冲用界面族（字号仍按正文那档，见 MINIBUFFER-TEXT-STYLE）。
   (minibuffer (eikonal.clim:make-pane 'minibuffer-pane
                                       :width *window-width*
                                       :text-style (minibuffer-text-style))))
  (:layouts
   (default (eikonal.clim:vertically ()
              ;; 左边一列：AI 状态栏压在聊天面板头上；右边编辑区从窗口顶开始，
              ;; 中间那条竖分界线因此能一直连到窗口上缘。
              (eikonal.clim:horizontally ()
                (make-chat-slot
                 (eikonal.clim:vertically ()
                   ai-status
                   chat))
                separator
                editor-column)
              (eikonal.clim:horizontally ()
                (make-info-slot chat-info :chat)
                info-separator
                (make-info-slot editor-info :editor))
              minibuffer)))
  (:top-level (top-level)))

;;; ---------------------------------------------------------------------------
;;; CG1.2：非阻塞 notify（状态行/迷你缓冲）+ 回调
;;; ---------------------------------------------------------------------------
;;;
;;; CLIM 的 NOTIFY-USER 默认开一个模态 frame 并 RUN-FRAME-TOP-LEVEL。编辑器主
;;; frame 上带 `:async t` 时改成往迷你缓冲写一行、立即返回；`:callback` 收到
;;; 返回的 exit-box action。没有 `:async` 时仍走 CLIM 的同步对话框（call-next-method）。

(defmethod eikonal.clim:notify-user ((frame eikonal) message
                                     &rest args
                                     &key async callback
                                     &allow-other-keys)
  (if (not async)
      (let ((clean (loop for (key value) on args by #'cddr
                         unless (member key '(:async :callback))
                           append (list key value))))
        (apply #'call-next-method frame message clean))
      (let* ((exit-boxes (getf args :exit-boxes '((:exit "OK"))))
             (action (or (caar exit-boxes) :exit)))
        (display-message "~a" message)
        (when callback
          (funcall callback action))
        action)))

(defun notify (message &key exit-boxes callback)
  "Show MESSAGE without blocking the command; return the exit-box action.

This is the non-modal counterpart of `eikonal.clim:notify-user` on the editor
frame (CG1.2): the message goes to the minibuffer and CALLBACK, when supplied,
runs immediately with the action derived from EXIT-BOXES (default `:exit`).
"
  (eikonal.clim:notify-user eikonal.clim:*application-frame* message
                            :async t
                            :exit-boxes (or exit-boxes '((:exit "OK")))
                            :callback callback))

;;; ---------------------------------------------------------------------------
;;; CG1.2：单字段 inline 表单（accepting-values）
;;; ---------------------------------------------------------------------------
;;;
;;; `ASK` 是 accepting-values 在编辑器里的最小入口：一个字符串字段、CLIM 的
;;; inline 表单（不另开 frame），返回值是用户确认后的字符串。`:auto-submit` 是
;;; 探针/测试用的——表单一显示就排一个 submit 事件，便于离屏验证返回路径。

(defun %accept-field (pane type prompt default view)
  (let ((args (list :stream pane :prompt prompt
                    :default default :insert-default t)))
    (when view
      (setf args (append args (list :view view))))
    (apply #'eikonal.clim:accept type args)))

(defun ask-field-prompt (field style)
  "Prompt shown for FIELD; :COMPACT uses the field name instead of the long text."
  (if (eq style :compact)
      (format nil "~(~a~): " (getf field :name))
      (getf field :prompt)))

(defun ask-field-value (pane field &optional style)
  "Accept one ASK-FIELDS field on PANE; handles :BOOLEAN and :PATHNAME.

BOOLEAN uses a member-alist so the field renders as Yes/No and returns T/NIL;
PATHNAME accepts a string and parses it with UIOP.  Other types go straight to
ACCEPT with the field's presentation type and default.
"
  (let ((type (getf field :type 'string))
        (prompt (ask-field-prompt field style))
        (default (getf field :default))
        (view (getf field :view)))
    (cond
      ((eq type :boolean)
       (%accept-field pane
                      '(eikonal.clim:member-alist (("Yes" . t) ("No" . nil)))
                      prompt default view))
      ((eq type :pathname)
       (let ((string (%accept-field pane 'string prompt
                                    (if default (namestring default) "")
                                    view)))
         (uiop:parse-native-namestring string)))
      (t
       (%accept-field pane type prompt default view)))))

(defun %ask-fields-once (fields &key auto-submit timeout style cancel-predicate)
  "Run one inline ACCEPTING-VALUES form for FIELDS; see ASK-FIELDS.

CANCEL-PREDICATE, when supplied, is polled every 0.2s; a true value cancels the
form (used by the question panel's abort/timeout path).
"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (or (editor-window frame)
                   (eikonal.clim:frame-standard-input frame)))
         (results '())
         (cancelled nil)
         (invalid '())
         (done nil))
    (unwind-protect
    (eikonal.clim:accepting-values (pane)
      ;; ACCEPTING-VALUES may run the continuation more than once (initial
      ;; display, then after submit); replace the alist each time so the last
      ;; display's values are the ones returned.
      (let ((current '())
            (bad '()))
        (dolist (field fields)
          (let* ((name (getf field :name))
                 (value (ask-field-value pane field))
                 (validate (getf field :validate)))
            (when (and validate (not (funcall validate value)))
              (push name bad))
            (push (cons name value) current)))
        (setf results (nreverse current)
              invalid (nreverse bad)))
      (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
        (when auto-submit
          (eikonal.clim:queue-function-event sheet
                                             #'eikonal.clim:submit-accept-values))
        (when timeout
          (eikonal.clim:schedule-function-event
           sheet
           (lambda ()
             (setf cancelled t)
             (eikonal.clim:cancel-accept-values))
           timeout))
        (when cancel-predicate
          (labels ((check ()
                     (when (and (not done) cancel-predicate)
                       (if (funcall cancel-predicate)
                           (progn
                             (setf cancelled t)
                             (eikonal.clim:cancel-accept-values))
                           (eikonal.clim:schedule-function-event
                            sheet #'check 0.2)))))
            (eikonal.clim:schedule-function-event sheet #'check 0.2)))))
      (setf done t))
    (values results cancelled invalid)))

(defun ask-fields (fields &key auto-submit timeout enforce-validation
                             (max-attempts 3) style cancel-predicate)
  "Read several fields in one inline ACCEPTING-VALUES form.

FIELDS is a list of plists: (:name symbol :prompt string :type presentation-type
:default value :validate predicate).  Each field is accepted in order during the
form display, so the returned alist holds the current value of every field (the
defaults until the user edits).  AUTO-SUBMIT is the offscreen-probe seam.

With ENFORCE-VALIDATION, an invalid submission reopens the form with the
submitted values as the new defaults (at most MAX-ATTEMPTS times, then returns
the invalid fields).  Returns (values alist cancelled invalid-names).
"
  (loop with current-fields = fields
        with attempt = 0
        do (multiple-value-bind (results cancelled invalid)
               (%ask-fields-once current-fields
                                 :auto-submit auto-submit
                                 :timeout timeout
                                 :style style
                                 :cancel-predicate cancel-predicate)
             (if (and enforce-validation invalid (not cancelled)
                      (< attempt max-attempts))
                 (progn
                   (incf attempt)
                   (display-message "校验失败：~{~a~^, ~}；请修正。" invalid)
                   (setf current-fields
                         (loop for field in fields
                               for pair = (assoc (getf field :name) results)
                               collect (if pair
                                           (let ((copy (copy-list field)))
                                             (setf (getf copy :default) (cdr pair))
                                             copy)
                                           field))))
                 (return (values results cancelled invalid))))))

(defun choose-one (items &key (prompt "Choice: ") default auto-submit timeout
                              cancel-predicate)
  "Choose one of ITEMS in an inline form; returns (values item cancelled invalid).

The field is a MEMBER presentation type, so the choice is validated by CLIM.
DEFAULT (or the first item) is preselected.
"
  (let ((items (coerce items 'list)))
    (unless items
      (return-from choose-one (values nil nil nil)))
    (multiple-value-bind (result cancelled invalid)
        (ask-fields (list (list :name :choice
                                :prompt prompt
                                :type `(member ,@items)
                                :default (or default (first items))))
                    :auto-submit auto-submit
                    :timeout timeout
                    :cancel-predicate cancel-predicate)
      (values (unless cancelled (cdr (assoc :choice result)))
              cancelled (first invalid)))))

(defun choose-many (items &key (prompt "Select") default auto-submit timeout
                               cancel-predicate)
  "Choose any of ITEMS with one boolean field per item.

Returns (values selected cancelled invalid); DEFAULT is the list of initially
selected items (default: none).  One inline form, so auto-submit/tests work the
same way as ASK-FIELDS.
"
  (let* ((items (coerce items 'list))
         (fields
           (loop for item in items
                 for index from 0
                 collect (list :name index
                               :prompt (format nil "~a ~a? " prompt item)
                               :type :boolean
                               :default (and default
                                             (not (null (member item default
                                                                :test #'equal))))))))
    (multiple-value-bind (result cancelled invalid)
        (ask-fields fields :auto-submit auto-submit :timeout timeout
                            :cancel-predicate cancel-predicate)
      (values (unless cancelled
                (loop for item in items
                      for index from 0
                      when (cdr (assoc index result))
                        collect item))
              cancelled
              invalid))))

(defun ask (prompt &key (default "") (insert-default t) auto-submit timeout view)
  "Read one string in an inline CLIM accepting-values form.

PROMPT names the field; DEFAULT pre-fills it (INSERT-DEFAULT controls whether it
is selected text).  Returns the submitted string (DEFAULT when the form is
submitted without changes).  AUTO-SUBMIT queues a submit immediately; it exists
for the offscreen probe, normal callers leave it NIL.
"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (or (editor-window frame)
                   (eikonal.clim:frame-standard-input frame)))
         (value default)
         (cancelled nil))
    (eikonal.clim:accepting-values (pane)
      (setf value (%accept-field pane 'string prompt default view))
      (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
        (when auto-submit
          (eikonal.clim:queue-function-event sheet
                                             #'eikonal.clim:submit-accept-values))
        (when timeout
          (eikonal.clim:schedule-function-event
           sheet
           (lambda ()
             (setf cancelled t)
             (eikonal.clim:cancel-accept-values))
           timeout))))
    (values value cancelled)))

;;; ---------------------------------------------------------------------------
;;; CG1.2：后台线程的同步 ask（排到 frame 线程，不新开 frame）
;;; ---------------------------------------------------------------------------

(defstruct (ask-async-state (:constructor %make-ask-async-state))
  (mutex (sb-thread:make-mutex :name "eikonal ask-async") :read-only t)
  (queue (sb-thread:make-waitqueue :name "eikonal ask-async") :read-only t)
  (done nil)
  (value nil)
  (cancelled nil)
  (error nil)
  (thread nil))

(defun %finish-ask-async (state value cancelled error)
  (sb-thread:with-mutex ((ask-async-state-mutex state))
    (setf (ask-async-state-done state) t
          (ask-async-state-value state) value
          (ask-async-state-cancelled state) cancelled
          (ask-async-state-error state) error)
    (sb-thread:condition-notify (ask-async-state-queue state))))

(eikonal.editor.base:define-internal-command (com-ask-async :command-table global-table)
    ((prompt t) (default t) (auto-submit t) (state t))
  "Frame-thread half of ASK-ASYNC: run ASK and publish the result to STATE."
  (setf (ask-async-state-thread state) sb-thread:*current-thread*)
  (handler-case
      (multiple-value-bind (value cancelled)
          (ask prompt :default default :auto-submit auto-submit)
        (%finish-ask-async state value cancelled nil))
    (error (condition)
      (%finish-ask-async state nil nil condition))))

(defun ask-async (frame prompt &key (default "") auto-submit (timeout 10))
  "Run ASK on FRAME's thread and wait for the answer.

Unlike ASK, this may be called from a background thread: the form is queued
with EXECUTE-FRAME-COMMAND (no new frame).  Returns (values value cancelled
timed-out).  On timeout the form is left for the frame thread and NIL is
returned with TIMED-OUT true.
"
  (let ((state (%make-ask-async-state)))
    (eikonal.clim:execute-frame-command
     frame (list 'com-ask-async prompt default auto-submit state))
    (let ((deadline (+ (get-internal-real-time)
                       (round (* timeout internal-time-units-per-second)))))
      (sb-thread:with-mutex ((ask-async-state-mutex state))
        (loop until (ask-async-state-done state)
              for remaining = (/ (- deadline (get-internal-real-time))
                                 internal-time-units-per-second)
              do (unless (plusp remaining)
                   (return))
                 (sb-thread:condition-wait (ask-async-state-queue state)
                                           (ask-async-state-mutex state)
                                           :timeout remaining))
        (cond ((not (ask-async-state-done state))
               ;; The caller gave up: cancel the in-flight form on the frame
               ;; thread instead of leaving it open.
               (eikonal.clim:schedule-function-event
                (eikonal.clim:frame-top-level-sheet frame)
                #'eikonal.clim:cancel-accept-values
                0)
               (values nil nil t))
              ((ask-async-state-error state)
               (error (ask-async-state-error state)))
              (t
               (values (ask-async-state-value state)
                       (ask-async-state-cancelled state)
                       nil))))))
)

;;; ---------------------------------------------------------------------------
;;; CG1.2：非阻塞 ask-pane（AV pane 挂在迷你缓冲上方的 rack）
;;; ---------------------------------------------------------------------------
;;;
;;; `ASK-PANE` 立即返回一个状态对象；表单是 frame 上的**自绘** pane（FM3 F3.2），
;;; 不进入 accept-values 输入循环。字段模型在 ASK-FORM.LISP：
;;;   * 画：提示 + 值、当前字段焦点环、错误行、OK/Cancel；
;;;   * 键/点击：由 pane 的队列 + frame 线程上的 tick 事件驱动（F3.3）；
;;;   * 提交/取消/超时：`ASK-PANE-FINISH`（F3.4）。
;;;
;;; 为什么自绘：CLIM `accept-values-pane` 在非阻塞浮层 + 自管 port focus 下会只注册
;;; 一个 query、Tab 不切字段、取消在 `stream-accept` 崩溃（FM1 §8 活窗证据）。

(defclass ask-pane (eikonal.clim:sheet-overlay-mixin
                   eikonal.clim:application-pane)
  ((state :initarg :state :reader ask-pane-state))
  (:documentation "迷你缓冲上方那张非阻塞表单（自绘）。

必须带 SHEET-OVERLAY-MIXIN：父 rack 已经排满（聊天列 + 信息行 + 迷你缓冲），
不带这个标记类的孩子会被当成布局客户，挤到 min-height（常常 1px），
于是「表单开了、键盘焦点也在，屏幕上却什么都没有」（2026-12-10 实测）。"))

(defstruct (ask-pane-state (:constructor %make-ask-pane-state))
  frame pane fields form done result cancelled invalid callback enforce-validation
  focus style
  ;; 自定义显示函数 (STREAM STATE)；非空时整张表单由它画（兼容路径），
  ;; 不再画字段与 OK/Cancel —— 选项自己就是可点的 presentation。
  displayer
  )

;;; ---------------------------------------------------------------------------
;;; FM1.2：ASK-PANE 的 modal binding
;;; ---------------------------------------------------------------------------
;;;
;;; 表单内容仍由 CLIM accept-values-pane 编辑（字段/IME 不重写）；binding 只拥有
;;; port focus：打开是 modal push，关闭是 (to nil)，恢复打开前窗格。字段序列是
;;; LIST-NAVIGABLE，cursor 是 FORM-CURSOR，留给后续把 Tab/字段焦点接进来。

(defclass ask-pane-focus-frame (eikonal.focus:focus-frame)
  ((port :initarg :port :reader ask-pane-focus-frame-port)
   (restore-target :initarg :restore-target :initform nil
                   :accessor ask-pane-focus-frame-restore-target)))

(defmethod eikonal.focus::%frame-port-focus-apply ((frame ask-pane-focus-frame) target)
  (let* ((port (ask-pane-focus-frame-port frame))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (before (and port (ignore-errors
                             (eikonal.clim:port-keyboard-input-focus port))))
         (target (or target (ask-pane-focus-frame-restore-target frame))))
    (when (and port target)
      (eikonal.clim:activate-sheet-input-focus target))
    (lambda ()
      (when (and port before)
        ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
        (ignore-errors
          (eikonal.clim:activate-sheet-input-focus before))))))

(defun %ask-pane-refresh-caret-pane (frame)
  "模态开关后重画底层 caret 所在窗格。

文档窗格只重画 caret 那一块：打开选择卡/ASK-PANE 时底层 caret 要隐藏，
但 force 整块红画聊天输入框或转录区会把打开手感拖慢（和 QUESTION-FOCUS 里
同一条教训，2026-12-14 用户报「选择框非常卡顿」）。没有精确 caret 矩形时
才回退到整窗格重画。"
  ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
  (let ((pane (ignore-errors
                (focus-target-caret-pane
                 (eikonal.editor.surface:focus-target frame)))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (let ((rect (and (typep pane 'eikonal.editor.surface:document-surface-pane)
                       ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                       (ignore-errors
                         (eikonal.editor.surface:document-surface-caret-rect pane)))))
        (if rect
            (eikonal.editor.surface:document-surface-repaint-rect pane rect)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defun ask-pane-focus-open (state fields pane &key (kind :ask-pane) restore-target)
  (let* ((rows (coerce (loop for field in fields
                             for index from 0
                             collect (eikonal.focus:make-list-row
                                      :label (or (getf field :name) "")
                                      :id (getf field :name)
                                      :source-index index))
                       'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows))
         (cursor (make-instance 'eikonal.focus:form-cursor
                                :location (eikonal.focus:make-location
                                           :navigable navigable
                                           :position 0 :revision 0)))
         (frame (ask-pane-state-frame state))
         (focus (make-instance 'ask-pane-focus-frame
                               :port (eikonal.clim:port frame)
                               :restore-target
                               (or restore-target
                                   ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                                   (ignore-errors
                                     (eikonal.clim:port-keyboard-input-focus
                                      (eikonal.clim:port frame)))))))
    (eikonal.focus:register-cursor focus cursor)
    (eikonal.focus:activate-binding focus cursor
                                    :kind kind
                                    :pane pane
                                    :event-target pane
                                    :reason :modal-push)
    (frame-focus-modal-enter frame focus :kind :modal :owner kind
                             :cursor cursor :event-target pane)
    (setf (ask-pane-state-focus state) focus)
    (%ask-pane-refresh-caret-pane frame)
    focus))

(defun ask-pane-focus-close (state)
  (let ((focus (ask-pane-state-focus state)))
    (when focus
      (eikonal.focus::deactivate-binding focus :reason :modal-pop)
      (frame-focus-modal-leave (ask-pane-state-frame state) focus)
      (setf (ask-pane-state-focus state) nil)
      (%ask-pane-refresh-caret-pane (ask-pane-state-frame state)))
    focus))

(defun ask-pane-result (state)
  "Submitted alist, or NIL before the form is done."
  (ask-pane-state-result state))

(defun ask-pane-cancelled (state)
  (ask-pane-state-cancelled state))

(defun ask-pane-done-p (state)
  (ask-pane-state-done state))

(defun ask-pane-refresh (state)
  "重画自绘表单（pane 的 display-function）。"
  (let ((frame (ask-pane-state-frame state))
        (pane (ask-pane-state-pane state)))
    (when (and frame pane)
      (with-noted-errors ()
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

(defun ask-pane-raw-result (form)
  "不强制校验时的收集：解析成功用解析值，失败保留编辑字符串。"
  (loop for field across (ask-form-field-vector form)
        collect (multiple-value-bind (value valid)
                    (ask-field-parsed-value field)
                  (cons (ask-field-name field)
                        (if valid value (ask-field-current-value field))))))

(defun ask-pane-finish (state &key cancel)
  "提交/取消 ASK-PANE：校验、收集、关浮层、恢复焦点、回调（F3.4）。"
  (unless (ask-pane-state-done state)
    (let* ((pane (ask-pane-state-pane state))
           (frame (ask-pane-state-frame state))
           (form (ask-pane-state-form state))
           (result nil)
           (invalid nil))
      (unless cancel
        (multiple-value-bind (ok collected bad) (ask-form-submit form)
          (declare (ignore collected))
          (setf invalid bad)
          (cond
            ;; 强制校验：留在表单，显示错误并把焦点放到第一个错误字段。
            ((and (not ok) (ask-pane-state-enforce-validation state))
             (display-message "校验失败：~{~a~^, ~}；请修正。" invalid)
             (ask-pane-refresh state)
             (return-from ask-pane-finish nil))
            (ok
             (setf result (ask-form-result form)))
            (t
             (setf result (ask-pane-raw-result form))))))
      (setf (ask-pane-state-result state) result
            (ask-pane-state-cancelled state) (not (null cancel))
            (ask-pane-state-invalid state) invalid)
      (with-noted-errors () (close-overlay frame :ask-pane))
      (with-noted-errors () (ask-pane-focus-close state))
      (with-noted-errors ()
        (let ((parent (eikonal.clim:sheet-parent pane)))
          (when parent
            (eikonal.clim:sheet-disown-child parent pane))))
      ;; DONE 在回调返回后才置真：轮询到 DONE 的调用方也看得到回调副作用。
      (unwind-protect
           (when (ask-pane-state-callback state)
             (funcall (ask-pane-state-callback state)
                      result (not (null cancel)) invalid))
        (setf (ask-pane-state-done state) t)))))

;;; ---------------------------------------------------------------------------
;;; FM3 F3.2/F3.3：自绘表单的几何、绘制与输入
;;; ---------------------------------------------------------------------------

(defparameter +ask-pane-pad+ 10)
(defparameter +ask-pane-row-height+ 30)
(defparameter +ask-pane-value-x+ 130)
(defparameter +ask-pane-button-height+ 26)
(defparameter +ask-pane-shadow+ 3
  "卡片右下伪阴影的偏移；表单窗格预留这几像素，内容按扣掉阴影后的卡片算。")
(defparameter +ask-pane-radius+ 12)
(defun ask-pane-ink (name attribute fallback)
  (or (with-noted-errors () (eikonal.theme:face-ink name attribute nil))
      fallback))

(defun ask-pane-body-width (pane)
  (max 0 (- (round (eikonal.clim:bounding-rectangle-width pane))
            +ask-pane-shadow+)))

(defun ask-pane-body-height (pane)
  (max 0 (- (round (eikonal.clim:bounding-rectangle-height pane))
            +ask-pane-shadow+)))

(defun ask-pane-baseline (pane style top height)
  "在 TOP/HEIGHT 的盒子里垂直居中 STYLE 文本的基线。"
  (let ((ascent (or (with-noted-errors ()
                      (eikonal.clim:text-style-ascent style pane))
                    0))
        (descent (or (with-noted-errors ()
                       (eikonal.clim:text-style-descent style pane))
                     0)))
    (+ top (max 0 (/ (- height (+ ascent descent)) 2)) ascent)))

(defun ask-pane-fill-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled t :ink ink)))

(defun ask-pane-stroke-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled nil :line-thickness 1 :ink ink)))

(defun ask-pane-field-rows (pane)
  "字段行几何：list of (INDEX X Y WIDTH HEIGHT)，与绘制/点击共用。

WIDTH/HEIGHT 是整行可点区域（不是值框），点击行内任意位置都聚焦该字段；
值框由 ASK-PANE-DRAW 在这块里面按 padding 摆。"
  (let* ((state (ask-pane-state pane))
         (form (ask-pane-state-form state))
         (width (ask-pane-body-width pane)))
    (loop for index below (ask-form-field-count form)
          collect (list index
                        +ask-pane-pad+
                        (+ +ask-pane-pad+ (* index +ask-pane-row-height+))
                        (- width (* 2 +ask-pane-pad+))
                        +ask-pane-row-height+))))

(defun ask-pane-button-rects (pane)
  "(:ok x1 y1 x2 y2) / (:cancel ...)；右对齐、底部一行。"
  (let* ((width (ask-pane-body-width pane))
         (height (ask-pane-body-height pane))
         (y1 (- height +ask-pane-pad+ +ask-pane-button-height+))
         (cancel-width 74)
         (ok-width 56)
         (gap 8)
         (cancel-x (- width +ask-pane-pad+ cancel-width))
         (ok-x (- cancel-x gap ok-width)))
    (list (list :ok ok-x y1 (+ ok-x ok-width) (+ y1 +ask-pane-button-height+))
          (list :cancel cancel-x y1 (+ cancel-x cancel-width)
                (+ y1 +ask-pane-button-height+)))))

(defun ask-pane-fit-text (pane text max-width &key text-style)
  "按像素宽度截断 TEXT（CJK 也按真实宽度），放不下时末尾加 …。"
  (let* ((text (or text ""))
         (width (round max-width))
         (measure (lambda (value)
                    ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                    (or (ignore-errors
                          (if text-style
                              (eikonal.clim:stream-string-width
                               pane value :text-style text-style)
                              (eikonal.clim:stream-string-width pane value)))
                        0))))
    (if (or (zerop (length text))
            (<= (funcall measure text) width))
        text
        (loop with end = 0
              while (< end (length text))
              for candidate = (subseq text 0 (1+ end))
              for candidate-width = (funcall measure candidate)
              while (< candidate-width (- width 14))
              do (incf end)
              finally (return (concatenate 'string
                                           (subseq text 0 end)
                                           "…"))))))

(defun ask-pane-field-caret-x (pane row)
  "当前字段 caret 的 pane x；ROW 是 (INDEX X Y WIDTH HEIGHT)。"
  (let* ((state (ask-pane-state pane))
         (form (ask-pane-state-form state))
         (field (ask-form-current-field form))
         (text (or (ask-field-current-value field) ""))
         (caret (min (ask-field-caret field) (length text)))
         (prefix (subseq text 0 caret)))
    (+ (second row) +ask-pane-value-x+
       ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
       (or (ignore-errors
             (eikonal.clim:stream-string-width
              pane prefix :text-style *ui-text-style*))
           0))))

(defun ask-pane-draw (pane state)
  "把 ASK-FORM 画成垂直表单：圆角卡片、提示/值输入框、错误行、OK/Cancel、IME 锚点。"
  (let* ((form (ask-pane-state-form state))
         (pane-width (round (eikonal.clim:bounding-rectangle-width pane)))
         (pane-height (round (eikonal.clim:bounding-rectangle-height pane)))
         (width (ask-pane-body-width pane))
         (height (ask-pane-body-height pane))
         (background (ask-pane-ink :default :background
                                   (eikonal.clim:make-rgb-color 1 1 1)))
         (card-bg (ask-pane-ink :choice-card :background background))
         (foreground (ask-pane-ink :default :foreground
                                   (eikonal.clim:make-rgb-color 0.12 0.14 0.16)))
         (muted-ink (ask-pane-ink :shadow :foreground
                                  (eikonal.clim:make-gray-color 0.45)))
         (border-ink (ask-pane-ink :border-subtle :foreground
                                   (eikonal.clim:make-gray-color 0.85)))
         (field-bg (ask-pane-ink :surface-1 :background
                                 (eikonal.clim:make-rgb-color 0.97 0.97 0.98)))
         (focus-bg (ask-pane-ink :surface-2 :background card-bg))
         (focus-ink (ask-pane-ink :accent :foreground
                                  (eikonal.clim:make-rgb-color 0.28 0.47 1)))
         (error-ink (ask-pane-ink :error :foreground
                                  (eikonal.clim:make-rgb-color 0.75 0.15 0.15)))
         (shadow-ink (ask-pane-ink :overlay-shadow :background
                                   (eikonal.clim:make-gray-color 0.90)))
         (text-style *ui-text-style*)
         (bold-style *ui-bold-text-style*))
    (eikonal.clim:draw-rectangle* pane 0 0 pane-width pane-height
                                  :filled t :ink background)
    ;; 浮层：右下伪阴影，再画圆角卡片本体和细边。
    (ask-pane-fill-rounded pane +ask-pane-shadow+ +ask-pane-shadow+
                           pane-width pane-height +ask-pane-radius+ shadow-ink)
    (ask-pane-fill-rounded pane 0 0 width height +ask-pane-radius+ card-bg)
    (ask-pane-stroke-rounded pane 0 0 width height +ask-pane-radius+ border-ink)
    (dolist (row (ask-pane-field-rows pane))
      (destructuring-bind (index x y row-width row-height) row
        (let* ((field (ask-form-field form index))
               (focused (= index (ask-form-index form)))
               (boolean (eq (ask-type-kind (ask-field-type field)) :boolean))
               (value-x (+ x +ask-pane-value-x+))
               (box-x1 (- value-x 6))
               (box-x2 (+ x row-width))
               (box-y1 (- y 4))
               (box-y2 (- (+ y row-height) 4))
               (baseline (ask-pane-baseline pane text-style box-y1
                                            (- box-y2 box-y1)))
               (text (ask-pane-fit-text
                      pane (or (ask-field-prompt-text field) "")
                      (max 0 (- box-x1 x 10))
                      :text-style text-style))
               (value (ask-pane-fit-text
                       pane (if boolean "" (or (ask-field-current-value field) ""))
                       (max 0 (- box-x2 value-x 6))
                       :text-style text-style)))
          (eikonal.clim:draw-text* pane text x baseline
                                   :text-style text-style :ink foreground)
          ;; 值输入区：未聚焦用浅表面 + 细边，聚焦换成强调色边。
          (ask-pane-fill-rounded pane box-x1 box-y1 box-x2 box-y2 6
                                 (if focused focus-bg field-bg))
          (ask-pane-stroke-rounded pane box-x1 box-y1 box-x2 box-y2 6
                                   (if focused focus-ink border-ink))
          (if boolean
              (let* ((box 16)
                     (bx (+ box-x1 10))
                     (by (+ box-y1 (round (- (- box-y2 box-y1) box) 2)))
                     (on (ask-field-current-value field)))
                (ask-pane-fill-rounded pane bx by (+ bx box) (+ by box) 4
                                       (if on focus-ink field-bg))
                (ask-pane-stroke-rounded pane bx by (+ bx box) (+ by box) 4
                                         (if on focus-ink (if focused focus-ink border-ink)))
                (when on
                  (eikonal.editor.base:draw-ui-icon
                   pane :check (+ bx 2) (+ by 2) (- box 4) :ink card-bg)))
              (progn
                (eikonal.clim:draw-text* pane value value-x
                                         baseline
                                         :text-style text-style :ink foreground)
                (when focused
                  ;; 只对文本字段画插入点；IME 锚点也只跟随当前字段。
                  (let* ((caret-x (ask-pane-field-caret-x pane row))
                         (caret-top (+ box-y1 5))
                         (caret-height (max 4 (- box-y2 box-y1 10))))
                    (eikonal.clim:draw-line* pane caret-x caret-top
                                             caret-x (+ caret-top caret-height)
                                             :ink focus-ink)
                    ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                    (ignore-errors
                      (note-frame-ime-anchor pane caret-x caret-top 2 caret-height))
                    ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                    (ignore-errors
                      (let ((port (eikonal.clim:port pane)))
                        (when port
                          (eikonal.clim:note-text-input-position
                           port pane caret-x caret-top 2 caret-height)))))))))))
    ;; 错误行：第一个错误字段的 message。
    (let ((invalid (ask-form-invalid form)))
      (when invalid
        (let* ((field (loop for f across (ask-form-field-vector form)
                            when (ask-field-error f) return f))
               (message (and field (format nil "~a: ~a"
                                           (ask-field-name field)
                                           (ask-field-error field)))))
          (when message
            (eikonal.clim:draw-text*
             pane (ask-pane-fit-text pane message
                                     (- width (* 2 +ask-pane-pad+))
                                     :text-style text-style)
             +ask-pane-pad+
             (- height +ask-pane-button-height+ (* 2 +ask-pane-pad+))
             :text-style text-style
             :ink error-ink)))))
    ;; 底部提示 + OK / Cancel
    (let* ((buttons (ask-pane-button-rects pane))
           (ok (first buttons))
           (hint "Enter 提交   Esc 取消")
           (hint-baseline (ask-pane-baseline pane text-style
                                            (third ok) +ask-pane-button-height+)))
      (eikonal.clim:draw-text*
       pane (ask-pane-fit-text
             pane hint (max 0 (- (second ok) +ask-pane-pad+ 12))
             :text-style text-style)
       +ask-pane-pad+ hint-baseline :text-style text-style :ink muted-ink)
      (dolist (rect buttons)
      (destructuring-bind (kind x1 y1 x2 y2) rect
        (let* ((primary (eq kind :ok))
               (label (if primary "OK" "Cancel"))
               (label-style (if primary bold-style text-style))
               (fill (if primary focus-ink field-bg))
               (edge (if primary focus-ink border-ink))
               (ink (if primary card-bg foreground))
               ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
               (label-width (or (ignore-errors
                                  (eikonal.clim:stream-string-width
                                   pane label :text-style label-style))
                                0))
               (baseline (ask-pane-baseline pane label-style y1
                                            (- y2 y1))))
          (ask-pane-fill-rounded pane x1 y1 x2 y2 6 fill)
          (ask-pane-stroke-rounded pane x1 y1 x2 y2 6 edge)
          (eikonal.clim:draw-text* pane label
                                   (+ x1 (max 4 (round (- (- x2 x1) label-width) 2)))
                                   baseline
                                   :text-style label-style :ink ink)))))))

(defun ask-pane-display (frame pane)
  "ASK-PANE 的 display-function。自定义 displayer 仍可整张接管（兼容路径）。"
  (declare (ignore frame))
  (let ((state (ask-pane-state pane)))
    (if (ask-pane-state-displayer state)
        (funcall (ask-pane-state-displayer state) pane state)
        (ask-pane-draw pane state))))

;;; ---------------------------------------------------------------------------
;;; F3.3：输入（port 线程只排队，frame 线程改表单）
;;; ---------------------------------------------------------------------------

(defun ask-pane-key-press (state event)
  "把一次 key-press 翻译成 ASK-FORM 编辑动作。"
  (let* ((form (ask-pane-state-form state))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (name (ignore-errors (eikonal.clim:keyboard-event-key-name event)))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (character (ignore-errors (eikonal.clim:keyboard-event-character event)))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (modifiers (ignore-errors (eikonal.clim:event-modifier-state event)))
         (shift (and modifiers (logtest modifiers eikonal.clim:+shift-key+)))
         (meta (and modifiers (logtest modifiers eikonal.clim:+meta-key+)))
         (named (and name (string-upcase (symbol-name name)))))
    (cond
      ((member named '("RETURN" "ENTER" "KP-ENTER" "LINEFEED") :test #'string=)
       (ask-pane-finish state))
      ((member named '("ESCAPE" "ABORT") :test #'string=)
       (ask-pane-finish state :cancel t))
      ((member named '("ISO-LEFT-TAB" "BACKTAB") :test #'string=)
       (ask-form-previous-field form))
      ((string= named "TAB")
       ;; SDL 的 Tab 在合成事件里带 SHIFT 位（X11 的真 Shift-Tab 走
       ;; ISO_Left_Tab），这里以 key-name 为准：TAB 一律下一个。
       (ask-form-next-field form))
      ((and meta (string= named "N"))
       (ask-form-next-field form))
      ((and meta (string= named "P"))
       (ask-form-previous-field form))
      ((string= named "BACKSPACE")
       (ask-form-backspace form))
      ((string= named "DELETE")
       (ask-form-delete form))
      ((string= named "LEFT")
       (ask-form-move-caret form :left))
      ((string= named "RIGHT")
       (ask-form-move-caret form :right))
      ((and character
            (not (member character '(#\Tab #\Return #\Newline #\Backspace #\Rubout))))
       (ask-form-insert-character form character))
      (t nil))
    (unless (ask-pane-state-done state)
      (ask-pane-refresh state))))

(defun ask-pane-pointer-press (state event)
  "点击：字段行 → 字段焦点；OK/Cancel → 提交/取消。"
  (let* ((pane (ask-pane-state-pane state))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (x (ignore-errors (eikonal.clim:pointer-event-x event)))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (y (ignore-errors (eikonal.clim:pointer-event-y event))))
    (when (and x y)
      (let ((button (loop for rect in (ask-pane-button-rects pane)
                          when (destructuring-bind (kind x1 y1 x2 y2) rect
                                 (declare (ignore kind))
                                 (and (<= x1 x) (< x x2) (<= y1 y) (< y y2)))
                            return (first rect))))
        (cond
          ((eq button :ok) (ask-pane-finish state))
          ((eq button :cancel) (ask-pane-finish state :cancel t))
          (t
           (let ((row (loop for row in (ask-pane-field-rows pane)
                            when (destructuring-bind (index x1 y1 x2 y2) row
                                   (declare (ignore index))
                                   (and (<= x1 x) (< x x2) (<= y1 y) (< y y2)))
                              return row)))
             (when row
               (ask-form-goto-field (ask-pane-state-form state) (first row))
               (ask-pane-refresh state)))))))))

(defmethod eikonal.clim:dispatch-event ((pane ask-pane) event)
  "键事件在 port 线程到达；转成 frame 线程的 function event 再改表单。

ASK-PANE 的 port focus 是它自己，SDL 键盘事件会走到这里。直接在 port 线程改
GUI/表单会和重画竞态，所以只排队；`QUEUE-FUNCTION-EVENT` 由 frame 命令循环执行。
"
  (if (typep event '(or eikonal.clim:key-press-event
                       eikonal.clim:pointer-button-press-event))
      (let* ((state (ask-pane-state pane))
             (frame (ask-pane-state-frame state))
             (sheet (eikonal.clim:frame-top-level-sheet frame)))
        (eikonal.clim:queue-function-event
         sheet
         (lambda () (ask-pane-handle-event state event)))
        nil)
      (call-next-method)))

(defun ask-pane-handle-event (state event)
  (cond
    ((typep event 'eikonal.clim:key-press-event)
     (ask-pane-key-press state event))
    ((typep event 'eikonal.clim:pointer-button-press-event)
     (ask-pane-pointer-press state event))
    (t nil)))

(defun ask-pane (fields &key callback timeout enforce-validation style displayer rows
                       (focus-kind :ask-pane))
  "Open FIELDS in a non-blocking accept-values-pane; return its state.

The pane is adopted into the rack above the minibuffer (same host as the M-x
overlay), so the frame command loop keeps running.  FIELDS use the ASK-FIELDS
plist format; CALLBACK receives (result cancelled invalid) when OK/Cancel is
pressed.  Use ASK-PANE-RESULT / ASK-PANE-CANCELLED to poll, or ASK-PANE-SUBMIT
to drive it programmatically.
"
  (let* ((frame eikonal.clim:*application-frame*)
         (port (eikonal.clim:port frame))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (previous-focus (and port (ignore-errors
                                     (eikonal.clim:port-keyboard-input-focus port))))
         (parent (extended-command-overlay-parent frame)))
    (unless parent
      (error "ASK-PANE: no rack above the minibuffer"))
    (let* ((state (%make-ask-pane-state :frame frame
                                        :fields fields
                                        :form (make-ask-form fields)
                                        :callback callback
                                        :enforce-validation enforce-validation
                                        :style style
                                        :displayer displayer))
           (pane (eikonal.clim:make-pane 'ask-pane
                                         :state state
                                         :display-function 'ask-pane-display
                                         :width 420 :height 140)))
      (setf (ask-pane-state-pane state) pane)
      (eikonal.clim:sheet-adopt-child parent pane)
      ;; 位置照 SMEX 浮层那一套：横向居中、纵向压在 info 行 + 迷你缓冲之上。
      ;; 不这样做的话 (24,24) 会把它钉在窗口左上角（2026-12-10 实测），
      ;; 和「迷你缓冲上方」的注释对不上。
      (let* ((window-width (round (eikonal.clim:bounding-rectangle-width parent)))
             (window-height (round (eikonal.clim:bounding-rectangle-height parent)))
             (width (min 560 window-width))
             ;; 高度按字段数估：一行提示 + 每个字段一行 + 一行 OK/Cancel。
             ;; 以前固定 140，内容只有两行，多出来的空高把底边推进聊天输入卡片里
             ;; （2026-12-10 截图：OK/Cancel 压在「Enter 发送」那行上）。
             (height (min (- window-height 80)
                          (+ 56 (* 34 (max 1 (or rows (length fields)))))))
             ;; 底边让开底栏 + 聊天状态行 + 输入卡片（那两块属于聊天列，不是 frame
             ;; 的底栏，光让 info 行 + 迷你缓冲不够）。
             (gap (overlay-bottom-gap))
             (x (max 0 (round (- window-width width) 2)))
             (y (max 0 (- window-height height gap))))
        (eikonal.clim:resize-sheet pane width height)
        (eikonal.clim:move-sheet pane x y))
      (eikonal.clim:raise-sheet pane)
      ;; 先登记浮层（caret-shown-p 立即看到 modal），再装 binding；打开前 port
      ;; focus 在函数入口就捕获了，不会被 raise/redisplay 影响。
      (open-overlay frame :ask-pane :pane pane :modal t)
      (ask-pane-focus-open state fields pane :kind focus-kind
                           :restore-target previous-focus)
      (ask-pane-refresh state)
      (when timeout
        (eikonal.clim:schedule-function-event
         (eikonal.clim:frame-top-level-sheet frame)
         (lambda () (ask-pane-finish state :cancel t))
         timeout))
      state)))

(defun ask-pane-submit (state &key cancel)
  "Submit CANCEL or OK from any thread by scheduling it on the frame thread."
  (eikonal.clim:queue-function-event
   (eikonal.clim:frame-top-level-sheet (ask-pane-state-frame state))
   (lambda () (ask-pane-finish state :cancel cancel)))
  state)

(defun overlay-bottom-gap ()
  "浮层底边该让开多少：info 行 + 迷你缓冲 + 聊天状态行 + 输入卡片。

    那两块（状态行 + 输入卡片）属于聊天列，不是 frame 的底栏；只让底栏的话
    OK/Cancel 会压在「Enter 发送」那行上（2026-12-10 实测）。"
  (+ (* 2 (ui-bottom-bar-height))
     *chat-status-height*
     *chat-input-height*
     (design-px base:+space-2+)))

(defun ask-pane-close (state)
  "Close STATE's pane **without** running its callback.

Used when the answer comes from the pane's own displayer (clickable options)
rather than the OK/Cancel path: the caller has already recorded the answer, so
this only disowns the pane, closes the overlay and restores keyboard focus.
"
  (when (and state (not (ask-pane-state-done state)))
    (setf (ask-pane-state-done state) t)
    (with-noted-errors () (close-overlay (ask-pane-state-frame state) :ask-pane))
    (with-noted-errors () (ask-pane-focus-close state))
    (with-noted-errors ()
      (let* ((pane (ask-pane-state-pane state))
             (parent (and pane (eikonal.clim:sheet-parent pane))))
        (when parent
          (eikonal.clim:sheet-disown-child parent pane))))
    state))
