;;; 把主题的 face 接到已打开的窗格上：换底色、换默认前景、丢掉旧的布局并重画。
;;;
;;; 主题系统（EIKONAL.THEME）不知道窗格，窗格也不知道主题文件；这个文件是两者之间
;;; 的胶水。它由 EIKONAL.EDITOR.BASE 加载，早于 GUI.LISP，所以 ADOPT-FRAME 可以调用
;;; APPLY-THEME-TO-FRAME；命令层的主题列表/切换在 THEMES.LISP。
(cl:in-package #:eikonal.editor.base)

(defun theme-color-luminance (color)
  "粗略算一个 CLIM color 的亮度，用来决定按浅色还是深色挑 defface 规格。"
  (handler-case
      (multiple-value-bind (red green blue)
          (eikonal.clim:color-rgb color)
        (+ (* 0.2126 red) (* 0.7152 green) (* 0.0722 blue)))
    (error () 1.0)))

(defun theme-refresh-view (pane)
  "让 PANE 上挂的视图忘掉旧的字体/布局。

主题改了 face，但布局缓存只按内容和装饰算键（见 FUNDAMENTAL-VIEW 的
COMPUTE-LINE-LAYOUT-KEY）；不主动丢缓存的话，换主题后行高/字宽仍是旧的。INVALIDATE-LAYOUT
在 FUNDAMENTAL-VIEW 系统里，编辑器核心不依赖它，所以按运行时符号找。
DOCUMENT-SURFACE-PANE 的版面按 document revision / 宽度缓存，face 变了 revision
不动，这里也显式丢掉它的缓存。"
  (when (typep pane 'document-surface-pane)
    (ignore-errors (invalidate-document-surface-layout pane)))
  (let* ((clim-view (ignore-errors (eikonal.clim:stream-default-view pane)))
         (history (and clim-view
                       (typep clim-view 'eikonal.clim.view)
                       (ignore-errors (output-history clim-view))))
         (invalidate (find-symbol "INVALIDATE-LAYOUT"
                                  "EIKONAL.EDITOR.FUNDAMENTAL-VIEW")))
    (when (and history (fboundp invalidate))
      (ignore-errors (funcall invalidate history 0)))))

(defvar *theme-applied-background* nil
  "上一次主题应用后的窗格底色；用来区分「主题设的底色」和窗格自己特意设的底色。")

(defun theme-color-equal-p (left right)
  (and left right
       (handler-case
           (equal (multiple-value-list (eikonal.clim:color-rgb left))
                  (multiple-value-list (eikonal.clim:color-rgb right)))
         (error () (eq left right)))))

(defun theme-pane-tree (pane)
  "PANE 和它的所有子窗格；用于把 rack 里的叶子窗格也遍历到。"
  (cons pane
        (loop for child in (ignore-errors (eikonal.clim:sheet-children pane))
              append (theme-pane-tree child))))

(defun theme-frame-panes (frame)
  "Frame 里要重算的窗格列表（含嵌套窗格）。

FRAME-PANES 在只有一个 pane 的 frame（比如 DOCUMENT-WINDOW）上可能直接返回那个 pane，
而它可能是包着 DOCUMENT-WINDOW-PANE 的 rack；所以这里统一成列表并展开子窗格。"
  (let ((panes (or (ignore-errors (eikonal.clim:frame-current-panes frame))
                   (ignore-errors (eikonal.clim:frame-panes frame)))))
    (remove-duplicates
     (cond ((null panes) '())
           ((listp panes)
            (loop for pane in panes append (theme-pane-tree pane)))
           (t (theme-pane-tree panes)))
     :test #'eq)))

(defun theme-pane-mode-line-p (pane)
  "这块窗格是不是底部/顶部那条 mode line（含 AI 顶栏）。"
  (ignore-errors (typep pane 'eikonal.editor.base::info-pane)))

(defun theme-set-pane-colors (pane background foreground)
  "把 PANE 的底色/默认前景换掉；失败只跳过，不影响主题切换。"
  (ignore-errors (setf (eikonal.clim:pane-background pane) background))
  (ignore-errors (setf (eikonal.clim:medium-background pane) background))
  (ignore-errors (setf (eikonal.clim:medium-foreground pane) foreground)))

(defun apply-theme-to-frame (&optional frame)
  "把当前主题应用到 FRAME 的所有窗格，并强制重画；返回 FRAME。

没有 frame（启动早期、批处理）时什么都不做。单个窗格设置失败只跳过它：主题切换不能
因为某一种窗格（比如还没 graft 的）失败而整体回滚。"
  (let ((frame (or frame eikonal.clim:*application-frame*)))
    (when frame
      (let* ((initial (or (ignore-errors
                            (theme:face-background-ink :default nil))
                          eikonal.clim:+white+))
             (background-mode (if (< (theme-color-luminance initial) 0.5)
                                  :dark
                                  :light)))
        ;; 先改显示条件，再取一次颜色：defface 里按时段分的默认值会跟着变。
        (setf theme:*theme-display-background* background-mode)
        (let ((background (or (ignore-errors
                                (theme:face-background-ink :default nil))
                              eikonal.clim:+white+))
              (foreground (or (ignore-errors
                                (theme:face-ink :default :foreground nil))
                              eikonal.clim:+black+)))
          (dolist (pane (theme-frame-panes frame))
            (if (theme-pane-mode-line-p pane)
                ;; 底部/顶部 mode line 走 `mode-line` face，而不是正文的 `default`。
                (theme-set-pane-colors
                 pane
                 (or (ignore-errors (theme:face-background-ink :mode-line nil))
                     background)
                 (or (ignore-errors (theme:face-ink :mode-line :foreground nil))
                     foreground))
                (progn
                  ;; 只改「底色还是上一个主题/默认白」的窗格；分隔线、聊天卡片这类
                  ;; 特意设过颜色的窗格保持自己的颜色。
                  (let ((old (ignore-errors (eikonal.clim:pane-background pane))))
                    (when (or (null old)
                              (theme-color-equal-p old eikonal.clim:+white+)
                              (and *theme-applied-background*
                                   (theme-color-equal-p old *theme-applied-background*)))
                      (ignore-errors
                       (setf (eikonal.clim:pane-background pane) background))
                      (ignore-errors
                       (setf (eikonal.clim:medium-background pane) background))))
                  (ignore-errors
                   (setf (eikonal.clim:medium-foreground pane) foreground))))
            (theme-refresh-view pane))
          (setf *theme-applied-background* background)
          (dolist (pane (theme-frame-panes frame))
            (ignore-errors
             (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))
    frame))

(defun load-configured-theme ()
  "读 EIKONAL_THEME 并加载主题；出错只警告，不挡启动。"
  (let ((name (uiop:getenv "EIKONAL_THEME")))
    (when (and name (plusp (length name)))
      (handler-case
          (progn
            (theme:load-theme name)
            (format t "~&=== THEME-LOADED: ~a ===~%" name))
        (error (condition)
          (format *error-output* "~&!!! 加载主题 ~a 失败：~a~%" name condition)
          (finish-output *error-output*)))
      t)))

(theme:add-theme-change-hook #'apply-theme-to-frame)
