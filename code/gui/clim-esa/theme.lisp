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
  "让 PANE 忘掉按旧 face 量出来的版面缓存。

DOCUMENT-SURFACE-PANE 的版面按 document revision / 宽度缓存；face 变了 revision 不动，
这里显式丢掉它的布局缓存（行高/字宽/字体都跟 face 走）。"
  (when (typep pane 'eikonal.editor.surface:document-surface-pane)
    (bump-style-epoch)
    ;; RK1 S3: the paragraph record cache lives on the pane, not in the layout, so
    ;; invalidating the layout alone leaves records measured under the old face
    ;; available for the next relayout.  The style epoch is in the content key, but
    ;; clearing here makes the invalidation explicit instead of key-dependent.
    (clrhash (eikonal.editor.surface::document-surface-paragraph-record-cache pane))
    (with-noted-errors () (eikonal.editor.surface:document-surface-invalidate-layout pane)))
  ;; T8d-2 之后没有 fundamental view / eikonal.clim.view 这一层，窗格只剩 document surface。
  nil)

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
        (loop for child in (with-noted-errors () (eikonal.clim:sheet-children pane))
              append (theme-pane-tree child))))

(defun theme-frame-panes (frame)
  "Frame 里要重算的窗格列表（含嵌套窗格）。

FRAME-PANES 在只有一个 pane 的 frame（比如 DOCUMENT-WINDOW）上可能直接返回那个 pane，
而它可能是包着 DOCUMENT-WINDOW-PANE 的 rack；所以这里统一成列表并展开子窗格。"
  (let ((panes (or (with-noted-errors () (eikonal.clim:frame-current-panes frame))
                   (with-noted-errors () (eikonal.clim:frame-panes frame)))))
    (remove-duplicates
     (cond ((null panes) '())
           ((listp panes)
            (loop for pane in panes append (theme-pane-tree pane)))
           (t (theme-pane-tree panes)))
     :test #'eq)))

(defun theme-pane-mode-line-p (pane)
  "这块窗格是不是底部/顶部那条 mode line（含 AI 顶栏）。"
  (with-noted-errors () (typep pane 'info-pane)))

(defun theme-pane-layout-container-p (pane)
  "纯布局/视口机器（VRACK / HRACK / CLIPPING-SLOT / SCROLLER / VIEWPORT）—— 它自己不是内容。

  这类窗格的底色只是端口给的默认 `white-smoke`，不是谁特意设的，所以**永远**跟着主题
  走：它们铺满整窗，窗格之间、以及某个子窗格还没画到的地方露出来的都是它的颜色。
  用户 2026-12-14 报的「刚启动背景偏灰，动两下才正常」「刚打开的时候输入框是灰色的」
  就是它：启动第一帧转录窗格/输入框还没画，露出来的整片是它们的 `white-smoke`
  （#F5F5F5），第一次输入触发重画才被盖上。"
  (with-noted-errors ()
    (or (typep pane 'eikonal.clim:vrack-pane)
        (typep pane 'eikonal.clim:hrack-pane)
        (typep pane 'eikonal.clim:clipping-slot-pane)
        (typep pane 'eikonal.clim:scroller-pane)
        (typep pane 'eikonal.clim.extensions:viewport-pane))))

(defun theme-container-panes (frame)
  "top-level sheet 下所有布局容器，**含 frame 自己那层 VRACK**。

  `theme-frame-panes` 只走 frame 的内容窗格，走不到铺满整窗的那层 VRACK/HRACK —— 它们
  露白的地方就是窗口背景，所以单独收一遍。"
  (let ((panes '()))
    (labels ((walk (pane)
               (when pane
                 (when (theme-pane-layout-container-p pane) (push pane panes))
                 (dolist (child (with-noted-errors () (eikonal.clim:sheet-children pane)))
                   (walk child)))))
      (walk (with-noted-errors () (eikonal.clim:frame-top-level-sheet frame))))
    (nreverse panes)))

(defun theme-set-pane-colors (pane background foreground)
  "把 PANE 的底色/默认前景换掉；失败只跳过，不影响主题切换。"
  (with-noted-errors () (setf (eikonal.clim:pane-background pane) background))
  (with-noted-errors () (setf (eikonal.clim:pane-foreground pane) foreground))
  (with-noted-errors () (setf (eikonal.clim:medium-background pane) background))
  (with-noted-errors () (setf (eikonal.clim:medium-foreground pane) foreground)))

(defun eikonal-clim-theme ()
  "Map the enabled EIKONAL.THEME faces onto a CLIM theme object.

The mapping lives here (application policy); CLIM only receives semantic
tokens.  Fonts stay in the pane/gadget text-style, with the UI text style
exported as the theme's :TEXT-STYLE token for consumers that ask for it."
  (flet ((ink (name attribute default)
           (or (with-noted-errors ()
                 (eikonal.theme:face-ink name attribute nil))
               default))
         (background (name default)
           (or (with-noted-errors ()
                 (eikonal.theme:face-background-ink name nil))
               default)))
    (let ((surface (background :default eikonal.clim:+white+))
          (text (ink :default :foreground eikonal.clim:+black+))
          (muted (ink :shadow :foreground eikonal.clim:+black+))
          (accent (or (ink :link :foreground nil)
                      (ink :choice-chip-fg :foreground nil)
                      eikonal.clim:+blue+))
          (selection (or (background :region nil)
                         (background :choice-selected nil)
                         (background :completion-overlay-selected nil)
                         accent)))
      (eikonal.clim:define-theme
          :eikonal-current
        :surface surface
        :surface-raised (background :choice-card surface)
        :surface-sunken (background :chat-code
                                    (background :mode-line surface))
        :surface-hover (background :choice-selected surface)
        :surface-pressed (background :choice-selected-border
                                     (background :mode-line surface))
        :border (or (ink :choice-card-border :foreground nil)
                    (ink :chat-composer-border :foreground nil)
                    (ink :chat-code-border :foreground nil)
                    (ink :shadow :foreground nil))
        :border-strong (or (ink :choice-selected-border :foreground nil)
                           (ink :chat-code-border :foreground nil)
                           muted)
        :text text
        :text-muted muted
        :accent accent
        :accent-hover accent
        :accent-text surface
        :selection-bg selection
        :selection-fg text
        :focus-ring accent
        :danger (or (ink :error :foreground nil)
                    (ink :warning :foreground nil)
                    accent)
        :disabled-text muted
        :input-bg surface
        :shadow muted
        :track (background :mode-line (background :chat-code surface))
        :thumb muted
        :text-style (and (boundp '*ui-text-style*) *ui-text-style*)))))

(defun install-clim-theme-for-frame (frame)
  "Install the EIKONAL-derived CLIM theme on FRAME and its port.

Dialogs and popup menus are separate frames on the same port; the port
override makes those inherit the current eikonal palette too."
  (when frame
    (let ((theme (eikonal-clim-theme))
          (port (with-noted-errors () (eikonal.clim:port frame))))
      (with-noted-errors () (eikonal.clim:install-theme theme :frame frame))
      (with-noted-errors ()
        (when port
          (eikonal.clim:install-theme theme :port port))))
    frame))

(defun apply-theme-to-frame (&optional frame)
  "把当前主题应用到 FRAME 的所有窗格，并强制重画；返回 FRAME。

没有 frame（启动早期、批处理）时什么都不做。单个窗格设置失败只跳过它：主题切换不能
因为某一种窗格（比如还没 graft 的）失败而整体回滚。"
  (let ((frame (or frame eikonal.clim:*application-frame*)))
    (when frame
      (let* ((initial (or (with-noted-errors ()
                            (eikonal.theme:face-background-ink :default nil))
                          eikonal.clim:+white+))
             (background-mode (if (< (theme-color-luminance initial) 0.5)
                                  :dark
                                  :light)))
        ;; 先改显示条件，再取一次颜色：defface 里按时段分的默认值会跟着变。
        (setf eikonal.theme:*theme-display-background* background-mode)
        (let ((background (or (with-noted-errors ()
                                (eikonal.theme:face-background-ink :default nil))
                              eikonal.clim:+white+))
              (foreground (or (with-noted-errors ()
                                (eikonal.theme:face-ink :default :foreground nil))
                              eikonal.clim:+black+)))
          ;; **窗口那张 sheet 也是「露出来的背景」**：它是窗格缝里、首帧还没画到的地方的
          ;; 颜色。它留在构造时的 `white-smoke` 时，刚启动看到的是一片灰，动两下（一次
          ;; 整帧重画）才被窗格的白盖掉 —— 用户 2026-12-14 报「刚启动 eikonal 的时候，
          ;; 背景偏灰色，动两下就正常了」。和正文窗格一样跟着主题的 `default` 底色走。
          (let ((top (with-noted-errors () (eikonal.clim:frame-top-level-sheet frame))))
            (when top (theme-set-pane-colors top background foreground)))
          (dolist (pane (theme-frame-panes frame))
            (if (theme-pane-mode-line-p pane)
                ;; 底部/顶部 mode line 走 `mode-line` face，而不是正文的 `default`。
                (theme-set-pane-colors
                 pane
                 (or (with-noted-errors () (eikonal.theme:face-background-ink :mode-line nil))
                     background)
                 (or (with-noted-errors () (eikonal.theme:face-ink :mode-line :foreground nil))
                     foreground))
                (progn
                  ;; 只改「底色还是上一个主题/默认白」的窗格；分隔线、聊天卡片这类
                  ;; 特意设过颜色的窗格保持自己的颜色。布局容器例外：那层白灰只是端口
                  ;; 默认，铺满整窗，永远跟着主题走（见 THEME-PANE-LAYOUT-CONTAINER-P）。
                  (let ((old (with-noted-errors () (eikonal.clim:pane-background pane))))
                    (when (or (theme-pane-layout-container-p pane)
                              (null old)
                              (theme-color-equal-p old eikonal.clim:+white+)
                              (and *theme-applied-background*
                                   (theme-color-equal-p old *theme-applied-background*)))
                      (with-noted-errors ()
                       (setf (eikonal.clim:pane-background pane) background))
                      (with-noted-errors ()
                       (setf (eikonal.clim:medium-background pane) background))))
                  (with-noted-errors ()
                   (setf (eikonal.clim:pane-foreground pane) foreground))
                  (with-noted-errors ()
                   (setf (eikonal.clim:medium-foreground pane) foreground))))
            (theme-refresh-view pane))
          ;; 布局容器（含 frame 自己那层 VRACK）单独收一遍：它们铺满整窗，`theme-frame-panes`
          ;; 走不到，留着端口默认的 white-smoke 就是「启动第一帧背景偏灰」。
          (dolist (pane (theme-container-panes frame))
            (theme-set-pane-colors pane background foreground))
          (setf *theme-applied-background* background)
          (install-clim-theme-for-frame frame)
          (dolist (pane (theme-frame-panes frame))
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))
    frame))

(defun %chat-presentation-disabled-p ()
  "EIKONAL_CHAT_PRESENTATION 是不是明确要求纯文本。"
  (member (string-downcase (or (uiop:getenv "EIKONAL_CHAT_PRESENTATION") "dsh"))
          '("plain" "0" "off" "none") :test #'string=))

(defun load-configured-theme ()
  "读 EIKONAL_THEME 加载配色主题，再叠上聊天外观主题。

聊天外观默认加载 `eikonal-chat-dsh`（相当于老版本/dsh 的气泡/代码卡/表格）；
`EIKONAL_CHAT_PRESENTATION=plain`（或 0/off/none）时保持纯文本。错误只警告，不挡启动。"
  (let ((name (uiop:getenv "EIKONAL_THEME")))
    (when (and name (plusp (length name)))
      (handler-case
          (progn
            (eikonal.theme:load-theme name)
            (format t "~&=== THEME-LOADED: ~a ===~%" name))
        (error (condition)
          (format *error-output* "~&!!! 加载主题 ~a 失败：~a~%" name condition)
          (base:present-user-error :theme/load
                                   :detail (format nil "~a：~a" name condition))
          (finish-output *error-output*))))
    (unless (%chat-presentation-disabled-p)
      (handler-case
          (progn
            (eikonal.theme:load-theme :eikonal-chat-dsh)
            (format t "~&=== THEME-LOADED: eikonal-chat-dsh ===~%"))
        (error (condition)
          (format *error-output* "~&!!! 加载聊天外观主题失败：~a~%" condition)
          (base:present-user-error :theme/load :detail condition)
          (finish-output *error-output*))))
    t))

(eikonal.theme:add-theme-change-hook #'apply-theme-to-frame)
