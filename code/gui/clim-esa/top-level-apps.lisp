;;; 顶层 app：frame 内恰有一个 Chat app 与一个 Editor app。
;;;
;;; APP1（见 documentation/tasks/APP1-chat-editor-apps.md）：聊天列和编辑区不是两个互斥
;;; 的视图，而是两个可以同时显示的单例 app。这里只做逻辑对象与所有权收口，不新增
;;; CLIM frame、不拆进程，也不引入 `frame-active-app` 那种二选一状态。
;;;
;;; 兼容访问器（FRAME-CHAT-*, FRAME-TABS, FRAME-EDITOR-* 等）仍留在 frame 上，但只是
;;; 委托到 app 对象；frame 自己只保留命令循环、焦点管理器、补全、提问队列、编辑器
;;; bridge、布局行和窗口几何等共享服务。
(cl:in-package #:eikonal.editor.base)

(defclass top-level-app ()
  ((frame :initarg :frame :reader app-frame
          :documentation "持有这个 app 的 Eikonal frame。")
   (kind :initarg :kind :initform nil :reader app-kind
         :documentation ":CHAT 或 :EDITOR。")
   (root-pane :initarg :root-pane :initform nil :accessor app-root-pane
              :documentation "这个 app 的根窗格；隐藏时不销毁。")
   (visible-p :initarg :visible-p :initform nil :accessor app-visible-p
              :documentation "app 当前是否展开/显示；两个 app 可以同时为真。")
   (focus-memory :initarg :focus-memory :initform nil :accessor app-focus-memory
                 :documentation "最近一次属于这个 app 的焦点：Chat 记输入框/转录区，
Editor 记活动窗格；隐藏/切换不丢。"))
  (:documentation
   "frame 内单例顶层功能域的公共父类。Chat 与 Editor 各一个实例。"))

(defclass chat-app (top-level-app)
  (;; 面板内容与会话。
   (chat-session :accessor app-chat-session :initform nil)
   (chat-buffer-scroller :accessor app-chat-buffer-scroller :initform nil)
   (chat-transcript-surface-pane :accessor app-chat-transcript-surface-pane
                                 :initform nil)
   (chat-transcript-surface-session :accessor app-chat-transcript-surface-session
                                     :initform nil)
   (chat-transcript-surface-active-p :accessor app-chat-transcript-surface-active-p
                                     :initform nil)
   (chat-transcript-surface-old-command-table
    :accessor app-chat-transcript-surface-old-command-table :initform nil)
   (ai-status-bar :accessor app-ai-status-bar :initform nil)
   (chat-status :accessor app-chat-status :initform nil)
   (chat-clock-thread :accessor app-chat-clock-thread :initform nil)
   (chat-clock-token :accessor app-chat-clock-token :initform 0)
   (chat-input :accessor app-chat-input :initform nil)
   (chat-composer :accessor app-chat-composer :initform nil)
   (chat-input-buffer :accessor app-chat-input-buffer :initform nil)
   (chat-input-intent :accessor app-chat-input-intent :initform nil)
   (chat-input-intent-draft :accessor app-chat-input-intent-draft :initform nil)
   (chat-input-drafts :accessor app-chat-input-drafts
                      :initform (make-hash-table :test #'eq))
   (chat-composer-expanded-p :accessor app-chat-composer-expanded-p :initform t)
   (chat-status-cache :accessor app-chat-status-cache :initform nil)
   (chat-task-bar-signature :accessor app-chat-task-bar-signature :initform nil)
   (chat-refresh-queued :accessor app-chat-refresh-queued :initform nil)
   (chat-pane-lock :accessor app-chat-pane-lock
                   :initform (eikonal.clim.sys:make-lock "eikonal chat panel"))
   (chat-ui-lock :reader app-chat-ui-lock
                 :initform (eikonal.clim.sys:make-lock "eikonal chat ui"))
   (chat-overlays :accessor app-chat-overlays :initform '())
   (chat-live-reasoning-seen :accessor app-chat-live-reasoning-seen :initform nil)
   (chat-live-pane :accessor app-chat-live-pane :initform nil)
   (chat-live-shown-p :accessor app-chat-live-shown-p :initform nil)
   (chat-live-refresh-queued :accessor app-chat-live-refresh-queued :initform nil)
   (chat-caret-activity-at :accessor app-chat-caret-activity-at :initform 0)
   (chat-transcript-document :accessor app-chat-transcript-document :initform nil)
   (chat-transcript-document-session
    :accessor app-chat-transcript-document-session :initform nil)
   ;; 当前聊天焦点。APP-FOCUS-MEMORY 记最近一次 :INPUT/:TRANSCRIPT，隐藏时清空当前
   ;; 焦点也不会丢掉它。
   (chat-focus :accessor app-chat-focus :initform nil)
   (question-focus :accessor app-question-focus :initform nil)
   ;; 聊天列自己的窗格与几何。
   (chat-rack :accessor app-chat-rack :initform nil)
   (chat-slot :accessor app-chat-slot :initform nil)
   (chat-content-width :accessor app-chat-content-width :initform nil)
   (chat-column-width :accessor app-chat-column-width :initform nil)
   (chat-info :accessor app-chat-info :initform nil)
   (chat-info-slot :accessor app-chat-info-slot :initform nil)
   (chat-layout-column :accessor app-chat-layout-column :initform nil))
  (:default-initargs :kind :chat)
  (:documentation "聊天 app：多会话、输入卡片、转录区、聊天浮层与聊天列几何。"))

(defclass editor-app (top-level-app)
  (;; 主编辑窗格与分窗。
   (split-rack :accessor app-split-rack :initform nil)
   (first-window-group :accessor app-first-window-group :initform nil)
   (main-surface-pane :accessor app-main-surface-pane :initform nil)
   (main-surface-session :accessor app-main-surface-session :initform nil)
   (main-surface-old-window :accessor app-main-surface-old-window :initform nil)
   (main-surface-old-command-table
    :accessor app-main-surface-old-command-table :initform nil)
   (main-surface-auto-p :accessor app-main-surface-auto-p :initform t)
   (main-surface-fallback-buffer :accessor app-main-surface-fallback-buffer
                                  :initform nil)
   (main-surface-tree-document :accessor app-main-surface-tree-document :initform nil)
   (main-surface-original-buffer :accessor app-main-surface-original-buffer
                                 :initform nil)
   (main-surface-line-view-p :accessor app-main-surface-line-view-p :initform nil)
   (main-surface-original-session :accessor app-main-surface-original-session
                                  :initform nil)
   (main-surface-extra-panes :accessor app-main-surface-extra-panes :initform nil)
   ;; 编辑器根、标签与辅助页。
   (editor-column :accessor app-editor-column :initform nil)
   (tab-bar :accessor app-tab-bar :initform nil)
   (tabs :accessor app-tabs :initform '())
   (tab-history :accessor app-tab-history :initform '())
   (tab-counter :accessor app-tab-counter :initform 0)
   (detail-pane :accessor app-detail-pane :initform nil)
   (detail-source :accessor app-detail-source :initform nil)
   (editor-info :accessor app-editor-info :initform nil)
   (editor-info-slot :accessor app-editor-info-slot :initform nil)
   ;; 不是标签的辅助 buffer；正常标签顺序由 TABS 管。
   (buffer-order :accessor app-buffer-order :initform '()))
  (:default-initargs :kind :editor)
  (:documentation "编辑 app：多标签、多分窗、当前编辑页与标签/编辑区 chrome。"))

(defun ensure-top-level-apps (frame)
  "创建 FRAME 的两个 app 单例；已经存在就返回原来的实例。"
  (unless (frame-chat-app frame)
    (make-instance 'chat-app :frame frame :visible-p t))
  (unless (frame-editor-app frame)
    (make-instance 'editor-app :frame frame :visible-p nil))
  (values (frame-chat-app frame) (frame-editor-app frame)))

(defmethod initialize-instance :after ((app top-level-app) &key frame &allow-other-keys)
  "把一个 app 注册到它的 frame；每类 app 每个 frame 只允许一个。"
  (when frame
    (unless (typep frame 'eikonal)
      (error "顶层 app 必须属于 Eikonal frame：~s" frame))
    (let* ((slot (if (typep app 'chat-app) 'chat-app 'editor-app))
           (existing (slot-value frame slot)))
      (when existing
        (error "Eikonal frame ~s 已经有~a app，不能创建第二个。"
               (eikonal.clim:frame-name frame)
               (if (eq slot 'chat-app) " Chat" " Editor")))
      (setf (slot-value frame slot) app)))
  app)

(defmethod initialize-instance :after ((frame eikonal) &key)
  "frame 建好后立刻持有两个 app 单例；这发生在 :panes 生成之前。"
  (ensure-top-level-apps frame)
  frame)

;;; ---------------------------------------------------------------------------
;;; frame 兼容访问器：状态值委托到 app 对象
;;; ---------------------------------------------------------------------------

(defmacro define-frame-app-accessor (frame-accessor app-accessor app-getter
                                     &key reader-only)
  "把 FRAME-ACCESSOR 委托给 app 的 APP-ACCESSOR。"
  `(progn
     (defmethod ,frame-accessor ((frame eikonal))
       (,app-accessor (,app-getter frame)))
     ,@(unless reader-only
         `((defmethod (setf ,frame-accessor) (value (frame eikonal))
             (setf (,app-accessor (,app-getter frame)) value))))))

(define-frame-app-accessor frame-chat-visible-p app-visible-p frame-chat-app)
(define-frame-app-accessor frame-editor-visible-p app-visible-p frame-editor-app)
(define-frame-app-accessor frame-chat-focus app-chat-focus frame-chat-app)

;; 写聊天焦点时顺手记住最近一次非空焦点；隐藏时清空当前焦点但保留记忆。
;; 放在 app 槽的 writer 上，frame 兼容访问器与直接写 app 都走同一处。
(defmethod (setf app-chat-focus) :after (value (app chat-app))
  (when value
    (setf (app-focus-memory app) value)))

(define-frame-app-accessor frame-chat-session app-chat-session frame-chat-app)
(define-frame-app-accessor frame-chat-buffer-scroller app-chat-buffer-scroller frame-chat-app)
(define-frame-app-accessor frame-chat-transcript-surface-pane
    app-chat-transcript-surface-pane frame-chat-app)
(define-frame-app-accessor frame-chat-transcript-surface-session
    app-chat-transcript-surface-session frame-chat-app)
(define-frame-app-accessor frame-chat-transcript-surface-active-p
    app-chat-transcript-surface-active-p frame-chat-app)
(define-frame-app-accessor frame-chat-transcript-surface-old-command-table
    app-chat-transcript-surface-old-command-table frame-chat-app)
(define-frame-app-accessor frame-ai-status-bar app-ai-status-bar frame-chat-app)
(define-frame-app-accessor frame-chat-status app-chat-status frame-chat-app)
(define-frame-app-accessor frame-chat-clock-thread app-chat-clock-thread frame-chat-app)
(define-frame-app-accessor frame-chat-clock-token app-chat-clock-token frame-chat-app)
(define-frame-app-accessor frame-chat-input app-chat-input frame-chat-app)
(define-frame-app-accessor frame-chat-composer app-chat-composer frame-chat-app)
(define-frame-app-accessor frame-chat-input-buffer app-chat-input-buffer frame-chat-app)
(define-frame-app-accessor frame-chat-input-intent app-chat-input-intent frame-chat-app)
(define-frame-app-accessor frame-chat-input-intent-draft
    app-chat-input-intent-draft frame-chat-app)
(define-frame-app-accessor frame-chat-input-drafts app-chat-input-drafts frame-chat-app)
(define-frame-app-accessor frame-chat-composer-expanded-p
    app-chat-composer-expanded-p frame-chat-app)
(define-frame-app-accessor frame-chat-status-cache app-chat-status-cache frame-chat-app)
(define-frame-app-accessor frame-chat-task-bar-signature
    app-chat-task-bar-signature frame-chat-app)
(define-frame-app-accessor frame-chat-refresh-queued app-chat-refresh-queued frame-chat-app)
(define-frame-app-accessor frame-chat-pane-lock app-chat-pane-lock frame-chat-app)
(define-frame-app-accessor frame-chat-ui-lock app-chat-ui-lock frame-chat-app
    :reader-only t)
(define-frame-app-accessor frame-chat-overlays app-chat-overlays frame-chat-app)
(define-frame-app-accessor frame-chat-live-reasoning-seen
    app-chat-live-reasoning-seen frame-chat-app)
(define-frame-app-accessor frame-chat-live-pane app-chat-live-pane frame-chat-app)
(define-frame-app-accessor frame-chat-live-shown-p app-chat-live-shown-p frame-chat-app)
(define-frame-app-accessor frame-chat-live-refresh-queued
    app-chat-live-refresh-queued frame-chat-app)
(define-frame-app-accessor frame-chat-caret-activity-at
    app-chat-caret-activity-at frame-chat-app)
(define-frame-app-accessor frame-chat-transcript-document
    app-chat-transcript-document frame-chat-app)
(define-frame-app-accessor frame-chat-transcript-document-session
    app-chat-transcript-document-session frame-chat-app)
(define-frame-app-accessor frame-question-focus app-question-focus frame-chat-app)
(define-frame-app-accessor frame-chat-rack app-chat-rack frame-chat-app)
(define-frame-app-accessor frame-chat-slot app-chat-slot frame-chat-app)
(define-frame-app-accessor frame-chat-content-width app-chat-content-width frame-chat-app)
(define-frame-app-accessor frame-chat-column-width app-chat-column-width frame-chat-app)
(define-frame-app-accessor frame-chat-info app-chat-info frame-chat-app)
(define-frame-app-accessor frame-chat-info-slot app-chat-info-slot frame-chat-app)
(define-frame-app-accessor frame-chat-layout-column app-chat-layout-column frame-chat-app)

(define-frame-app-accessor frame-split-rack app-split-rack frame-editor-app)
(define-frame-app-accessor frame-first-window-group app-first-window-group frame-editor-app)
(define-frame-app-accessor frame-main-surface-pane app-main-surface-pane frame-editor-app)
(define-frame-app-accessor frame-main-surface-session app-main-surface-session frame-editor-app)
(define-frame-app-accessor frame-main-surface-old-window
    app-main-surface-old-window frame-editor-app)
(define-frame-app-accessor frame-main-surface-old-command-table
    app-main-surface-old-command-table frame-editor-app)
(define-frame-app-accessor frame-main-surface-auto-p app-main-surface-auto-p frame-editor-app)
(define-frame-app-accessor frame-main-surface-fallback-buffer
    app-main-surface-fallback-buffer frame-editor-app)
(define-frame-app-accessor frame-main-surface-tree-document
    app-main-surface-tree-document frame-editor-app)
(define-frame-app-accessor frame-main-surface-original-buffer
    app-main-surface-original-buffer frame-editor-app)
(define-frame-app-accessor frame-main-surface-line-view-p
    app-main-surface-line-view-p frame-editor-app)
(define-frame-app-accessor frame-main-surface-original-session
    app-main-surface-original-session frame-editor-app)
(define-frame-app-accessor frame-main-surface-extra-panes
    app-main-surface-extra-panes frame-editor-app)
(define-frame-app-accessor frame-editor-column app-editor-column frame-editor-app)
(define-frame-app-accessor frame-tab-bar app-tab-bar frame-editor-app)
(define-frame-app-accessor frame-tabs app-tabs frame-editor-app)
(define-frame-app-accessor frame-tab-history app-tab-history frame-editor-app)
(define-frame-app-accessor frame-tab-counter app-tab-counter frame-editor-app)
(define-frame-app-accessor frame-detail-pane app-detail-pane frame-editor-app)
(define-frame-app-accessor frame-detail-source app-detail-source frame-editor-app)
(define-frame-app-accessor frame-editor-info app-editor-info frame-editor-app)
(define-frame-app-accessor frame-editor-info-slot app-editor-info-slot frame-editor-app)
(define-frame-app-accessor frame-buffer-order app-buffer-order frame-editor-app)

(defun remember-editor-focus (frame)
  "把当前编辑窗格记进 Editor app 的焦点记忆。"
  (when (typep frame 'eikonal)
    (let ((app (frame-editor-app frame)))
      (when app
        (setf (app-focus-memory app)
              (or (and (fboundp 'editor-window)
                       (with-noted-errors () (editor-window frame)))
                  (app-main-surface-pane app))))))
  frame)
