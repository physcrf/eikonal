;;; TB1：frame 级标签表。标签是「打开着的页面」的索引，不是第二份正文，也不是窗口
;;; 布局工作区。页面本体仍是 buffer / tree document / builder document；切换标签只换
;;; 窗格的 session，显示状态留在窗格。
;;;
;;; 这里定义模型、查找、按标签切页与通用关闭；可视标签条在 TAB-BAR.LISP，文件/树
;;; 页面的打开入口分别在 FILES-OPEN.LISP / MAIN-SURFACE.LISP，列表入口在
;;; BUFFER-LIST.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 标签对象与页面查询
;;; ---------------------------------------------------------------------------

(defclass editor-tab ()
  ((id :initarg :id :reader tab-id)
   (page :initarg :page :reader tab-page)
   ;; 非 buffer 页面的 major mode。buffer 的模式仍在 buffer 上；这里只为准
   ;; tree/builder 页面在切走再切回时重建同一 mode，不靠后缀重新猜。
   (page-mode :initarg :mode :initform nil :accessor %tab-page-mode)
   (backend :initarg :backend :initform :tree :reader tab-backend)
   ;; 页面级只读门。重建 session 时一起带走，避免只读页面切回来变成可写。
   (read-only :initarg :read-only :initform nil :reader tab-read-only-flag)
   ;; 文档变更监听者：只用来在“干净↔有改动”翻转时刷新标签条的投影，不参与
   ;; 内容事务。关闭标签时摘掉。
   (change-listener :initform nil :accessor %tab-change-listener))
  (:documentation "一张打开的页面。标签号只在本 frame 内唯一；页面身份是 PAGE。"))

(defun tab-buffer-p (tab)
  "TAB 指向普通缓冲区页面。（tree / builder 页面为 NIL。）"
  (typep (tab-page tab) 'base:buffer))

(defun tab-tree-p (tab)
  (typep (tab-page tab) 'base:tree-document))

(defun tab-page-mode (tab)
  "标签页面的 major mode：buffer 读 buffer 自己的，其余读标签保存的。"
  (let ((page (tab-page tab)))
    (if (typep page 'base:buffer)
        (base:buffer-mode page)
        (%tab-page-mode tab))))

(defun tab-read-only-p (tab)
  "标签页面现在是否只读；buffer 看 buffer，tree/builder 看建标签时保存的门。"
  (let ((page (tab-page tab)))
    (if (typep page 'base:buffer)
        (base:buffer-read-only-p page)
        (tab-read-only-flag tab))))

(defun tab-page-path (tab)
  "TAB 的路径（目录也可）；无路径给 NIL。"
  (let ((page (tab-page tab)))
    (with-noted-errors () (doc:document-pathname page))))

(defun tab-canonical-path (path)
  "路径的比较键：能解析到已存在文件就用 TRUENAME，否则用确保成 pathname 的原名。"
  (let ((pathname (handler-case (uiop:ensure-pathname path) (error () nil))))
    (and pathname
         ; swallow-ok: canonical-path probe failure falls back to the unresolved pathname
         (namestring (or (ignore-errors (probe-file pathname)) pathname)))))

(defun tab-page-key (tab)
  "页面种类 + 规范化路径；没有路径的页面没有键（按对象身份查找）。"
  (let ((path (tab-page-path tab)))
    (when path
      (list (tab-backend tab) (tab-canonical-path path)))))

(defun tab-title (tab)
  "标签在条/清单里显示的名字。页面改名、另存后动态取，不缓存旧名字。"
  (let ((page (tab-page tab)))
    (or (cond
          ((typep page 'base:buffer)
           (with-noted-errors () (eikonal.clim.esa.utils:name page)))
          (t
           (let ((path (tab-page-path tab)))
             (or (and path (file-namestring path))
                 (with-noted-errors () (doc:document-display-title page))))))
        "未命名页面")))

(defun tab-path-for-display (tab)
  "给清单用的路径（无路径给 NIL）。"
  (let ((path (tab-page-path tab)))
    (and path (namestring path))))

(defun tab-modified-p (tab)
  "TAB 页面是否有未保存改动。只读投影和 builder 不报修改。"
  (let ((page (tab-page tab)))
    (and (or (typep page 'base:buffer)
             (typep page 'base:tree-document))
         (with-noted-errors () (base:document-modified-p page))
         t)))

(defun tab-kind-label (tab)
  (case (tab-backend tab)
    (:buffer "buffer")
    (:tree "document")
    (:builder "builder")
    (t "page")))

;;; ---------------------------------------------------------------------------
;;; frame 标签表
;;; ---------------------------------------------------------------------------

(defun tab-for-page (page &optional (frame eikonal.clim:*application-frame*))
  "FRAME 里页面对象正好是 PAGE 的标签；一个页面最多一项。"
  (and frame page
       (find-if (lambda (tab) (eq (tab-page tab) page)) (frame-tabs frame))))

(defun tab-key-matches-p (tab key)
  (and key (equal (tab-page-key tab) key)))

(defun find-tab-by-path (path &optional (frame eikonal.clim:*application-frame*)
                                  &key (backend :tree))
  "按「页面种类 + 规范化路径」找标签；先看最近使用，再看表顺序。"
  (let ((key (list backend (tab-canonical-path path))))
    (and (second key)
         (or (find-if (lambda (tab) (tab-key-matches-p tab key))
                      (frame-tab-history frame))
             (find-if (lambda (tab) (tab-key-matches-p tab key))
                      (frame-tabs frame))))))

(defun frame-tab-buffers (&optional (frame eikonal.clim:*application-frame*))
  "FRAME 标签表里的 buffer 页面，按标签顺序。给 FRAME:BUFFERS / 聊天清理用；
不是页面表本身——tree/builder 页面不混进 BUFFER 类型契约。"
  (loop for tab in (and frame (frame-tabs frame))
        for page = (tab-page tab)
        when (typep page 'base:buffer)
          collect page))

(defun install-tab-change-watcher (frame tab)
  "文档内容提交后，仅当标签条投影（标题/修改标记/顺序/当前项）真变了才重画。"
  (let ((page (tab-page tab)))
    (let ((listener
            (lambda (document)
              (declare (ignore document))
              (when (fboundp 'maybe-refresh-tab-bar)
                (funcall (symbol-function 'maybe-refresh-tab-bar) frame)))))
      (setf (%tab-change-listener tab) listener)
      (with-noted-errors ("tabs: install change listener")
        (doc:document-add-change-listener page listener))
      tab)))

(defun remove-tab-change-watcher (tab)
  (let ((listener (%tab-change-listener tab)))
    (when listener
      ; swallow-ok: listener removal is best-effort cleanup; the tab drops its own listener slot below
      (ignore-errors
        (doc:document-remove-change-listener (tab-page tab) listener))
      (setf (%tab-change-listener tab) nil))
    tab))

(defun forget-frame-tab-watchers (&optional (frame eikonal.clim:*application-frame*))
  "关窗时摘掉所有标签的文档监听者，避免页面对象继续拽着死 frame。"
  (when (typep frame 'eikonal)
    (dolist (tab (frame-tabs frame))
      (remove-tab-change-watcher tab)))
  frame)

(defun make-editor-tab (page &key mode backend read-only
                                 (frame eikonal.clim:*application-frame*))
  "给页面造一项标签并追加到表尾。调用方负责先查重。"
  (let ((tab (make-instance 'editor-tab
                            :id (incf (frame-tab-counter frame))
                            :page page
                            :mode mode
                            :backend backend
                            :read-only read-only)))
    (setf (frame-tabs frame) (append (frame-tabs frame) (list tab)))
    (install-tab-change-watcher frame tab)
    tab))

(defun ensure-tab-for-buffer (buffer &optional (frame eikonal.clim:*application-frame*))
  "给 BUFFER 页面补标签（已有就原样返回）。"
  (or (tab-for-page buffer frame)
      (make-editor-tab buffer
                       :mode (base:buffer-mode buffer)
                       :backend :buffer
                       :read-only (base:buffer-read-only-p buffer)
                       :frame frame)))

(defun pristine-scratch-tab-p (tab)
  "TAB 是不是未改动、无文件、正文为空的 *scratch* 页。"
  (let* ((page (and tab (tab-page tab)))
         (name (and (typep page 'base:buffer)
                    (with-noted-errors ()
                      (eikonal.clim.esa.utils:name page)))))
    (and (typep page 'base:buffer)
         (null (tab-page-path tab))
         (stringp name)
         (>= (length name) (length "*scratch*"))
         (string= name "*scratch*" :end2 (length "*scratch*"))
         ;; 新 scratch 的 modified 从一开始就是 T（没有“盘上那份”）；「未改动」看
         ;; 文档修订号。空白 + 修订 0 才是自动化打开文件时应丢掉的那一张。
         (zerop (or (with-noted-errors () (doc:document-revision page)) 1))
         (let ((text (with-noted-errors () (base:buffer-text page))))
           (and (stringp text) (zerop (length text)))))))

(defun discard-pristine-scratch-after-open (scratch-tab frame)
  "打开新文件后丢掉原来的空 scratch 标签；失败/没切走时不动。"
  (when (and (typep frame 'eikonal)
             scratch-tab
             (member scratch-tab (frame-tabs frame) :test #'eq)
             (pristine-scratch-tab-p scratch-tab))
    (let ((current (frame-current-tab frame)))
      (when (and current (not (eq current scratch-tab)))
        (close-tab-entry scratch-tab frame :confirm nil)
        t))))

(defun note-tab-shown (tab frame)
  "把 TAB 记成最近使用；表顺序不动。"
  (when (and tab (member tab (frame-tabs frame) :test #'eq))
    (setf (frame-tab-history frame)
          (cons tab (remove tab (frame-tab-history frame) :test #'eq))))
  tab)

(defun note-tab-for-page (page frame)
  "页面 PAGE 已显示：补标签并记历史；临时页/辅助面不登记。"
  (let ((tab (tab-for-page page frame)))
    (when tab (note-tab-shown tab frame))
    tab))

(defun pane-current-tab (pane &optional (frame eikonal.clim:*application-frame*))
  "PANE 当前 session 对应的标签；临时页/辅助页给 NIL。"
  (let* ((session (and pane
                       (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (and document (tab-for-page document frame))))

(defun frame-current-tab (&optional (frame eikonal.clim:*application-frame*))
  "活动编辑窗格当前的标签。临时页显示时它不是标签，给 NIL。"
  (let* ((pane (or (frame-main-surface-pane frame)
                   (and (fboundp 'editor-window) (editor-window frame))))
         (session (and pane
                       (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (and document (tab-for-page document frame))))

(defun tab-temporary-page-open-p (frame)
  "FRAME 现在是否有一张临时整页（dired/清单）盖在编辑区上。"
  (or (and (fboundp 'temporary-document-open-p)
           (funcall (symbol-function 'temporary-document-open-p) frame))
      (and (fboundp '%temporary-window-of-frame)
           (funcall (symbol-function '%temporary-window-of-frame) frame))))

(defun tab-session-eligible-p (frame session)
  "SESSION 是正常编辑页、而且当前不是临时页/聊天输入框时，才入标签表。"
  (and (typep frame 'eikonal)
       session
       (let ((page (base:session-document session)))
         (and page
              (not (eq page (frame-chat-input-buffer frame)))
              (not (tab-temporary-page-open-p frame))))))

(defun register-session-tab (frame session)
  "页面显示进编辑窗格时登记成标签；只登记，不改窗格状态。返回标签或 NIL。"
  (when (tab-session-eligible-p frame session)
    (let* ((page (base:session-document session))
           (existing (tab-for-page page frame)))
      (or existing
          (let ((tab (make-editor-tab
                      page
                      :mode (if (typep page 'base:buffer)
                                (base:buffer-mode page)
                                (base:session-mode session))
                      :backend (if (typep page 'base:buffer)
                                   :buffer
                                   (base:session-backend session))
                      :read-only (if (typep page 'base:buffer)
                                     (base:buffer-read-only-p page)
                                     (base:session-read-only-p session))
                      :frame frame)))
            ;; 标签数可能刚跨过显隐阈值。刷新器会在未 graft 的 frame 上自行跳过。
            (when (fboundp 'refresh-tab-bar)
              (funcall (symbol-function 'refresh-tab-bar) frame))
            tab)))))

(defun note-current-page-tab (&optional (frame eikonal.clim:*application-frame*))
  "启动后把主编辑区的页面补进标签表并记入历史。"
  (when (typep frame 'eikonal)
    (let* ((pane (or (frame-main-surface-pane frame)
                     (and (fboundp 'editor-window) (editor-window frame))))
           (session (and pane
                         (eikonal.editor.surface:document-surface-session pane)))
           (tab (and session (register-session-tab frame session))))
      (when tab
        (note-tab-shown tab frame)
        (when (fboundp 'refresh-tab-bar)
          (funcall (symbol-function 'refresh-tab-bar) frame)))
      tab)))

(defun note-tab-focus-changed (&optional (frame eikonal.clim:*application-frame*))
  "活动编辑窗格换了：标签条高亮和最近使用跟着换；不改页面内容。"
  (when (typep frame 'eikonal)
    (let ((tab (frame-current-tab frame)))
      (when tab (note-tab-shown tab frame)))
    (when (fboundp 'maybe-refresh-tab-bar)
      (funcall (symbol-function 'maybe-refresh-tab-bar) frame)))
  frame)

(defun tab-other-than (tab frame)
  "给定 TAB，返回另一张可切过去的标签；没有别的给 NIL。"
  (let* ((tabs (frame-tabs frame))
         (remaining (remove tab tabs :test #'eq)))
    (when remaining
      (or (find-if (lambda (candidate)
                     (and (member candidate remaining :test #'eq)
                          (not (eq candidate tab))))
                   (frame-tab-history frame))
          (let ((at (position tab tabs :test #'eq)))
            (or (and at (nth (1+ at) tabs))
                (and at (> at 0) (nth (1- at) tabs))
                (first remaining)))))))

(defun tab-names (&optional (frame eikonal.clim:*application-frame*))
  "C-x b 的补全候选：标签标题。"
  (loop for tab in (frame-tabs frame)
        collect (tab-title tab)))

(defun tab-for-designator (name &optional (frame eikonal.clim:*application-frame*))
  "按标题找标签；也接受完整路径或文件名（tree 页面标题可能重名）。"
  (let ((name (and (stringp name) name)))
    (and name (plusp (length name))
         (or (find name (frame-tabs frame)
                   :key #'tab-title :test #'string=)
             (find-if (lambda (tab)
                        (let* ((path (tab-page-path tab))
                               (text (and path (namestring path))))
                          (and text
                               (or (string= name text)
                                   (string= name (file-namestring path))))))
                      (frame-tabs frame))))))

(defun switch-to-tab-by-name (name &optional (frame eikonal.clim:*application-frame*))
  "按名字切标签；不认识的名字开一张同名 scratch 标签（C-x b 的 Emacs 语义）。
返回标签或 NIL（空名字/取消）。"
  (when (and (stringp name) (plusp (length name)))
    (let ((tab (tab-for-designator name frame)))
      (if tab
          (progn
            (show-tab tab frame :ensure-editor-visible t)
            tab)
          (let ((buffer (make-new-buffer frame name)))
            (when (and (not (frame-editor-visible-p frame))
                       (fboundp 'set-editor-visible))
              (funcall (symbol-function 'set-editor-visible) frame t))
            (show-buffer buffer frame)
            (tab-for-page buffer frame))))))

;;; ---------------------------------------------------------------------------
;;; 视图快照：每窗格、每标签一份
;;; ---------------------------------------------------------------------------

(defstruct (tab-view-snapshot (:constructor make-tab-view-snapshot))
  caret
  selection
  scroll
  font-profile)

(defun tab-view-snapshot-for (pane tab)
  (and pane tab
       (gethash tab (eikonal.editor.surface:document-surface-tab-views pane))))

(defun capture-session-view (session)
  (let ((state (and session (base:session-view-state session))))
    (when state
      (make-tab-view-snapshot
       :caret (base:view-state-caret state)
       :selection (base:view-state-selection state)
       :scroll (base:view-state-scroll state)
       :font-profile (base:view-font-profile state)))))

(defun sync-buffer-point-to-caret (page caret)
  "让 buffer 自己的 point 跟 session caret 对齐；line view / 模式行会读 point。"
  (when (and (typep page 'base:buffer) caret)
    (with-noted-errors ()
      (multiple-value-bind (line column)
          (eikonal.editor.surface:document-position-line-column page caret)
        (edit:move-cursor-to-line (edit:point page) line column)))))

(defun apply-tab-view-snapshot (session snapshot)
  "把快照写进新 SESSION 的 view state；不碰正文/标签。"
  (when snapshot
    (let* ((state (base:session-view-state session))
           (caret (tab-view-snapshot-caret snapshot)))
      (when caret
        (base:session-set-caret session caret))
      (setf (base:view-state-selection state)
            (tab-view-snapshot-selection snapshot)
            (base:view-state-scroll state)
            (or (tab-view-snapshot-scroll snapshot) 0)
            (base:view-font-profile state)
            (tab-view-snapshot-font-profile snapshot))
      (sync-buffer-point-to-caret (base:session-document session) caret)))
  session)

(defun remember-tab-view (frame pane)
  "切换前把 PANE 当前标签的视图写进窗格快照。临时页不算标签。"
  (when (and (typep frame 'eikonal) pane)
    (let* ((tab (pane-current-tab pane frame))
           (session (and tab
                         (eikonal.editor.surface:document-surface-session pane))))
      (when (and tab session)
        (let ((snapshot (capture-session-view session)))
          (when snapshot
            (setf (gethash tab (eikonal.editor.surface:document-surface-tab-views pane))
                  snapshot))))))
  pane)

(defun forget-tab-view-snapshots (frame tab)
  "关闭标签后清掉所有窗格对它的快照。"
  (dolist (pane (eikonal.clim.esa.frame:windows frame))
    (remhash tab (eikonal.editor.surface:document-surface-tab-views pane)))
  tab)

(defun restore-stored-page-position (tab session)
  "标签没有窗格快照时，按现有 PAGE-POSITION 表找它上次离开的位置。"
  (let* ((path (tab-page-path tab))
         (page (tab-page tab)))
    (when (and path (fboundp 'restore-page-position))
      (multiple-value-bind (caret scroll)
          (funcall (symbol-function 'restore-page-position) page :path path)
        (when caret
          (base:session-set-caret session caret)
          (setf (base:view-state-scroll (base:session-view-state session))
                (or scroll 0))
          (sync-buffer-point-to-caret page caret)
          t)))))

(defun make-tab-session (tab)
  "用标签保存的页面/mode/backend/read-only 建 session，不重新读盘。
页面对象就是标签持有那份，tree 文档的未保存修改因此不会被替换。"
  (let* ((page (tab-page tab))
         (mode (tab-page-mode tab)))
    (cond
      ((typep page 'base:buffer)
       (if (and (eikonal.editor.surface:document-main-mode-p mode)
                (not (base:buffer-read-only-p page)))
           (base:make-buffer-document-session page :mode mode)
           (eikonal.editor.surface:make-read-only-session page)))
      (t
       (base:make-document-session
        page
        :mode mode
        :backend (tab-backend tab)
        :read-only (tab-read-only-p tab))))))

(defun prepare-tab-session (pane tab)
  "给 PANE 准备 TAB 的 session，并恢复该窗格的快照/页面位置。"
  (let* ((session (make-tab-session tab))
         (snapshot (tab-view-snapshot-for pane tab)))
    (if snapshot
        (apply-tab-view-snapshot session snapshot)
        (restore-stored-page-position tab session))
    session))

(defun install-tab-session-in-pane (frame pane tab &key (note-history t))
  "把 TAB 装进 PANE；PANE 是活动编辑窗格时更新 frame 的主 session 槽。
关闭替换、分窗替换共用这里；普通切页对 buffer 仍走 SHOW-BUFFER 以保留
line view 等既有分支。"
  (let* ((page (tab-page tab))
         (session (prepare-tab-session pane tab))
         (active (eq pane (frame-main-surface-pane frame))))
    (if active
        (progn
          (eikonal.editor.surface:install-main-document-surface
           frame pane session
           :tree-document (and (typep page 'base:tree-document) page)
           :fallback-buffer (and (typep page 'base:buffer) page))
          (eikonal.editor.surface:document-surface-sync-command-table frame))
        (eikonal.editor.surface:document-surface-set-session pane session))
    (when note-history
      (note-tab-shown tab frame))
    tab))

(defun restore-tab-view-in-pane (frame pane &optional tab)
  "显示完 TAB 的 session 后套回该窗格的视图快照；返回是否恢复。
PANE 当前显示哪个页面就查哪张标签，供 SHOW-BUFFER 的主路径接入。"
  (when (and (typep frame 'eikonal) pane)
    (let* ((tab (or tab (pane-current-tab pane frame)))
           (snapshot (and tab (tab-view-snapshot-for pane tab)))
           (session (and snapshot
                         (eikonal.editor.surface:document-surface-session pane))))
      (when (and snapshot session)
        (apply-tab-view-snapshot session snapshot)
        t))))

(defun close-temporary-overlay-before-switch (frame)
  "切页之前离开临时整页；它自己的 close 路径负责还原下层标签视图。"
  (when (and (tab-temporary-page-open-p frame)
             (fboundp 'close-temporary-page))
    (funcall (symbol-function 'close-temporary-page) frame))
  frame)

(defun note-page-position-before-switch (frame)
  (when (and (typep frame 'eikonal) (fboundp 'note-current-page-position))
    (funcall (symbol-function 'note-current-page-position) frame))
  frame)

(defun show-tab (tab &optional (frame eikonal.clim:*application-frame*)
                        &key (ensure-editor-visible t) (note-history t))
  "在活动编辑窗格切到 TAB；buffer 走 SHOW-BUFFER，tree/builder 用保存的页面重建。
不抢焦点；鼠标标签条另有显式焦点转移。"
  (unless (and (typep frame 'eikonal)
               (member tab (frame-tabs frame) :test #'eq))
    (return-from show-tab nil))
  (close-temporary-overlay-before-switch frame)
  (when (and ensure-editor-visible
             (not (frame-editor-visible-p frame))
             (fboundp 'set-editor-visible))
    (funcall (symbol-function 'set-editor-visible) frame t))
  (let* ((pane (or (frame-main-surface-pane frame)
                   (and (fboundp 'editor-window) (editor-window frame))))
         (page (tab-page tab)))
    (remember-tab-view frame pane)
    (note-page-position-before-switch frame)
    (if (typep page 'base:buffer)
        (show-buffer page frame pane)
        (install-tab-session-in-pane frame pane tab :note-history nil))
    (when note-history
      (note-tab-shown tab frame))
    ;; 一次切换只在这里收尾：聊天面板按新锚点重挂，底栏/标签条跟当前页走。
    ; swallow-ok: chat panel refresh is display-only; tab switch already committed
    (ignore-errors (%chat-call "REFRESH-CHAT-PANEL" frame))
    (refresh-info-panes frame)
    (when (fboundp 'refresh-tab-bar)
      (funcall (symbol-function 'refresh-tab-bar) frame))
    tab))

(defun tab-step-target (count &optional (frame eikonal.clim:*application-frame*))
  (let* ((tabs (frame-tabs frame))
         (current (frame-current-tab frame))
         (at (or (position current tabs :test #'eq) 0)))
    (when tabs
      (nth (mod (+ at count) (length tabs)) tabs))))

(defun tab-step (count)
  (let* ((frame eikonal.clim:*application-frame*)
         (target (tab-step-target count frame)))
    (if target
        (show-tab target frame)
        (display-message "只有一张标签。"))))

(defun new-tab-in-frame (&optional (frame eikonal.clim:*application-frame*))
  "新建一张 scratch 标签并显示。"
  (close-temporary-overlay-before-switch frame)
  (when (and (not (frame-editor-visible-p frame))
             (fboundp 'set-editor-visible))
    (funcall (symbol-function 'set-editor-visible) frame t))
  (let ((buffer (make-new-buffer frame)))
    (show-buffer buffer frame)
    (refresh-info-panes frame)
    (when (and (typep frame 'eikonal)
               (fboundp 'refresh-tab-bar))
      (funcall (symbol-function 'refresh-tab-bar) frame))
    buffer))

;;; ---------------------------------------------------------------------------
;;; 关闭标签（buffer 与 tree/builder 同一路径）
;;; ---------------------------------------------------------------------------

(defun tab-close-confirm (tab frame)
  "关闭前的 Save / Discard / Cancel。只读/未修改直接通过。"
  (let ((page (tab-page tab)))
    (cond
      ((or (not *confirm-kill-modified-buffer*)
           (tab-read-only-p tab)
           (not (tab-modified-p tab)))
       t)
      ((typep page 'base:buffer)
       (confirm-kill-modified-buffer page frame))
      (t
       (let ((answer
               (or (and *kill-modified-buffer-answerer*
                        (funcall *kill-modified-buffer-answerer* page))
                   (eikonal.clim:menu-choose
                    '(("Save" :value :save)
                      ("Discard" :value :discard)
                      ("Cancel" :value :cancel))
                    :associated-window (and frame
                                            (eikonal.clim:frame-top-level-sheet frame))
                    :label (format nil "~a has unsaved changes" (tab-title tab))
                    :default-item :cancel))))
         (if (eq answer :save)
             (handler-case
                 ;; TREE-DOCUMENT-SAVE 在外部变更冲突里选 :cancel 时返回 NIL；
                 ;; 没写盘不能当成保存成功把标签关掉。
                 (if (base:document-save page)
                     t
                     (progn
                       (display-message "保存取消；标签保留。")
                       nil))
               (error (condition)
                 (display-message "存不了：~a" condition)
                 nil))
             (eq answer :discard)))))))

(defun tab-choose-replacement (frame target &optional replacement-page)
  "关闭 TARGET 后供显示它的窗格换到的标签；不创建新页。"
  (let ((remaining (remove target (frame-tabs frame) :test #'eq)))
    (or (and replacement-page
             (not (eq replacement-page (tab-page target)))
             (find-if (lambda (tab)
                        (and (member tab remaining :test #'eq)
                             (eq (tab-page tab) replacement-page)))
                      (frame-tabs frame)))
        (find-if (lambda (tab) (member tab remaining :test #'eq))
                 (frame-tab-history frame))
        (let* ((tabs (frame-tabs frame))
               (at (position target tabs :test #'eq)))
          (or (and at (nth (1+ at) tabs)
                   (not (eq (nth (1+ at) tabs) target))
                   (nth (1+ at) tabs))
              (and at (> at 0) (nth (1- at) tabs))
              (first remaining))))))

(defun tab-make-replacement-scratch (frame)
  "关闭最后一页时，新建一张 scratch 标签接替（不显示，交给调用方装入窗格）。"
  (let* ((buffer (make-new-buffer frame))
         (tab (ensure-tab-for-buffer buffer frame)))
    (when (fboundp 'refresh-tab-bar)
      (funcall (symbol-function 'refresh-tab-bar) frame))
    tab))

(defun close-tab-entry (tab frame &key (confirm t) replacement-page)
  "关闭一张标签：确认、从表/历史/窗格视图里摘掉、装替换页并运行清理。
返回替换标签；取消关闭返回 NIL。"
  (unless (and (typep frame 'eikonal)
               (member tab (frame-tabs frame) :test #'eq))
    (return-from close-tab-entry nil))
  (when (and confirm (not (tab-close-confirm tab frame)))
    (return-from close-tab-entry nil))
  (let* ((page (tab-page tab))
         (affected (loop for pane in (eikonal.clim.esa.frame:windows frame)
                         for session = (eikonal.editor.surface:document-surface-session pane)
                         when (and session
                                   (eq (base:session-document session) page))
                           collect pane))
         (replacement (tab-choose-replacement frame tab replacement-page)))
    (when (and (null replacement) (frame-tabs frame))
      ;; 表里只剩被关的那一张：先建替换页。没有 remaining 但也不该拆掉 frame 的
      ;; 编辑面，所以总是留一张 scratch。
      (setf replacement (tab-make-replacement-scratch frame)))
    (remove-tab-change-watcher tab)
    (setf (frame-tabs frame) (remove tab (frame-tabs frame) :test #'eq)
          (frame-tab-history frame) (remove tab (frame-tab-history frame) :test #'eq))
    (forget-tab-view-snapshots frame tab)
    ;; 页面关闭的清理。tree/builder 页面没有 buffer-closed-hook 的对应物，另外
    ;; 清掉可能留下的 tree-frame 登记；buffer 走现有 hook 与 buffer 顺序表。
    (if (typep page 'base:buffer)
        (progn
          (setf (frame-buffer-order frame)
                (remove page (frame-buffer-order frame) :test #'eq))
          (handler-case
              (base:run-hook-for-buffer base:buffer-closed-hook page
                                        (with-noted-errors () (doc:document-pathname page)))
            (error (condition)
              (display-message "关闭钩子出错：~a" condition))))
        (when (boundp '*tree-document-frames*)
          (setf *tree-document-frames*
                (remove-if (lambda (entry)
                             (and (eq (cdr entry) frame)
                                  (tab-page-path tab)
                                  (equal (pathname (car entry))
                                         (pathname (tab-page-path tab)))))
                           *tree-document-frames*))))
    (when replacement
      ;; 显示被关页面的每个窗格都换成同一张替换标签；不拆窗，不碰别的窗格。
      (dolist (pane affected)
        (install-tab-session-in-pane frame pane replacement :note-history nil))
      (when affected
        (note-tab-shown replacement frame)))
    ; swallow-ok: chat panel refresh is display-only; tab close already committed
    (ignore-errors (%chat-call "REFRESH-CHAT-PANEL" frame))
    (refresh-info-panes frame)
    (when (fboundp 'refresh-tab-bar)
      (funcall (symbol-function 'refresh-tab-bar) frame))
    replacement))

(defun close-current-tab (frame &key (confirm t))
  (let ((tab (frame-current-tab frame)))
    (cond
      ((null tab)
       ;; 临时整页不是标签；关闭命令在这里只收掉那一层，不误关下面的标签。
       (if (tab-temporary-page-open-p frame)
           (progn (close-temporary-overlay-before-switch frame)
                  (when (fboundp 'refresh-tab-bar)
                    (funcall (symbol-function 'refresh-tab-bar) frame))
                  t)
           (progn (display-message "没有可关闭的标签。") nil)))
      (t (close-tab-entry tab frame :confirm confirm)))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(define-user-command (new-tab :name "New tab" :command-table global-table
                              :safety :write :approval :never :undo-group nil
                              :agent-callable :no)
    ()
  "新建一张 scratch 标签并显示（C-M-N）。"
  (new-tab-in-frame))

(define-user-command (next-tab :name "Next tab" :command-table global-table
                               :safety :read :approval :never :agent-callable :no)
    ()
  "切到下一张标签（C-TAB）；绕回表头。"
  (tab-step 1))

(define-user-command (previous-tab :name "Previous tab" :command-table global-table
                                   :safety :read :approval :never :agent-callable :no)
    ()
  "切到上一张标签（C-S-TAB）；绕回表尾。"
  (tab-step -1))

(define-user-command (close-tab :name "Close tab" :command-table global-table
                                :safety :write :approval :never :agent-callable :no)
    ()
  "关闭当前标签（C-M-W）。确认后一个页面也不会留下空编辑面；最后一张会被
新的 scratch 接替。"
  (close-current-tab eikonal.clim:*application-frame*))

(bind-key 'global-table '(:tab :control) 'next-tab)
(bind-key 'global-table '(:tab :control :shift) 'previous-tab)
(set-key 'new-tab 'global-table '((#\n :control :meta)))
(set-key 'close-tab 'global-table '((#\w :control :meta)))
