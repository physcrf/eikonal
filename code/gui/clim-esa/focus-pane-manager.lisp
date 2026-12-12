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
  (let* ((session (and (typep pane 'document-surface-pane)
                       (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session)))
         (caret (and session
                     (eikonal.base:view-state-caret
                      (eikonal.base:session-view-state session)))))
    (when (and document caret)
      ;; FM2 CE1：pane 保存的位置也走位置派生 scope（表格/公式），不写死 document。
      (let* ((state (eikonal.base:session-view-state session))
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

(defun frame-focus-register-pane (frame pane)
  "注册（或刷新）PANE 在 FRAME manager 里的保存位置；返回 context。"
  (when (and frame (typep pane 'document-surface-pane))
    (let* ((manager (frame-focus-manager frame))
           (context (eikonal.focus:focus-manager-context manager pane))
           (cursor (%frame-focus-pane-cursor pane))
           (location (%frame-focus-pane-location pane)))
      (cond
        (context
         (setf (eikonal.focus:focus-context-cursor-id context)
               (and cursor (eikonal.focus:cursor-id cursor)))
         (when location
           (setf (eikonal.focus:focus-context-location context) location))
         (setf (eikonal.focus:focus-context-selection context)
               (and cursor
                    (cons (eikonal.focus:cursor-anchor cursor)
                          (copy-list (eikonal.focus:cursor-marks cursor)))))
         context)
        (t
         (setf context
               (eikonal.focus:make-focus-context
                :id pane
                :kind :pane
                :parent-id frame
                :cursor-id (and cursor (eikonal.focus:cursor-id cursor))
                :location location
                :selection (and cursor
                                (cons (eikonal.focus:cursor-anchor cursor)
                                      (copy-list (eikonal.focus:cursor-marks cursor))))
                :event-target pane))
         (eikonal.focus:focus-register-context manager context)
         context)))))

(defun frame-focus-refresh-panes (frame)
  "把所有 live pane 的 caret 快照刷新进 manager（GUI 直写 caret 的兜底）。"
  (when frame
    (let ((manager (eikonal.editor.base::frame-focus-manager frame)))
      (when manager
        (dolist (pane (ignore-errors (eikonal.clim.esa.frame:windows frame)))
          (frame-focus-register-pane frame pane))))))

;;; ---------------------------------------------------------------------------
;;; 激活 / 同步树
;;; ---------------------------------------------------------------------------

(defun frame-focus-activate-pane (frame pane)
  "把 PANE 激活成 FRAME 的唯一 active context；恢复它保存的 caret。
manager 的 history 记 pane 切换（连续同 pane 去重）。返回 PANE。"
  (when (and frame (typep pane 'document-surface-pane)
             (member pane (ignore-errors (eikonal.clim.esa.frame:windows frame))
                     :test #'eq))
    (frame-focus-register-pane frame pane)
    (frame-focus-refresh-panes frame)
    (let* ((manager (frame-focus-manager frame))
           (context (eikonal.focus:focus-manager-context manager pane))
           (location (and context
                          (eikonal.focus:focus-context-location context))))
      (eikonal.focus:focus-activate manager pane)
      ;; manager 恢复的 location 写回 session caret（光标真的回到旧位置）。
      (let ((session (document-surface-session pane)))
        (when (and session location)
          (with-noted-errors ()
            (eikonal.base:session-set-caret
             session (eikonal.focus:location-position location)))))
      pane)))

(defun frame-focus-sync-panes (frame)
  "split/close/resize 后对齐 manager 树：删掉已销毁 pane 的 context，
active 落到合法祖先；返回 manager。"
  (when frame
    (let* ((manager (frame-focus-manager frame))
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
