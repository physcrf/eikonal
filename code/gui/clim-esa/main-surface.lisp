;;; 主编辑区 → document surface 的桥：Phase F 的第一步。
;;;
;;; 完整的主编辑区切换（把 text-pane 换成 document-surface-pane、所有命令改走
;;; session）还没做；这里先提供可验证的一步：把**当前缓冲区**的 view state
;;; （光标、选区、滚动）迁进一个 buffer backend 的 document session，在 document
;;; surface 窗口里继续编辑，返回时把光标放回主编辑区的 point。line view 仍是默认，
;;; 也是逃生口。
(cl:in-package #:eikonal.editor.base)

(defun document-main-mode-p (mode)
  "MODE 是否能在主编辑区用 document surface 编辑（源码 buffer 是 truth）。"
  (and mode
       (base:mode-document-editable-p mode)
       (base:mode-allows-operation-p mode :insert-text)))

(defun buffer-view-state-snapshot (buffer &optional pane)
  "把 BUFFER 的 point/mark/滚动收成 (values caret selection scroll)。

document 位置用 BUFFER-DOCUMENT-POSITION 从行/列换；选区只在 mark 活动时给。
PANE 缺省取主编辑区当前窗格。
"
  (let* ((pane (or pane
                   (ignore-errors
                     (editor-window eikonal.clim:*application-frame*))))
         (point (eikonal.text.editing:point buffer))
         (line (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point))
         (caret (eikonal.base:buffer-document-position buffer line column))
         (selection nil)
         (scroll (and pane
                      (ignore-errors
                        (eikonal.editor.fundamental-view::pane-scroll-y pane)))))
    (let* ((site (eikonal.text.editing:site buffer))
           (mark (and (eikonal.text.editing:mark-active-p site)
                      (eikonal.text.editing:mark site))))
      (when mark
        (let ((mark-position
                (eikonal.base:buffer-document-position
                 buffer
                 (eikonal.cluffer:line-number mark)
                 (eikonal.cluffer:cursor-position mark))))
          (setf selection
                (if (eikonal.document:position<= mark-position caret)
                    (eikonal.document:make-document-range mark-position caret)
                    (eikonal.document:make-document-range caret mark-position))))))
    (values caret selection (or scroll 0))))

(defun document-position-line-column (document position)
  "BUFFER document 的 POSITION → (values line column)。

document 的节点是每行一个 text run + line-break；只对 buffer backend 有意义。
"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position))
        (line 0)
        (column 0))
    (loop for i below index
          for node = (eikonal.document:document-node-at document i)
          do (case (eikonal.document:node-kind node)
               (:text (incf column (length (eikonal.document:node-text node))))
               (:line-break (incf line) (setf column 0))))
    ;; 光标在文本节点里：offset 是列；在 line-break/对象上就是行首。
    (let ((node (and (< index (eikonal.document:document-node-count document))
                     (eikonal.document:document-node-at document index))))
      (case (and node (eikonal.document:node-kind node))
        (:text (setf column (+ column offset)))
        (:line-break (incf line) (setf column 0))))
    (values line column)))

(defun apply-view-state-to-session (session caret selection scroll)
  (let ((state (base:session-view-state session)))
    (setf (base:view-state-caret state) caret
          (base:view-state-selection state) selection
          (base:view-state-scroll state) (or scroll 0)))
  session)

(defun open-buffer-in-document-surface (&optional (buffer (current-buffer)))
  "把 BUFFER 以 buffer backend 的 document session 开在 document surface 里。

MODE 必须是 document-editable（txt/md 等）；返回 frame。已经开着同一个 BUFFER 就抬起来。
"
  (unless buffer
    (mini:display-message "当前没有缓冲区")
    (return-from open-buffer-in-document-surface nil))
  (let ((mode (base:buffer-mode buffer)))
    (unless (document-main-mode-p mode)
      (mini:display-message "模式 ~a 不支持 document surface"
                            (if mode (base:mode-name mode) "无"))
      (return-from open-buffer-in-document-surface nil))
    (multiple-value-bind (caret selection scroll)
        (buffer-view-state-snapshot buffer)
      (let* ((session (base:make-buffer-document-session buffer :mode mode))
             (frame (open-document-session
                     session
                     :title (format nil "~a — document surface"
                                    (or (ignore-errors
                                          (eikonal.esclados.utils:name buffer))
                                        "buffer")))))
        (apply-view-state-to-session session caret selection scroll)
        frame))))

(defun return-buffer-from-document-surface (frame)
  "把 FRAME 的 view state 写回它的 buffer point，然后退出 FRAME。"
  (let* ((session (document-editor-session frame))
         (document (and session (base:session-document session)))
         (buffer (and (typep document 'base:buffer) document)))
    (when (and session buffer)
      (let ((caret (base:view-state-caret (base:session-view-state session))))
        (multiple-value-bind (line column)
            (document-position-line-column document caret)
          (eikonal.text.editing:move-cursor-to-line
           (eikonal.text.editing:point buffer) line column))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    buffer))

(define-internal-command (com-open-buffer-document-surface
                          :name "Open buffer in document surface"
                          :command-table global-table)
    ()
  "当前缓冲区切到 document surface 窗口（Phase F 的第一步）。"
  (let ((frame (open-buffer-in-document-surface (current-buffer))))
    (when frame
      (mini:display-message "已在 document surface 中打开"))))

(define-user-command (open-buffer-document-surface
                      :name "Open buffer in document surface"
                      :command-table global-table)
    ()
  "用户入口：把当前缓冲区开在 document surface 里。"
  (com-open-buffer-document-surface))

(bind-key 'global-table
          '((#\x :control) (#\d :control))
          'open-buffer-document-surface)

(define-internal-command (com-return-buffer-from-document-surface
                          :name "Return buffer to line view"
                          :command-table document-editor)
    ()
  (return-buffer-from-document-surface (document-editor-current)))

(define-user-command (return-buffer-to-line-view
                      :name "Return buffer to line view"
                      :command-table document-editor)
    ()
  (com-return-buffer-from-document-surface))

(bind-key 'document-editor '((#\c :control) (#\r :control))
          'return-buffer-to-line-view)

;;; ---------------------------------------------------------------------------
;;; 主编辑区临时切换（C-x C-v）
;;; ---------------------------------------------------------------------------
;;;
;;; 不是替换整个主 frame：只把**当前窗格**的 text-pane 换成 document-surface-pane，
;;; 命令表临时切到 main-document-surface-table，Esc / C-c C-r 换回 line view。
;;; 这样 line view 始终是逃生口；搜索、IME、分窗仍走旧路，完整切换留给后续。

(eikonal.clim:define-command-table main-document-surface-table
  :inherit-from (document-editor))

(bind-key 'main-document-surface-table '((#\c :control) (#\o :control))
          'com-document-surface-open-link)

(defmethod document-surface-pane-of-frame ((frame eikonal))
  (frame-main-surface-pane frame))

(defmethod document-surface-frame-session ((frame eikonal))
  (frame-main-surface-session frame))

(defun apply-session-caret-to-buffer (buffer session)
  (let ((document (base:session-document session)))
    (when (typep document 'base:buffer)
      (let ((caret (base:view-state-caret (base:session-view-state session))))
        (multiple-value-bind (line column)
            (document-position-line-column document caret)
          (eikonal.text.editing:move-cursor-to-line
           (eikonal.text.editing:point buffer) line column))))))

(defun replace-scroller-child (scroller old new)
  "scroller 只有一个孩子；不要用 REPLACE-CHILD（它会 REORDER-SHEETS，viewport 不支持）。"
  (eikonal.clim:sheet-disown-child scroller old)
  (eikonal.clim:sheet-adopt-child scroller new))

(defun tree-document-source (document)
  "TREE-DOCUMENT 的只读源码字符串；格式没给 serializer 就报错。

核心只按格式分派，不认识 `.eik` / `.eikon`，也不知道 eikon 类。"
  (let* ((format (base:tree-document-format document))
         (serializer (and format (base:document-format-serializer format))))
    (unless serializer
      (error "文档格式 ~a 没有 serializer，不能显示 line view。"
             (if format (base:document-format-name format) :unknown)))
    (funcall serializer document)))

(defun make-tree-source-buffer (document path)
  "为 tree document 的 line view 造一份只读源码缓冲区。"
  (let ((buffer (base:make-empty-standard-buffer))
        (source (tree-document-source document)))
    (setf (eikonal.esclados.utils:name buffer)
          (format nil "~a（只读源码）" (file-namestring path)))
    (setf (eikonal.esclados.buffer:filepath buffer) path
          (eikonal.esclados.buffer:file-write-time buffer) (ignore-errors (file-write-date path)))
    (eikonal.text.editing:insert-items
     (eikonal.text.editing:point buffer) source)
    (base:clear-undo-history buffer)
    (setf (base:buffer-read-only-p buffer) t)
    buffer))

(defun refresh-tree-source-buffer (buffer document)
  "把 tree document 的最新页面写回只读源码缓冲区。"
  (let ((source (tree-document-source document)))
    (setf (base:buffer-read-only-p buffer) nil)
    (erase-buffer-document buffer)
    (eikonal.text.editing:insert-items
     (eikonal.text.editing:point buffer) source)
    (base:clear-undo-history buffer)
    (setf (base:buffer-read-only-p buffer) t)
    (eikonal.text.editing:move-cursor-to-line
     (eikonal.text.editing:point buffer) 0 0)
    buffer))

(defun make-buffer-source-buffer (buffer)
  "D1：为 buffer 文档造一份只读 line view 源码缓冲区。"
  (let ((source (base:make-empty-standard-buffer)))
    (setf (eikonal.esclados.utils:name source)
          (format nil "~a（只读源码）"
                  (or (ignore-errors (eikonal.esclados.utils:name buffer))
                      "document")))
    (ignore-errors
      (setf (eikonal.esclados.buffer:filepath source)
            (eikonal.esclados.buffer:filepath buffer)))
    (eikonal.text.editing:insert-items
     (eikonal.text.editing:point source)
     (eikonal.document:document-plain-text buffer))
    (base:clear-undo-history source)
    (setf (base:buffer-read-only-p source) t)
    source))

(defun refresh-buffer-source-buffer (source buffer)
  "把 BUFFER 的最新正文写回只读源码缓冲区 SOURCE。"
  (setf (base:buffer-read-only-p source) nil)
  (erase-buffer-document source)
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point source)
   (eikonal.document:document-plain-text buffer))
  (base:clear-undo-history source)
  (setf (base:buffer-read-only-p source) t)
  source)

(defun install-main-document-surface (frame window session
                                      &key fallback-buffer tree-document)
  "把 WINDOW 换成显示 SESSION 的 document-surface-pane；返回 surface。"
  (let* ((scroller (eikonal.clim:sheet-parent window))
         (view (eikonal.view (eikonal.clim:stream-default-view window))))
    (unless (and scroller view)
      (mini:display-message "这块窗格没有可替换的视图")
      (return-from install-main-document-surface nil))
    (let ((surface (let ((eikonal.clim:*application-frame* frame))
                     (eikonal.clim:make-pane
                      'document-surface-pane
                      :display-function 'document-surface-display))))
      (setf (document-surface-session surface) session)
      (replace-scroller-child scroller window surface)
      (setf (frame-main-surface-pane frame) surface
            (frame-main-surface-session frame) session
            (frame-main-surface-old-window frame) window
            (frame-main-surface-old-command-table frame)
            (eikonal.clim:frame-command-table frame)
            (frame-main-surface-view frame) view
            (base:window view) surface
            (eikonal.clim:frame-command-table frame)
            'main-document-surface-table
            (frame-main-surface-auto-p frame) t
            (frame-main-surface-fallback-buffer frame) fallback-buffer
            (frame-main-surface-tree-document frame) tree-document
            (frame-main-surface-original-buffer frame)
            (unless tree-document (frame-main-surface-original-buffer frame)))
      (eikonal.clim:redisplay-frame-pane frame surface :force-p t)
      surface)))

(defun open-main-document-surface (&optional (frame eikonal.clim:*application-frame*))
  "把 FRAME 当前 text-pane 换成 buffer 的 document surface；返回 surface。"
  (when (frame-main-surface-pane frame)
    (return-from open-main-document-surface (frame-main-surface-pane frame)))
  (let* ((window (editor-window frame))
         (buffer (and window (window-buffer window))))
    (unless (and window (typep window 'text-pane) buffer)
      (mini:display-message "当前窗格不是文本窗格")
      (return-from open-main-document-surface nil))
    ;; D1：从 buffer 的只读源码缓冲区切回原 buffer 的 surface。
    (when (and (eq buffer (frame-main-surface-fallback-buffer frame))
               (frame-main-surface-original-buffer frame))
      (let* ((original (frame-main-surface-original-buffer frame))
             (session (base:make-buffer-document-session
                       original :mode (base:buffer-mode original))))
        (return-from open-main-document-surface
          (install-main-document-surface
           frame window session
           :fallback-buffer buffer :tree-document nil))))
    ;; 从 tree 文档的只读源码缓冲区切回来：复用同一棵 tree document。
    (when (and (eq buffer (frame-main-surface-fallback-buffer frame))
               (frame-main-surface-tree-document frame))
      (let* ((document (frame-main-surface-tree-document frame))
             (format (base:tree-document-format document))
             (session (base:make-document-session
                       document
                       :mode (and format
                                  (base:find-mode (base:document-format-mode format)))
                       :backend :tree
                       :read-only (or (base:tree-document-read-only-p document)
                                      (base:document-format-legacy-p format)
                                      (not (file-writable-p
                                            (base:tree-document-path document)))))))
        (apply-view-state-to-session
         session (eikonal.document:make-document-position 0 0) nil 0)
        (return-from open-main-document-surface
          (install-main-document-surface
           frame window session
           :fallback-buffer buffer :tree-document document))))
    (unless (document-main-mode-p (base:buffer-mode buffer))
      (mini:display-message "模式 ~a 不支持 document surface"
                            (let ((mode (base:buffer-mode buffer)))
                              (if mode (base:mode-name mode) "无")))
      (return-from open-main-document-surface nil))
    (multiple-value-bind (caret selection scroll)
        (buffer-view-state-snapshot buffer window)
      (let ((session (base:make-buffer-document-session
                      buffer :mode (base:buffer-mode buffer))))
        (apply-view-state-to-session session caret selection scroll)
        (let ((surface (install-main-document-surface frame window session)))
          (when surface
            (mini:display-message
             "已切到 document surface；Esc / C-c C-r 回 line view"))
          surface)))))

(defun open-tree-main-surface (path)
  "把已注册 tree 文档的 session 装到主编辑区当前窗格；没有主 frame 时退回独立窗口。"
  (let* ((path (pathname path))
         (format (base:document-format-for-path path))
         (frame eikonal.clim:*application-frame*))
    (if (and (typep frame 'eikonal)
             (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled)
             (typep (editor-window frame) 'text-pane))
        (let* ((document (base:tree-document-load path))
               (session (base:make-document-session
                         document
                         :mode (and format
                                    (base:find-mode
                                     (base:document-format-mode format)))
                         :backend :tree
                         :read-only (or (base:tree-document-read-only-p document)
                                        (base:document-format-legacy-p format)
                                        (not (file-writable-p path))))))
          (apply-view-state-to-session
           session (eikonal.document:make-document-position 0 0) nil 0)
          (let* ((fallback (make-tree-source-buffer document path))
                 (surface (install-main-document-surface
                           frame (editor-window frame) session
                           :fallback-buffer fallback
                           :tree-document document)))
            (if surface
                (progn
                  (if (base:document-format-legacy-p format)
                      (mini:display-message
                       "打开旧格式 ~a（只读）；请另存为 .~a"
                       (file-namestring path)
                       (or (base:document-format-suggested-extension format)
                           "新格式"))
                      (mini:display-message
                       "打开 ~a：document surface；Esc / C-c C-r 回 line view"
                       (file-namestring path)))
                  (base:make-object path :kind :file))
                (open-tree-document-path path))))
        (open-tree-document-path path))))

(defun remove-main-surface-extras (frame)
  "摘掉 surface 分窗出来的额外窗格，回 line view 前调用。"
  (dolist (pane (frame-main-surface-extra-panes frame))
    (let ((group (ignore-errors (window-group-of frame pane))))
      (when group
        (let ((parent (eikonal.clim:sheet-parent group)))
          (when parent
            (ignore-errors (eikonal.clim:sheet-disown-child parent group)))))))
  (setf (frame-main-surface-extra-panes frame) nil)
  (ignore-errors (layout-after-change frame))
  frame)

(defun return-main-document-surface (&optional (frame eikonal.clim:*application-frame*)
                                              &key keep-auto)
  "把 FRAME 的当前窗格换回 line view；buffer 写回 point，.eik 显示只读源码。"
  (let* ((surface (frame-main-surface-pane frame))
         (session (frame-main-surface-session frame))
         (document (and session (base:session-document session)))
         (old (frame-main-surface-old-window frame))
         (old-table (frame-main-surface-old-command-table frame))
         (view (frame-main-surface-view frame))
         (tree-p (typep document 'base:tree-document))
         (buffer (and (typep document 'base:buffer) document))
         (return-scroll (and session
                             (base:view-state-scroll
                              (base:session-view-state session)))))
    (when surface
      (remove-main-surface-extras frame)
      (cond
        (tree-p
         (let ((fallback (or (frame-main-surface-fallback-buffer frame)
                             (make-tree-source-buffer
                              document (base:tree-document-path document)))))
           (refresh-tree-source-buffer fallback document)
           (setf (frame-main-surface-fallback-buffer frame) fallback)
           (when old
             (attach-view old (make-view-for-buffer fallback) :replace t)
             (ignore-errors
               (update-view old (eikonal.clim:stream-default-view old)))
             (eikonal.clim:redisplay-frame-pane frame old :force-p t))))
        (buffer
         (if (ignore-errors (eikonal.esclados.buffer:filepath buffer))
             (let ((source (or (and (typep (frame-main-surface-fallback-buffer frame)
                                            'base:standard-buffer)
                                    (frame-main-surface-fallback-buffer frame))
                               (make-buffer-source-buffer buffer))))
               (refresh-buffer-source-buffer source buffer)
               (setf (frame-main-surface-fallback-buffer frame) source
                     (frame-main-surface-original-buffer frame) buffer)
               (when old
                 (attach-view old (make-view-for-buffer source) :replace t)
                 (ignore-errors
                   (update-view old (eikonal.clim:stream-default-view old)))
                 (eikonal.clim:redisplay-frame-pane frame old :force-p t)))
             (progn
               (setf (frame-main-surface-fallback-buffer frame) nil
                     (frame-main-surface-original-buffer frame) nil)
               (apply-session-caret-to-buffer buffer session)))))
      (let ((scroller (eikonal.clim:sheet-parent surface)))
        (when (and scroller old)
          (replace-scroller-child scroller surface old)))
      (cond
        (tree-p
         (setf (base:window view) nil)
         (setf (eikonal.clim:frame-command-table frame)
               (effective-command-table (frame-main-surface-fallback-buffer frame))))
        (t
         (when view
           (setf (base:window view) old))
         (setf (eikonal.clim:frame-command-table frame)
               (or old-table (eikonal.clim:frame-command-table frame)))))
      (unless keep-auto
        (setf (frame-main-surface-auto-p frame) nil))
      (setf (frame-main-surface-pane frame) nil
            (frame-main-surface-session frame) nil
            (frame-main-surface-old-window frame) nil
            (frame-main-surface-view frame) nil
            (frame-main-surface-old-command-table frame) nil)
      (when (and old buffer)
        (ignore-errors
          (update-view old (eikonal.clim:stream-default-view old)))
        ;; 把 surface 的滚动带回 line view：先更新视图，再设 viewport。
        (when return-scroll
          (ignore-errors
            (eikonal.clim:scroll-extent old 0 return-scroll)))
        (eikonal.clim:redisplay-frame-pane frame old :force-p t))
      (mini:display-message "已回到 line view")
      (if (or tree-p
              (and buffer
                   (ignore-errors (eikonal.esclados.buffer:filepath buffer))))
          (frame-main-surface-fallback-buffer frame)
          buffer))))

(define-internal-command (com-toggle-main-document-surface
                          :name "Toggle main document surface"
                          :command-table global-table)
    ()
  "把主编辑区当前窗格临时切到 document surface / 回 line view。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (frame-main-surface-pane frame)
        (return-main-document-surface frame)
        (open-main-document-surface frame))))

(define-user-command (toggle-main-document-surface
                      :name "Toggle main document surface"
                      :command-table global-table)
    ()
  "用户入口：主编辑区 surface / line view 切换（C-x C-v）。"
  (com-toggle-main-document-surface))

(define-internal-command (com-return-main-surface
                          :name "Return to line view"
                          :command-table main-document-surface-table)
    ()
  (return-main-document-surface eikonal.clim:*application-frame*))

(define-user-command (return-main-surface
                      :name "Return to line view"
                      :command-table main-document-surface-table)
    ()
  "用户入口：从主编辑区的 document surface 回到 line view。"
  (com-return-main-surface))

(define-internal-command (com-main-surface-yank
                          :name "Yank into document surface"
                          :command-table main-document-surface-table)
    ()
  "把 kill ring 当前项当纯文本插到 surface 光标处。"
  (let* ((pane (document-surface-pane-of-frame eikonal.clim:*application-frame*))
         (session (and pane (document-surface-session pane)))
         (fragment (and session (base:kill-ring-current))))
    (cond
      ((null session)
       (mini:display-message "当前没有 document surface"))
      ((null fragment)
       (mini:display-message "kill ring 是空的"))
      (t
       (let* ((text (eikonal.document:document-fragment-plain-text fragment))
              (caret (document-surface-caret pane))
              (index (eikonal.document:document-position-index caret))
              (offset (eikonal.document:document-position-offset caret)))
         (eikonal.base:session-edit
          session :insert-text
          :range (eikonal.document:make-document-range caret caret)
          :nodes text)
         ;; 光标放到插入文本之后（同一 text node 时用 offset；跨行时退到行首）。
         (let ((node (and (< index
                             (eikonal.document:document-node-count
                              (base:session-document session)))
                          (eikonal.document:document-node-at
                           (base:session-document session) index))))
           (when (and node (eq (eikonal.document:node-kind node) :text))
             (setf (base:view-state-caret
                    (base:session-view-state session))
                   (eikonal.document:make-document-position
                    index (+ offset (length text))))))
         (document-surface-ensure-caret-visible pane)
         (document-surface-refresh (eikonal.clim:pane-frame pane))
         (mini:display-message "已粘贴 ~d 个字符" (length text)))))))

(bind-key 'main-document-surface-table '(#\y :control)
          'com-main-surface-yank)

(bind-key 'global-table '((#\x :control) (#\v :control))
          'toggle-main-document-surface)
(bind-key 'main-document-surface-table '(:escape) 'return-main-surface)
(bind-key 'main-document-surface-table '((#\c :control) (#\r :control))
          'return-main-surface)

;;; C-s / C-r 在 surface 上直接搜 document，不依赖 PRESENT-WINDOW 是不是 surface。
(define-internal-command (com-main-surface-isearch-forward
                          :name "Search document surface forward"
                          :command-table main-document-surface-table)
    ()
  (isearch-document-surface eikonal.clim:*application-frame* :forward))

(define-internal-command (com-main-surface-isearch-backward
                          :name "Search document surface backward"
                          :command-table main-document-surface-table)
    ()
  (isearch-document-surface eikonal.clim:*application-frame* :backward))

(bind-key 'main-document-surface-table '(#\s :control)
          'com-main-surface-isearch-forward)
(bind-key 'main-document-surface-table '(#\r :control)
          'com-main-surface-isearch-backward)
