;;; 分/关窗与编辑区开合的命令、按键绑定。
;;; 实现见 WINDOWS-OPS.LISP / WINDOWS-TREE.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令与按键
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-split-window :name "Split window" :command-table eikonal)
    ((direction 'keyword :default :horizontal :prompt "direction"))
  "把当前窗格一分为二（:horizontal 并排，:vertical 上下）。"
  (split-window-in-frame eikonal.clim:*application-frame* direction))

(eikonal.editor.base:define-internal-command (com-rotate-window :name "Rotate window layout"
                                               :command-table eikonal) ()
  "把分窗方向从左右改成上下，或从上下改成左右。"
  (rotate-window-in-frame eikonal.clim:*application-frame*))

(eikonal.editor.base:define-internal-command (com-other-window :name "Other window" :command-table eikonal) ()
  "切到下一块编辑窗格（C-x o）。"
  (other-window-in-frame eikonal.clim:*application-frame*))

(eikonal.editor.base:define-internal-command (com-delete-window :name "Delete window" :command-table eikonal) ()
  "关掉当前窗格（只剩一块时不动）。"
  (delete-window-in-frame eikonal.clim:*application-frame*))

(eikonal.editor.base:define-internal-command (com-delete-other-windows :name "Delete other windows"
                                               :command-table eikonal) ()
  "只留当前窗格。"
  (delete-other-windows-in-frame eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command (split-window :name "Split window" :command-table eikonal
                                                          :safety :write :approval :never
                                                          :undo-group nil :agent-callable :yes)
    ((direction '(member :horizontal :vertical) :default :horizontal
      :prompt "direction"))
  "用户入口：把当前窗格一分为二（C-M-3 并排 / C-M-2 上下）。"
  (com-split-window direction))

(eikonal.editor.base:define-user-command (other-window :from com-other-window
                                                      :name "Other window"
                                                      :command-table eikonal
                                                      :safety :write :approval :never
                                                      :undo-group nil :agent-callable :yes) ()
  "用户入口：切到下一块编辑窗格（C-x o）。")

(eikonal.editor.base:define-user-command (delete-window :from com-delete-window
                                                          :name "Delete window"
                                                          :command-table eikonal
                                                          :safety :write :approval :never
                                                          :undo-group nil :agent-callable :yes) ()
  "用户入口：关掉当前窗格（C-M-0）。")

(eikonal.editor.base:define-user-command (delete-other-windows :from com-delete-other-windows
                                               :name "Delete other windows"
                                               :command-table eikonal
                                               :safety :write :approval :never
                                               :undo-group nil :agent-callable :yes) ()
  "用户入口：只留当前窗格（C-M-1）。")

;;; C-M-2 上下分、C-M-3 左右分、C-M-0 关掉、C-M-1 只留一个（数字键那套是字号，
;;; 这里是 Meta 组合，不冲突）。
(bind-key 'global-table '(#\2 :control :meta) 'split-window :direction :vertical)
(bind-key 'global-table '(#\3 :control :meta) 'split-window :direction :horizontal)
(bind-key 'global-table '(#\0 :control :meta) 'delete-window)
(bind-key 'global-table '(#\1 :control :meta) 'delete-other-windows)
(bind-key 'global-table '(#\r :control :meta) 'com-rotate-window)

;;; C-x e：开/关右侧编辑区。**开窗默认是关**（只留聊天面板，见 FRAME 的 EDITOR-VISIBLE-P
;;; 与 SET-EDITOR-VISIBLE）。C-x 一族是文件那几条（C-x C-f / C-x C-s / C-x C-w /
;;; C-x C-x），C-x e 空着。
(eikonal.editor.base:define-internal-command (com-toggle-editor :name "Toggle the editor area"
                                        :command-table global-table) ()
  "开/关右侧编辑区：关掉时聊天面板铺满整幅（开窗默认就是关）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (visible (not (frame-editor-visible-p frame))))
    (set-editor-visible frame visible)
    (display-message
     "~a"
     (cond ((not visible) "编辑区：关（C-x e 再开）")
           ;; 窗口窄到编辑区只剩 0 宽：焦点会落回聊天输入框（见
           ;; EDITOR-AREA-VISIBLE-P），这里明说一句，免得看起来像按键没反应。
           ((editor-area-visible-p frame) "编辑区：开")
           (t "编辑区：放不下——先拉宽窗口")))))

(eikonal.editor.base:define-user-command (toggle-editor :from com-toggle-editor :name "Toggle the editor area"
                                               :command-table global-table) ()
  "用户入口：开/关右侧编辑区（C-x e）。")

(set-key 'toggle-editor 'global-table '((#\x :control) (#\e)))
(set-key 'other-window 'global-table '((#\x :control) (#\o)))
