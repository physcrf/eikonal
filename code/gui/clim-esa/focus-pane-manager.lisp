;;; focus-pane-manager.lisp --- FM2 S2：GUI frame 的 pane 级焦点管理器。
;;;
;;; 每个 GUI frame 懒建一个 EIKONAL.FOCUS:FOCUS-MANAGER：
;;;   * root context = frame（kind :frame）；
;;;   * 每个 document-surface-pane 一个 context（kind :pane），保存 caret location；
;;;   * active context 就是 frame-main-surface-pane 对应的那块。
;;;
;;; 切换 pane 走 FOCUS-ACTIVATE（窗口/pane 语义），历史用 manager 的 history；
;;; modal 层级仍由各 FOCUS-FRAME 自己的 binding-stack 负责（S3 仍待接线）。
;;; 窗口树变化（split/close）后用 FOCUS-SYNC-TREE 清理悬空 pane。
;;;
;;; caret 的真相仍是 SESSION 的 view-state；manager 只保存不可变 location 快照。
;;; 恢复时把 context 的 location 写回 SESSION-SET-CARET——光标因此真的回到 pane
;;; 上次的位置（A -> B -> A）。

(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; cursor 解析与快照
;;; ---------------------------------------------------------------------------

(defun %frame-focus-pane-cursor (pane)
  (let ((session (and (typep pane 'document-surface-pane)
                      (document-surface-session pane))))
    (and session (eikonal.base:session-focus-cursor session))))

(defun %frame-focus-pane-location (pane)
  "PANE 的保存位置：session cursor 的 location（UC1.3/UC2 的唯一指针）。

旧路径读 view-state-caret；isearch 这类直接 preview/commit cursor 的命令不会同步
view-state，manager 快照因此会落后（accept 后把 caret 恢复成搜索起点）。现在以
live cursor 为准，view-state 只在没有 cursor 的 headless 路径兜底。"
  (let* ((session (and (typep pane 'document-surface-pane)
                       (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session)))
         (cursor (%frame-focus-pane-cursor pane))
         (caret (or (and cursor
                         (eikonal.focus:cursor-location cursor)
                         (eikonal.focus:location-position
                          (eikonal.focus:cursor-location cursor)))
                    (and session
                         (eikonal.base:view-state-caret
                          (eikonal.base:session-view-state session))))))
    (when (and document caret)
      ;; FM2 CE1：pane 保存的位置也走位置派生 scope（表格/公式），不写死 document。
      (let* ((state (eikonal.base:session-view-state session))
             ; swallow-ok: pane 焦点查询/刷新回落；焦点暂时不可用但命令循环继续
             (position (or (ignore-errors
                             (eikonal.document:document-position-canonical
                              document caret))
                           caret))
             (navigable (eikonal.base:document-navigable-at
                         document position :view-state state)))
        (eikonal.focus:make-location
         :navigable navigable
         :position position
         :revision (eikonal.focus:navigable-revision navigable))))))

(defun %frame-focus-cursor-resolver (frame)
  (lambda (cursor-id)
    ; swallow-ok: pane 焦点查询/刷新回落；焦点暂时不可用但命令循环继续
    (loop for pane in (ignore-errors
                        (eikonal.clim.esa.frame:windows frame))
          for cursor = (%frame-focus-pane-cursor pane)
          when (and cursor (eq cursor-id (eikonal.focus:cursor-id cursor)))
            return cursor)))

(defun frame-focus-manager (frame)
  "FRAME 的 pane 级 FOCUS-MANAGER；懒建并注册 frame root / cursor resolver。"
  (let ((manager (eikonal.editor.base::%frame-focus-ensure-manager frame)))
    (unless (eikonal.focus:focus-manager-cursor-resolver manager)
      (setf (eikonal.focus:focus-manager-cursor-resolver manager)
            (%frame-focus-cursor-resolver frame)))
    manager))

;;; ---------------------------------------------------------------------------
;;; pane context 注册/刷新
;;; ---------------------------------------------------------------------------

(defun %frame-focus-cursor-selection (cursor)
  "CURSOR 的 (anchor . marks) 快照；没有 cursor 时 NIL。"
  (and cursor
       (or (eikonal.focus:cursor-anchor cursor)
           (eikonal.focus:cursor-marks cursor))
       (cons (eikonal.focus:cursor-anchor cursor)
             (copy-list (eikonal.focus:cursor-marks cursor)))))

(defun %frame-focus-cursor-goal (cursor)
  "CURSOR 的纵向 goal；非 text-cursor 返回 NIL。"
  (and cursor
       (typep cursor 'eikonal.focus:text-cursor)
       (eikonal.focus:text-cursor-goal cursor)))

(defun frame-focus-register-pane (frame pane)
  "注册（或刷新）PANE 在 FRAME manager 里的保存位置；返回 context。

UC2：leaf 保存的不只是 location——选区活动标志和纵向 goal 也跟着 cursor 走；
A→B→A / 分窗切换才可能完整恢复。"
  (when (and frame (typep pane 'document-surface-pane))
    (let* ((manager (frame-focus-manager frame))
           (context (eikonal.focus:focus-manager-context manager pane))
           (cursor (%frame-focus-pane-cursor pane))
           (location (%frame-focus-pane-location pane))
           (selection (%frame-focus-cursor-selection cursor))
           (selection-active-p (and cursor
                                    (eikonal.focus:cursor-selection-active-p
                                     cursor)))
           (goal (%frame-focus-cursor-goal cursor)))
      (cond
        (context
         (setf (eikonal.focus:focus-context-cursor-id context)
               (and cursor (eikonal.focus:cursor-id cursor)))
         (when location
           ;; 子环境快照也要跟 live cursor 对齐：document 的
           ;; NAVIGABLE-RESTORE-FOCUS-STATE 用这份 opaque state 恢复位置，
           ;; 只写 LOCATION 会在 focus-leave 时把 caret 拉回旧 state。
           (setf (eikonal.focus:focus-context-location context) location
                 (eikonal.focus:focus-context-focus-state context)
                 (eikonal.focus:navigable-focus-state
                  (eikonal.focus:location-navigable location)
                  (eikonal.focus:location-position location))))
         (setf (eikonal.focus:focus-context-selection context) selection
               (eikonal.focus:focus-context-selection-active-p context)
               (and selection-active-p t)
               (eikonal.focus:focus-context-goal context) goal)
         context)
        (t
         (setf context
               (eikonal.focus:make-focus-context
                :id pane
                :kind :pane
                :parent-id frame
                :cursor-id (and cursor (eikonal.focus:cursor-id cursor))
                :location location
                :focus-state (and location
                                  (eikonal.focus:navigable-focus-state
                                   (eikonal.focus:location-navigable location)
                                   (eikonal.focus:location-position location)))
                :selection selection
                :selection-active-p (and selection-active-p t)
                :goal goal
                :event-target pane
                :binding-kind :editor))
         (eikonal.focus:focus-register-context manager context)
         context)))))

(defun frame-focus-refresh-panes (frame)
  "把所有 live pane 的 caret 快照刷新进 manager（GUI 直写 caret 的兜底）。"
  (when frame
    (let ((manager (eikonal.editor.base::frame-focus-manager frame)))
      (when manager
        ; swallow-ok: pane 焦点查询/刷新回落；焦点暂时不可用但命令循环继续
        (dolist (pane (ignore-errors (eikonal.clim.esa.frame:windows frame)))
          (frame-focus-register-pane frame pane))))))

;;; ---------------------------------------------------------------------------
;;; 激活 / 同步树
;;; ---------------------------------------------------------------------------

(defun frame-focus-activate-pane (frame pane)
  "把 PANE 激活成 FRAME 的唯一 active context；恢复它保存的 caret/选区/goal。
manager 的 history 记 pane 切换（连续同 pane 去重）。返回 PANE。"
  (when (and frame (typep pane 'document-surface-pane)
             ; swallow-ok: pane 焦点查询/刷新回落；焦点暂时不可用但命令循环继续
             (member pane (ignore-errors (eikonal.clim.esa.frame:windows frame))
                     :test #'eq))
    (frame-focus-register-pane frame pane)
    (frame-focus-refresh-panes frame)
    (let* ((manager (frame-focus-manager frame))
           (context (eikonal.focus:focus-manager-context manager pane)))
      (eikonal.focus:focus-activate manager pane)
      ;; manager 恢复的 location 写回 session caret（光标真的回到旧位置）。
      ;; UC2：选区和 goal 已由 FOCUS-RESTORE-CONTEXT 写回 live cursor；这里用
      ;; 恢复后的 location（可能被 clamp），不再用激活前的旧快照。
      (let ((session (document-surface-session pane))
            (location (and context
                           (eikonal.focus:focus-context-location context))))
        (when (and session location)
          (with-noted-errors ()
            (eikonal.base:session-set-caret
             session (eikonal.focus:location-position location)))))
      pane)))

(defun frame-focus-binding (frame)
  "FRAME 当前的编辑 binding 叶子（FM4 active path 的叶子 + live cursor 投影）。

UC2：主编辑 frame 没有自己的叶子绑定栈；CURRENT-BINDING 由 manager 的
active path 派生。modal 打开时叶子是 modal context，本函数在解析不到 live
cursor 时返回 NIL（modal 宿主自己的 binding 仍由问题框/M-x 的 focus-frame 报）。"
  (when (typep frame 'eikonal)
    ; swallow-ok: pane 焦点查询/刷新回落；焦点暂时不可用但命令循环继续
    (let ((manager (ignore-errors (frame-focus-manager frame))))
      (and manager (eikonal.focus:focus-manager-binding manager)))))

(defmethod eikonal.focus:current-binding ((frame eikonal))
  "主编辑 frame 的 binding 叶子；没有 manager（启动早期/非编辑 frame）时 NIL。"
  (frame-focus-binding frame))

(defun frame-focus-sync-panes (frame)
  "split/close/resize 后对齐 manager 树：删掉已销毁 pane 的 context，
active 落到合法祖先；返回 manager。"
  (when frame
    (let* ((manager (frame-focus-manager frame))
           ; swallow-ok: pane 焦点查询/刷新回落；焦点暂时不可用但命令循环继续
           (panes (ignore-errors (eikonal.clim.esa.frame:windows frame))))
      (dolist (pane panes)
        (frame-focus-register-pane frame pane))
      ;; 摘掉已经不在窗口表里的 pane context。
      (dolist (pair (eikonal.focus:focus-manager-contexts manager))
        (let ((id (car pair))
              (context (cdr pair)))
          (when (and (eq (eikonal.focus:focus-context-kind context) :pane)
                     (not (member id panes :test #'eq)))
            (eikonal.focus:focus-unregister-context manager id))))
      (eikonal.focus:focus-sync-tree manager)
      manager)))
