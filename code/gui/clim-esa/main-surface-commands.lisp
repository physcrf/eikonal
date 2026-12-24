;;; 主 surface 内的 yank / isearch 命令。
;;; surface 安装与切换见 MAIN-SURFACE.LISP。
(cl:in-package #:eikonal.editor.surface)

(define-internal-command (com-main-surface-yank
                          :name "Yank into document surface"
                          :command-table main-document-surface-table)
    ()
  "把 kill ring 当前项当纯文本插到 surface 光标处。"
  (clear-surface-yank)
  (let* ((pane (eikonal.editor.surface:document-surface-pane-of-frame eikonal.clim:*application-frame*))
         (session (and pane
                       (eikonal.editor.surface:document-surface-editable-p pane)
                       (eikonal.editor.surface:document-surface-session pane)))
         ;; 系统剪贴板里是别处刚复制的文本时先用它（2026-11-17）。
         (fragment (and session
                        (progn (base:kill-ring-reset-index)
                               (yank-source-fragment)))))
    (cond
      ((null session)
       (display-message "当前没有 document surface"))
      ((null fragment)
       (display-message "kill ring 是空的"))
      (t
       (eikonal.editor.surface:yank-fragment-into-session
        session fragment :position (eikonal.editor.surface:document-surface-caret pane))
       (note-surface-yank session)
       (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
       (eikonal.editor.surface:document-surface-refresh (eikonal.clim:pane-frame pane))
       (display-message "已粘贴 ~d 个字符"
                             (length (doc:document-fragment-plain-text
                                      fragment)))))))

(bind-key 'main-document-surface-table '(#\y :control)
          'com-main-surface-yank)

(bind-key 'global-table '((#\x :control) (#\v :control))
          'eikonal.editor.surface:toggle-main-document-surface)
;;; 编辑面板里的 Esc 由 ESCAPE-COMMAND.LISP 的 COM-FOCUS-ESCAPE 统一分派：
;;; 实际动作是「开/收聊天列」，不是回 line view，更不是关窗。line view 仍由
;;; C-c C-r（下面这条）/ C-x C-v 进出。
(bind-key 'main-document-surface-table '((#\c :control) (#\r :control))
          'eikonal.editor.surface:return-main-surface)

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

;;; ---------------------------------------------------------------------------
;;; line view 的 Esc：回可编辑 surface，不是退出编辑器
;;; ---------------------------------------------------------------------------
;;;
;;; line view 的 session 是只读的，%FOCUS-TARGET-EDITOR-TABLE 因此挑不到可编辑表，会落回
;;; 只读的 DOCUMENT-SURFACE-TABLE —— 那张表的 Esc 是 COM-DOCUMENT-SURFACE-QUIT
;;; （FRAME-EXIT），本来是给**独立**只读文档窗口（DOCUMENT-EDITOR / DOCUMENT-WINDOW）
;;; 关窗用的。主编辑区复用它的后果是：编辑区按一下 Esc 回 line view，再按一下就把整个
;;; eikonal 关掉，且不经过任何存盘确认（用户 2026-11-16 报的「Esc 连按三次退出」）。
;;;
;;; 这张表只覆盖 Esc：回到可编辑 surface。Esc 于是成为一趟往返（surface ⇄ line view），
;;; 永远不拆 frame；C-x C-v / C-c C-r 的老路不变。只读文档窗口继续用
;;; DOCUMENT-SURFACE-TABLE，Esc 关窗。
(eikonal.clim:define-command-table main-line-view-table
  :inherit-from (document-surface-table))

(define-internal-command (com-main-line-view-resume-editing
                          :name "Esc: resume editing (leave line view)"
                          :command-table main-line-view-table)
    ()
  "主编辑区只读 surface 里的 Esc：回到可编辑的 document surface。

line view 之外的只读视图（只读缓冲区）没有可回的 session，只提示 —— 这个键在任何
情况下都不关 frame。"
  (let ((frame eikonal.clim:*application-frame*))
    (cond
      ((not (typep frame 'eikonal))
       (display-message "只读 surface：Esc 不退出编辑器"))
      ((frame-main-surface-line-view-p frame)
       (eikonal.editor.surface:open-main-document-surface frame))
      (t
       (display-message "只读视图：Esc 不退出编辑器（C-x C-v 回到可编辑 surface）")))))

(define-user-command (main-line-view-resume-editing
                      :from com-main-line-view-resume-editing
                      :name "Resume editing in the main surface"
                      :command-table main-line-view-table)
    ()
  "用户入口：line view 里按 Esc 回到可编辑的 document surface。")

;; Esc 的绑定在 ESCAPE-COMMAND.LISP（COM-FOCUS-ESCAPE）；这里的用户命令保留给
;; M-x / 帮助页，命令表本身不再单独绑 Esc。
