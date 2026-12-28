;;; 2026-11-02 LF1：本文件保留 view state 桥与主 surface 的安装/打开/返回；
;;; surface 内的 yank/isearch 命令见 MAIN-SURFACE-COMMANDS.LISP。
;;; 主编辑区的 document surface（T8d 之后从开窗起就是它）。
;;;
;;; 文件里是 surface 与缓冲区的桥：把缓冲区的 view state（光标、选区、滚动）迁进
;;; buffer backend 的 document session，在 surface 里编辑，返回时把光标放回缓冲区的
;;; point。line view 是同一块 surface 的只读 session（Esc / C-x C-v），是逃生口。
(cl:in-package #:eikonal.editor.surface)

;; FILES.LISP（后加载）里的坏页面逃生口；主 surface 只负责在失败点调用它。
(declaim (ftype (function (t &key (:max-characters t) (:note t)) t)
  open-raw-source))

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
                   (with-noted-errors ()
                     (editor-window eikonal.clim:*application-frame*))))
         (point (eikonal.text.editing:point buffer))
         (line (edit:cursor-line-number point))
         (column (edit:cursor-column point))
         (caret (base:document-line-column-position buffer line column))
         (selection nil)
         (scroll (and pane
                      (with-noted-errors ()
                        (- (eikonal.clim:transform-position
                            (eikonal.clim:sheet-transformation pane) 0 0))))))
    (let* ((site (eikonal.text.editing:site buffer))
           (mark (and (eikonal.text.editing:mark-active-p site)
                      (eikonal.text.editing:mark site))))
      (when mark
        (let ((mark-position
                (base:document-line-column-position
                 buffer
                 (edit:cursor-line-number mark)
                 (edit:cursor-column mark))))
          (setf selection
                (if (doc:position<= mark-position caret)
                    (doc:make-document-range mark-position caret)
                    (doc:make-document-range caret mark-position))))))
    (values caret selection (or scroll 0))))

(defun document-position-line-column (document position)
  "DOCUMENT 的 POSITION → (values line column)。

BUFFER 直接走 BASE:DOCUMENT-POSITION-LINE-COLUMN（text-buffer 与 surface /
`.eikon` 用同一个定义）；其他 document 按节点序列算，作为回退。

位置是**缝隙**：LINE-BREAK 上的位置是这一行的**行尾**，不是下一行的行首。返回
下一行行首会让「C-e 停在行尾再回 line view」把 point 写到错行（见
RETURN-BUFFER-FROM-DOCUMENT-SURFACE）。"
  (flet ((canonical (candidate)
           ;; 协议规定 text run 的 offset < length，末尾缝隙写成下一个节点 offset 0。
           ;; surface 的 CHAT-INPUT-POSITION-FOR-FLAT（以及旧的调用点）仍可能用
           ;; (最后一个文本节点, length) 表示末尾；换算前先折一次。
           (let* ((index (doc:document-position-index candidate))
                  (offset (doc:document-position-offset candidate))
                  (node (and (< index
                                (doc:document-node-count document))
                             (doc:document-node-at document index))))
             (if (and node
                      (eq (doc:node-kind node) :text)
                      (= offset (length (doc:node-text node))))
                 (doc:make-document-position (1+ index) 0)
                 candidate))))
    (if (typep document 'base:buffer)
        (base:document-position-line-column document (canonical position))
        (let ((index (doc:document-position-index position))
              (offset (doc:document-position-offset position))
              (line 0)
              (column 0))
          (loop for i below index
                for node = (doc:document-node-at document i)
                do (case (doc:node-kind node)
                     (:text (incf column (length (doc:node-text node))))
                     (:line-break (incf line) (setf column 0))))
          (let ((node (and (< index (doc:document-node-count document))
                           (doc:document-node-at document index))))
            (case (and node (doc:node-kind node))
              ;; 文本节点里 offset 是列；在 LINE-BREAK / 对象上，缝隙就在当前行
              ;; 当前列，不跨行。
              (:text (setf column (+ column offset)))))
          (values line column)))))

(defun apply-view-state-to-session (session caret selection scroll)
  (let ((state (base:session-view-state session)))
    (base::%session-note-caret session caret)
    (setf (base:view-state-selection state) selection
          (base:view-state-scroll state) (or scroll 0)))
  session)

(defun open-buffer-in-document-surface (&optional (buffer (current-buffer)))
  "把 BUFFER 以 buffer backend 的 document session 开在 document surface 里。

MODE 必须是 document-editable（txt/md 等）；返回 frame。已经开着同一个 BUFFER 就抬起来。
"
  (unless buffer
    (display-message "当前没有缓冲区")
    (return-from open-buffer-in-document-surface nil))
  (let ((mode (base:buffer-mode buffer)))
    (unless (document-main-mode-p mode)
      (display-message "模式 ~a 不支持 document surface"
                            (if mode (base:mode-name mode) "无"))
      (return-from open-buffer-in-document-surface nil))
    (multiple-value-bind (caret selection scroll)
        (buffer-view-state-snapshot buffer)
      (let* ((session (base:make-buffer-document-session buffer :mode mode))
             (frame (eikonal.editor.surface:open-document-session
                     session
                     :title (format nil "~a — document surface"
                                    (or (with-noted-errors ()
                                          (eikonal.clim.esa.utils:name buffer))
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
    (with-noted-errors () (eikonal.clim:frame-exit frame))
    buffer))

(define-internal-command (com-open-buffer-document-surface
                          :name "Open buffer in document surface"
                          :command-table global-table)
    ()
  "当前缓冲区切到 document surface 窗口（Phase F 的第一步）。"
  (let ((frame (open-buffer-in-document-surface (current-buffer))))
    (when frame
      (display-message "已在 document surface 中打开"))))

(define-user-command (open-buffer-document-surface :from com-open-buffer-document-surface
                      :name "Open buffer in document surface"
                      :command-table global-table)
    ()
  "用户入口：把当前缓冲区开在 document surface 里。")

(bind-key 'global-table
          '((#\x :control) (#\d :control))
          'open-buffer-document-surface)

(define-internal-command (com-return-buffer-from-document-surface
                          :name "Return buffer to line view"
                          :command-table document-editor)
    ()
  (return-buffer-from-document-surface (eikonal.editor.surface:document-editor-current)))

(define-user-command (return-buffer-to-line-view :from com-return-buffer-from-document-surface
                      :name "Return buffer to line view"
                      :command-table document-editor)
    ()
  "用户入口：把当前缓冲区从 document surface 切回 line view。")

(bind-key 'document-editor '((#\c :control) (#\r :control))
          'return-buffer-to-line-view)

;;; ---------------------------------------------------------------------------
;;; 主编辑区临时切换（C-x C-v）
;;; ---------------------------------------------------------------------------
;;;
;;; C-x C-v 只换**当前窗格**的 session：可编辑 session ↔ 只读 line view（同一块
;;; eikonal.editor.surface:document-surface-pane）。命令表临时切到 main-document-surface-table：Esc 开/收聊天
;;; 面板，C-c C-r 换回 line view（line view 始终是逃生口，它自己的 Esc 再回 surface）。

(eikonal.clim:define-command-table main-document-surface-table
  :inherit-from (document-editor))

(bind-key 'main-document-surface-table '((#\c :control) (#\o :control))
          'eikonal.editor.surface:com-document-surface-open-link)

;;; **四个 M-方向键在编辑区都归窗口焦点导航**（用户 2026-12-10 定）。DOCUMENT-EDITOR
;;; 继承链里的 M-left 是一个前缀项，只等下一键、永远不执行焦点命令；必须绑在
;;; **当前帧实际使用的子表**上才盖得住（用户 2026-11-24）。M-right 以前继承的是文档
;;; 结构表的「降级/缩进」，M-up / M-down 以前是块上移/下移 —— 同一批键两套意思，于是
;;; 按左换窗口、按右降标题。块结构命令现在只用 M-{ / M-} 与 C-M-上下。
(bind-key 'main-document-surface-table '(:left :meta)
          'eikonal.editor.chat:com-window-focus-left)

(bind-key 'main-document-surface-table '(:right :meta)
          'eikonal.editor.chat:com-window-focus-right)

(bind-key 'main-document-surface-table '(:up :meta)
          'eikonal.editor.chat:com-window-focus-up)

(bind-key 'main-document-surface-table '(:down :meta)
          'eikonal.editor.chat:com-window-focus-down)

(defmethod eikonal.editor.surface:document-surface-pane-of-frame ((frame eikonal))
  (frame-main-surface-pane frame))

(defmethod eikonal.editor.surface:document-surface-frame-session ((frame eikonal))
  (frame-main-surface-session frame))
(defun replace-scroller-child (scroller old new)
  "scroller 只有一个孩子；不要用 REPLACE-CHILD（它会 REORDER-SHEETS，viewport 不支持）。"
  (eikonal.clim:sheet-disown-child scroller old)
  (eikonal.clim:sheet-adopt-child scroller new))
(defun install-main-document-surface (frame window session
                                      &key fallback-buffer tree-document)
  "把 WINDOW 换成显示 SESSION 的 eikonal.editor.surface:document-surface-pane；返回 surface。

T8d：WINDOW 可能**已经**是 document surface（主编区从开窗起就是它），这时只换 session。"
  (when (typep window 'eikonal.editor.surface:document-surface-pane)
    (setf (eikonal.editor.surface:document-surface-session window) session
          (frame-main-surface-pane frame) window
          (frame-main-surface-session frame) session
          (frame-main-surface-old-window frame) nil
          (frame-main-surface-old-command-table frame)
          (eikonal.clim:frame-command-table frame)
          (frame-main-surface-auto-p frame) t
          (frame-main-surface-fallback-buffer frame) fallback-buffer
          (frame-main-surface-tree-document frame) tree-document
          (frame-main-surface-line-view-p frame) nil
          (frame-main-surface-original-session frame) nil)
    (eikonal.clim:redisplay-frame-pane frame window :force-p t)
    (when (fboundp 'eikonal.editor.base:register-session-tab)
      (eikonal.editor.base:register-session-tab frame session))
    (return-from install-main-document-surface window))
  (let ((scroller (eikonal.clim:sheet-parent window)))
    (unless scroller
      (display-message "这块窗格没有可替换的视图")
      (return-from install-main-document-surface nil))
    (let ((surface (let ((eikonal.clim:*application-frame* frame))
                     (eikonal.clim:make-pane
                      'eikonal.editor.surface:document-surface-pane
                      :display-function 'eikonal.editor.surface:document-surface-display))))
      (setf (eikonal.editor.surface:document-surface-session surface) session)
      (replace-scroller-child scroller window surface)
      (setf (frame-main-surface-pane frame) surface
            (frame-main-surface-session frame) session
            (frame-main-surface-old-window frame) window
            (frame-main-surface-old-command-table frame)
            (eikonal.clim:frame-command-table frame)
              (eikonal.clim:frame-command-table frame)
            'main-document-surface-table
            (frame-main-surface-auto-p frame) t
            (frame-main-surface-fallback-buffer frame) fallback-buffer
            (frame-main-surface-tree-document frame) tree-document)
      (eikonal.clim:redisplay-frame-pane frame surface :force-p t)
      (when (fboundp 'eikonal.editor.base:register-session-tab)
        (eikonal.editor.base:register-session-tab frame session))
      surface)))

;;; ---------------------------------------------------------------------------
;;; T8b-2a：主窗格是一块 surface，line view 只是换成一个只读 session
;;; ---------------------------------------------------------------------------
;;;
;;; 这样 Esc / C-x C-v 不再创建/替换 text-pane：窗格始终是同一个，换的只是 session。
;;; line view 读的是**同一份 document**（只读 session），不再复制一份源码镜像缓冲区。

(defun main-surface-current-pane (frame)
  "FRAME 的主窗格：已经换过 surface 就是它，否则看当前编辑窗格是不是 surface。"
  (or (frame-main-surface-pane frame)
      (let ((window (with-noted-errors () (editor-window frame))))
        (and (typep window 'eikonal.editor.surface:document-surface-pane) window))))

(defun show-session-in-main-surface (frame session)
  "Install SESSION into FRAME's main surface and leave line view.

The package-facing wrapper EIKONAL.EBIB used to spell with three internal
setfs (`main-surface-put-session` plus the session/line-view slots).  Keeping it
here gives packages one exported entry point (E5) without exposing the slots."
  (main-surface-put-session frame session)
  (setf (frame-main-surface-session frame) session
        (frame-main-surface-line-view-p frame) nil)
  session)

(defun main-surface-put-session (frame session &key caret scroll)
  "把主窗格换成 SESSION；窗格还不存在时先造一块 surface（只有早期/异常布局会走到）。"
  (let ((pane (main-surface-current-pane frame)))
    (cond
      (pane
       (eikonal.editor.surface:document-surface-set-session pane session :caret caret :scroll scroll)
       (eikonal.editor.surface:document-surface-sync-command-table frame)
       (when (fboundp 'eikonal.editor.base:register-session-tab)
         (eikonal.editor.base:register-session-tab frame session))
       pane)
      ((install-main-document-surface frame (editor-window frame) session)
       (eikonal.editor.surface:document-surface-sync-command-table frame)
       (when (fboundp 'eikonal.editor.base:register-session-tab)
         (eikonal.editor.base:register-session-tab frame session))
       (frame-main-surface-pane frame)))))

(defun main-surface-show-buffer (frame buffer)
  "把主表面换成显示 BUFFER 的 session：只读缓冲区用只读 session，其余用可编辑 session。

返回 session（没换成给 NIL）。"
  (let ((pane (main-surface-current-pane frame)))
    (when pane
      ;; 离开当前页前把它现在的位置记下来；下次再打开 / 切回来时从这里恢复。
      (eikonal.editor.base:note-current-page-position frame)
      (let* ((mode (base:buffer-mode buffer))
             (editable (and (document-main-mode-p mode)
                            (not (base:buffer-read-only-p buffer))))
             (session (if editable
                          (base:make-buffer-document-session buffer :mode mode)
                          (eikonal.editor.surface:make-read-only-session buffer))))
        (if editable
            (multiple-value-bind (restored-caret restored-scroll)
                (eikonal.editor.base:restore-page-position
                 buffer :path (base:buffer-filepath buffer))
              (if restored-caret
                  (progn
                    ;; buffer point 也要摆过去：line view 与 buffer-view-state-snapshot
                    ;; 读的是 buffer 自己的 point，不能只有 document surface 的光标回来了。
                    (multiple-value-bind (line column)
                        (document-position-line-column buffer restored-caret)
                      (edit:move-cursor-to-line (edit:point buffer) line column))
                    (main-surface-put-session frame session
                                              :caret restored-caret
                                              :scroll (or restored-scroll 0)))
                  (multiple-value-bind (caret selection scroll)
                      (buffer-view-state-snapshot buffer pane)
                    (declare (ignore selection scroll))
                    (main-surface-put-session frame session
                                              :caret caret :scroll 0))))
            (main-surface-put-session frame session
                                      :caret (doc:make-document-position 0 0)
                                      :scroll 0))
        (setf (frame-main-surface-session frame) session
              (frame-main-surface-line-view-p frame) nil
              (frame-main-surface-original-session frame) nil)
        session))))

(defun open-main-document-surface (&optional (frame eikonal.clim:*application-frame*))
  "打开/回到 FRAME 主编辑区的 document surface，返回窗格（不是 session）。

line view 记着原 session 时换回它；否则按当前缓冲区的模式建一个可编辑 session。
T8d 之后主窗格从开窗起就是 surface，所以多数情况下这里只是换 session。"
  ;; T8b-2a：line view 是同一块 surface 的只读 session，C-x C-v 就是换回原来的 session。
  (when (and (typep frame 'eikonal)
             (frame-main-surface-line-view-p frame)
             (frame-main-surface-original-session frame))
    (let ((pane (main-surface-current-pane frame)))
      (when pane
        (eikonal.editor.surface:document-surface-set-session pane (frame-main-surface-original-session frame))
        (setf (frame-main-surface-line-view-p frame) nil
              (frame-main-surface-session frame)
              (frame-main-surface-original-session frame))
        (setf (frame-main-surface-original-session frame) nil)
        (eikonal.editor.surface:document-surface-sync-command-table frame)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
        (display-message "已切到 document surface")
        ;; 统一返回**窗格**（调用方/审计都按窗格用；session 走
        ;; DOCUMENT-SURFACE-SESSION 查）。
        (return-from open-main-document-surface pane))))
  (when (frame-main-surface-pane frame)
    (return-from open-main-document-surface (frame-main-surface-pane frame)))
  (let* ((window (editor-window frame))
         (buffer (and window (window-buffer window))))
    ;; T8d-3：主窗格从开窗起就是 surface；还走到这里只可能是「没有主窗格」。
    (unless (and window buffer)
      (display-message "当前窗格不是 document surface")
      (return-from open-main-document-surface nil))
    (unless (document-main-mode-p (base:buffer-mode buffer))
      (display-message "模式 ~a 不支持 document surface"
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
            (display-message
             "已切到 document surface；C-c C-r 回 line view（Esc 开/收聊天面板）"))
          surface)))))

(defun open-tree-main-surface (path)
  "把已注册 tree 文档的 session 装到主编辑区当前窗格；没有主 frame 时退回独立窗口。"
  (let* ((path (pathname path))
         (format (base:document-format-for-path path))
         (frame eikonal.clim:*application-frame*))
    (if (and (typep frame 'eikonal)
             (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled)
             ;; T8d：主编区从开窗起就是 document surface；tree 文档直接装进它。
             (typep (editor-window frame) 'eikonal.editor.surface:document-surface-pane))
        (progn
          ;; TB1：同一个 tree 页面已经在标签表里（哪怕不在当前窗格）就切回那张标签，
          ;; 不重新读盘，也不覆盖它的未保存修改。标签持有页面对象，show-tab 从它重建
          ;; session。
          (let ((existing-tab (eikonal.editor.base:find-tab-by-path path frame :backend :tree)))
            (when existing-tab
              (eikonal.editor.base:show-tab existing-tab frame :ensure-editor-visible t)
              (display-message "~a 已经打开；切回原标签，没有重读。"
                               (file-namestring path))
              (return-from open-tree-main-surface
                (base:make-object path :kind :file))))
          ;; 新开 tree 页面之前，先记下当前页的窗格视图与页面位置。标签表负责切回时
          ;; 的独立视图，PAGE-POSITION 负责下次重新打开该文件时的位置。
          (eikonal.editor.base:remember-tab-view frame (main-surface-current-pane frame))
          (eikonal.editor.base:note-page-position-before-switch frame)
          ;; 载入去重：同一个文件已经显示在主窗格就是切回去，不再整份重读
          ;; （重读会丢掉未保存改动，也白付一次解析成本）。
          (let* ((pane (main-surface-current-pane frame))
                 (existing (and pane (eikonal.editor.surface:document-surface-session pane)))
                 (existing-document (and existing (base:session-document existing)))
                 (existing-path (and (typep existing-document 'base:tree-document)
                                     (base:tree-document-path existing-document))))
            (when (and existing-path
                       (string= (namestring (pathname existing-path))
                                (namestring path)))
              (when (typep (editor-window frame) 'eikonal.editor.surface:document-surface-pane)
                (eikonal.editor.surface:document-surface-set-session (editor-window frame) existing))
              (eikonal.editor.surface:document-surface-refresh pane)
              (display-message "~a 已经打开；切回原页面，没有重读。"
                                    (file-namestring path))
              (return-from open-tree-main-surface existing)))
          (let* ((document (handler-case
                               (restart-case (base:tree-document-load path)
                                 (:open-source ()
                                   :report "以纯文本只读打开源码"
                                   (return-from open-tree-main-surface
                                     (open-raw-source path))))
                             (base:document-too-large (condition)
                               (display-message "~a；以只读源码分页打开（M-x eikonal.editor.surface:source-pager-next-page）。" condition)
                               (return-from open-tree-main-surface
                                 (open-raw-source
                                  path
                                  :max-characters 16384
                                  :note "超过可解析上限，只读分页")))
                             (base:document-too-complex (condition)
                               (display-message "~a；以只读源码分页打开。" condition)
                               (return-from open-tree-main-surface
                                 (open-raw-source
                                  path
                                  :max-characters 16384
                                  :note "元素/单段太大，只读分页")))))
               (session (base:make-document-session
                         document
                         :mode (and format
                                    (base:find-mode
                                     (eikonal.file-io:document-format-mode-for-document
                                      format document)))
                         :backend :tree
                         :read-only (or (base:tree-document-read-only-p document)
                                        (not (file-writable-p path))))))
          (multiple-value-bind (restored-caret restored-scroll)
              (eikonal.editor.base:restore-page-position document :path path)
            (apply-view-state-to-session
             session
             (or restored-caret
                 (eikonal.buffer:document-position-caret-start document)
                 (doc:make-document-position 0 0))
             nil
             (or restored-scroll 0)))
          (let* ((surface (install-main-document-surface
                           frame (editor-window frame) session
                           :tree-document document)))
            ;; 新打开的文档：光标默认在文档最前面；第一行有生成编号（如「1 The Model」）时
            ;; 停到最左的编号字符「1」上，而不是文字开头（用户 2026-12-15）。
            (when (and surface (document-surface-request-starting-prefix surface))
              (eikonal.clim:redisplay-frame-pane frame surface :force-p t))
            ;; 上次的滚动量在新版面上可能让光标落在视口外；以光标位置为准，滚回来。
            ;; 只有滚动量真的变了才补一拍重画（正常恢复时这一拍什么也不做）。
            (when surface
              (with-noted-errors ()
                (let* ((state (base:session-view-state session))
                       (before (and state (base:view-state-scroll state))))
                  (document-surface-ensure-caret-visible surface)
                  (when (and state before
                             (not (eql (round before)
                                       (round (base:view-state-scroll state)))))
                    (eikonal.clim:redisplay-frame-pane
                     frame surface :force-p t)))))
            (if surface
                (progn
                  ;; install 已在主 surface 入口登记标签；这里补最近使用并按新标签数
                  ;; 刷新标签条（时间点在新页确实显示之后）。
                  (eikonal.editor.base:note-tab-for-page document frame)
                  (when (fboundp 'refresh-tab-bar)
                    (funcall (symbol-function 'refresh-tab-bar) frame))
                  ; swallow-ok: chat panel refresh is display-only; the document surface is already open
                  (ignore-errors (%chat-call "REFRESH-CHAT-PANEL" frame))
                  (display-message
                   "打开 ~a：document surface；C-c C-r 回 line view（Esc 开/收聊天面板）"
                   (file-namestring path))
                  (base:make-object path :kind :file))
                (open-tree-document-path path)))))
        (open-tree-document-path path))))

(defun remove-main-surface-extras (frame)
  "摘掉 surface 分窗出来的额外窗格，回 line view 前调用。"
  (dolist (pane (frame-main-surface-extra-panes frame))
    (let ((group (with-noted-errors () (window-group-of frame pane))))
      (when group
        (let ((parent (eikonal.clim:sheet-parent group)))
          (when parent
            (with-noted-errors () (eikonal.clim:sheet-disown-child parent group)))))))
  (setf (frame-main-surface-extra-panes frame) nil)
  (relayout-frame frame)
  frame)

(defun return-main-document-surface (&optional (frame eikonal.clim:*application-frame*)
                                              (keep-auto nil))
  "把主窗格换回 line view（**同一块 surface 换只读 session**）；返回源码缓冲区/文档。

T8b-2a：不再创建 text-pane、不再复制源码镜像缓冲区 —— line view 读的是同一份 document
的只读 session。原来的 session 记进 frame 槽，C-x C-v（OPEN-MAIN-DOCUMENT-SURFACE）
换回去。"
  (let* ((pane (main-surface-current-pane frame))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless (and pane document)
      (display-message "当前窗格不是 document surface")
      (return-from return-main-document-surface nil))
    (when (frame-main-surface-line-view-p frame)
      (display-message "已经在 line view")
      (return-from return-main-document-surface
        (frame-main-surface-fallback-buffer frame)))
    (remove-main-surface-extras frame)
    (let ((read-only (eikonal.editor.surface:make-read-only-session document)))
      (setf (frame-main-surface-pane frame) pane
            (frame-main-surface-original-session frame) session
            (frame-main-surface-line-view-p frame) t
            (frame-main-surface-session frame) read-only
            (frame-main-surface-fallback-buffer frame)
            (and (typep document 'base:buffer) document))
      (eikonal.editor.surface:document-surface-set-session
       pane read-only
       :caret (doc:make-document-position 0 0)
       :scroll 0)
      ;; 已 graft 的 frame 换表会触发菜单栏重建（离屏 frame 会报 NO-APPLICABLE-METHOD），
      ;; SYNC-COMMAND-TABLE 因此可能被 with-noted-errors 吞掉；这里直接按只读 session 定表。
      ;; 用 line view 自己的表（Esc 回 surface），不是只读窗口的 DOCUMENT-SURFACE-TABLE
      ;; —— 后者的 Esc 是关窗，见 MAIN-LINE-VIEW-TABLE。
      (setf (eikonal.clim:frame-command-table frame)
            (eikonal.clim:find-command-table
             'main-line-view-table))
      (unless keep-auto
        (setf (frame-main-surface-auto-p frame) nil))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
      (display-message "已回到 line view（Esc / C-x C-v 切回 surface）")
      (or (frame-main-surface-fallback-buffer frame) document))))
(define-internal-command (com-toggle-main-document-surface
                          :name "Toggle main document surface"
                          :command-table global-table)
    ()
  "把主编辑区当前窗格临时切到 document surface / 回 line view。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (frame-main-surface-pane frame)
        (return-main-document-surface frame)
        (open-main-document-surface frame))))

(define-user-command (toggle-main-document-surface :from com-toggle-main-document-surface
                      :name "Toggle main document surface"
                      :command-table global-table
                      :safety :write :approval :never
                      :undo-group nil :agent-callable :yes)
    ()
  "用户入口：主编辑区 surface / line view 切换（C-x C-v）。")

(define-internal-command (com-return-main-surface
                          :name "Return to line view"
                          :command-table main-document-surface-table)
    ()
  (return-main-document-surface eikonal.clim:*application-frame*))

(define-user-command (return-main-surface :from com-return-main-surface
                      :name "Return to line view"
                      :command-table main-document-surface-table)
    ()
  "用户入口：从主编辑区的 document surface 回到 line view。")
