;;; 分窗/关窗：复制 session、替换孩子、只留一块。
;;; 布局与树操作见 WINDOWS-LAYOUT.LISP / WINDOWS-TREE.LISP。
(cl:in-package #:eikonal.editor.base)


(defun clone-document-session-view (session)
  "同一 document 的新 session，复制当前 view state；分窗各窗独立光标/滚动。"
  (let ((new (base:make-document-session
              (base:session-document session)
              :mode (base:session-mode session)
              :backend (base:session-backend session)
              :read-only (base:session-read-only-p session)))
        (old-state (base:session-view-state session)))
    (base:session-set-caret new (base:view-state-caret old-state))
    (setf (base:view-state-selection (base:session-view-state new))
          (base:view-state-selection old-state)
          (base:view-state-scroll (base:session-view-state new))
          (base:view-state-scroll old-state)
          ;; 分窗继承这扇窗口显式选的字体；新窗格之后可以各改各的。
          (base:view-font-profile (base:session-view-state new))
          (base:view-font-profile old-state))
    new))

(defun split-surface-window (frame window direction)
  "把 surface 窗格分成两块：新块用同一 document 的独立 session（光标/滚动各自独立）。

T8d-2：新块**直接**造 surface（不再先造 text-pane + fundamental 视图再换掉）。"
  (let* ((old-session (eikonal.editor.surface:document-surface-session window))
         (document (and old-session (base:session-document old-session))))
    (unless (and document (base:document-saveable-p document))
      (display-message "这块 surface 没有可复制的 document")
      (return-from split-surface-window nil))
    (let* ((rack (frame-split-rack frame))
           (vertical (eq direction :vertical))
           (surface (let ((eikonal.clim:*application-frame* frame))
                      (eikonal.clim:make-pane
                       'eikonal.editor.surface:document-surface-pane
                       :display-function 'eikonal.editor.surface:document-surface-display)))
           (group (let ((eikonal.clim:*application-frame* frame))
                    (eikonal.clim:make-pane 'hrack-pane))))
      (setf (eikonal.editor.surface:document-surface-session surface)
            (clone-document-session-view old-session))
      (eikonal.clim:sheet-adopt-child group surface)
      (if (eq (rack-direction rack) direction)
          ;; 同方向：新分组成为现有 rack 的**最后一个**兄弟（用户预期新窗格在右侧/下方）。
          (let ((before (copy-list (eikonal.clim:sheet-children rack))))
            (eikonal.clim:sheet-adopt-child rack group)
            (eikonal.clim:reorder-sheets rack (append before (list group))))
          ;; 换方向：新的外层 rack 把整个现有 rack 装进去（必须 REPLACE-CHILD，
          ;; 见 SPLIT-WINDOW-IN-FRAME 的注释）。
          (let ((outer (eikonal.clim:make-pane
                        (if vertical 'eikonal.clim:manual-vrack-pane
                            'eikonal.clim:manual-hrack-pane)))
                (parent (eikonal.clim:sheet-parent rack)))
            (replace-child parent rack outer)
            (eikonal.clim:sheet-adopt-child outer rack)
            (eikonal.clim:sheet-adopt-child outer group)
            (eikonal.clim:reorder-sheets outer (list rack group))
            (setf (frame-split-rack frame) outer)))
      (push surface (frame-main-surface-extra-panes frame))
      ;; FM2 S2：新 pane 进 manager；active 仍由点击/C-x o 决定。
      (with-noted-errors ()
        (eikonal.editor.surface:frame-focus-register-pane frame surface))
      (relayout-frame frame)
      (eikonal.clim:redisplay-frame-pane frame surface :force-p t)
      surface)))

(defun rotate-partition-rack (rack)
  "Flip every partition level between manual-hrack and manual-vrack.

Group racks (children are surfaces/gutters, not all racks) are left alone, so
each window's internal group keeps its orientation."
  (if (not (rack-of-groups-p rack))
      rack
      (let ((new (eikonal.clim:make-pane
                  (if (typep rack 'eikonal.clim:hrack-pane)
                      'eikonal.clim:manual-vrack-pane
                      'eikonal.clim:manual-hrack-pane))))
        (dolist (child (copy-list (eikonal.clim:sheet-children rack)))
          (eikonal.clim:sheet-disown-child rack child)
          (eikonal.clim:sheet-adopt-child new (rotate-partition-rack child)))
        new)))

(defun rotate-window-in-frame (&optional (frame eikonal.clim:*application-frame*))
  "Rotate the split layout: side-by-side becomes stacked and vice versa."
  (let* ((old (frame-split-rack frame))
         (parent (and old (eikonal.clim:sheet-parent old))))
    (when (and old parent (rack-of-groups-p old)
               (> (length (eikonal.clim:sheet-children old)) 1))
      (let ((new (rotate-partition-rack old)))
        (replace-child parent old new)
        (setf (frame-split-rack frame) new)
        (relayout-frame frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        t))))

(defun split-window-in-frame (&optional (frame eikonal.clim:*application-frame*)
                       (direction :horizontal)
                       ;; EDITOR-WINDOW，不是 PRESENT-WINDOW：字交给聊天输入框时后者指的
                       ;; 是输入框，照着它分就把面板底下那个框分成两块了（见 GUI.LISP）。
                       (window (editor-window frame)))
  "把当前窗格一分为二：新的一块显示同一个缓冲区，插在旁边（:horizontal）或下面（:vertical）。

现有窗格一律不动，只**添兄弟**：同方向就往现有 rack 里加一个分组；换方向就造一个新的
外层 rack，把整个现有 rack 装进去。（这不是因为「搬动过的窗格不能重绘」——那个结论来自
量错坐标系；真正要紧的是每块文本窗格的父级必须是 scroller，见 MAKE-WINDOW。）"
  ;; T8d-2：分窗只支持 surface。主窗格现在从开窗起就是 surface；路过 text-pane 的调用
  ;; （比如审计手里的旧窗格引用）也归到主 surface 上。
  (let ((target (cond ((typep window 'eikonal.editor.surface:document-surface-pane) window)
                      ((frame-main-surface-pane frame))
                      (t nil))))
    (if target
        (split-surface-window frame target direction)
        (progn
          (display-message "这块窗格不能分窗（只支持 document surface）")
          nil))))

(defun other-window-in-frame (&optional (frame eikonal.clim:*application-frame*))
  "切到下一块编辑窗格（C-x o）。返回新窗格；只有一块时不动给 NIL。

焦点切换复用 FOCUS-EDITOR-PANE：它同时换 main-surface-pane/session、派生
EDITOR-WINDOW 与 FOCUS-TARGET，并重画旧/新两块的活动光标。"
  (let* ((windows (eikonal.clim.esa.frame:windows frame))
         (current (editor-window frame)))
    (when (> (length windows) 1)
      (let* ((index (or (position current windows :test #'eq) 0))
             (next (nth (mod (1+ index) (length windows)) windows)))
        (eikonal.editor.surface::focus-editor-pane frame next)
        (eikonal.clim:redisplay-frame-pane frame next :force-p t)
        next))))

(defun window-group-of (frame window)
  "WINDOW 所属的那个**分组**。

窗格夹在自己的 scroller 里（scroller 又和分界一起装在一个分组里），所以要把一块窗格
从布局里拿掉，得拿掉**整个分组**，不能只摘窗格。

**要一路往下走到分组那一层** ✓：分区是嵌套的，split rack 的直接孩子可能不是分组，而是
一层「装着分组的 rack」（换方向分区时就是这样长出来的）。只找「直接孩子里包含 WINDOW
的那一个」✗ 会命中那层 rack ✗ —— 于是 `DELETE-WINDOW` 把**整层 rack 连同里面的其它
窗格**一起摘掉 ✗（实测混合分区下关一块：树里只剩一块窗格，而 frame 还认到两块 ——
那些视图的 `window` 槽指着已经不在树里的窗格 ✗，下一次关窗就报 `(SHEET-PARENT NIL)` ✗）。

判据用 `RACK-OF-GROUPS-P`：孩子**全是 rack** 的就是那层 rack，继续往下；分组的孩子里
有 scroller / gutter / 分界，不全是 rack，就是它 ✓。"
  (let ((rack (frame-split-rack frame)))
    (labels ((contains-p (sheet)
               (or (eq sheet window)
                   (some #'contains-p (with-noted-errors () (eikonal.clim:sheet-children sheet))))))
      (let ((kid (find-if #'contains-p (eikonal.clim:sheet-children rack))))
        (loop while (and kid (rack-of-groups-p kid))
              do (setf kid (find-if #'contains-p (eikonal.clim:sheet-children kid))))
        kid))))

(defun delete-window-in-frame (&optional (frame eikonal.clim:*application-frame*)
                        (window (editor-window frame)))
  "关掉 WINDOW；只剩一块时不动。"
  (let ((windows (eikonal.clim.esa.frame:windows frame)))
    (when (and (> (length windows) 1) (member window windows))
      ;; 分窗出来的 surface 没有 view，不能走下面的 VIEW 清理路径。
      (when (typep window 'eikonal.editor.surface:document-surface-pane)
        (cond
          ((member window (frame-main-surface-extra-panes frame))
           (let* ((group (window-group-of frame window))
                  (parent (and group (eikonal.clim:sheet-parent group))))
             (when parent
               (eikonal.clim:sheet-disown-child parent group)
               (tidy-after-removal parent frame)
               (setf (frame-main-surface-extra-panes frame)
                     (remove window (frame-main-surface-extra-panes frame)
                             :test #'eq))
               (relayout-frame frame)
               (eikonal.clim:redisplay-frame-panes frame :force-p t))))
          (t
           ;; 关主 surface：把第一块 extra 提升为主窗格，再摘掉旧主。
           (let ((replacement (first (frame-main-surface-extra-panes frame))))
             (if (null replacement)
                 (display-message "只剩这一块窗格")
                 (progn
                   (setf (frame-main-surface-pane frame) replacement
                         (frame-main-surface-session frame)
                         (eikonal.editor.surface:document-surface-session replacement)
                         (frame-main-surface-extra-panes frame)
                         (remove replacement (frame-main-surface-extra-panes frame)
                                 :test #'eq))
                   (let* ((group (window-group-of frame window))
                          (parent (and group (eikonal.clim:sheet-parent group))))
                     (when parent
                       (eikonal.clim:sheet-disown-child parent group)
                       (tidy-after-removal parent frame)))
                   (setf (eikonal.clim.esa.frame:windows frame)
                         (remove window (eikonal.clim.esa.frame:windows frame)
                                 :test #'eq))
                   (relayout-frame frame)
                   (eikonal.clim:redisplay-frame-panes frame :force-p t)
                   ;; 关掉的是活动窗格：焦点/port focus/point 跟着提升后的窗格。
                   (eikonal.editor.surface::focus-editor-pane
                    frame (frame-main-surface-pane frame)))))))
        ;; FM2 S2：被关掉的 pane 从 manager 摘掉；active 落到合法 pane。
        (with-noted-errors ()
          (eikonal.editor.surface:frame-focus-sync-panes frame))
        (return-from delete-window-in-frame window))
      (let* ((group (window-group-of frame window))
             (parent (eikonal.clim:sheet-parent group)))
        (eikonal.clim:sheet-disown-child parent group)
        ;; 收拾摘完之后留下的空壳与单孩子层（见 TIDY-AFTER-REMOVAL）。
        (tidy-after-removal parent frame)
        (relayout-frame frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)))))

(defun delete-other-surface-windows (frame window)
  "在 surface 分窗里只留 WINDOW；若 WINDOW 是额外窗格，把它提升为主 surface。"
  (let ((primary (frame-main-surface-pane frame)))
    (unless (eq window primary)
      (setf (frame-main-surface-pane frame) window
            (frame-main-surface-session frame)
            (eikonal.editor.surface:document-surface-session window))
      (let ((group (with-noted-errors () (window-group-of frame primary))))
        (when group
          (let ((parent (eikonal.clim:sheet-parent group)))
            (when parent
              (with-noted-errors ()
                (eikonal.clim:sheet-disown-child parent group))))))
      (setf (frame-main-surface-extra-panes frame)
            (remove window (frame-main-surface-extra-panes frame) :test #'eq)))
    (dolist (other (remove window (copy-list (eikonal.clim.esa.frame:windows frame)) :test #'eq))
      (let ((group (with-noted-errors () (window-group-of frame other))))
        (when group
          (let ((parent (eikonal.clim:sheet-parent group)))
            (when parent
              (with-noted-errors ()
                (eikonal.clim:sheet-disown-child parent group)))))))
    (setf (frame-main-surface-extra-panes frame) nil)
    (relayout-frame frame)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    ;; 只留的那块可能刚被提升为主窗格：焦点/port focus 跟着它，别留在关掉的窗格上。
    (eikonal.editor.surface::focus-editor-pane frame window)
    (with-noted-errors ()
      (eikonal.editor.surface:frame-focus-sync-panes frame))
    window))

(defun delete-other-windows-in-frame (&optional (frame eikonal.clim:*application-frame*)
                               (window (editor-window frame)))
  "只留 WINDOW，别的都关掉。"
  (if (and (frame-main-surface-pane frame)
           (typep window 'eikonal.editor.surface:document-surface-pane))
      (delete-other-surface-windows frame window)
      (progn
        (dolist (other (eikonal.clim.esa.frame:windows frame))
          (unless (eq other window)
            (delete-window-in-frame frame other)))
        window)))

