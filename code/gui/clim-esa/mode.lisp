;;; 切模式：把缓冲区换到另一个模式，并让显示它的 surface 按新模式重建 session。
;;;
;;; 模式本身（名字、变量、命令表）在 EIKONAL.BASE（code/base/mode.lisp）。T8d 之后
;;; 没有「视图工厂」这一层：模式变化只影响 surface 的 session（见 SET-BUFFER-MODE
;;; 末尾），下一次按键按 session 的模式查命令表。
(cl:in-package #:eikonal.editor.base)

;; T8d-3：视图替换层已删除（渲染器在 T8d-2 删掉）。模式变化只影响 surface 的 session，
;; SET-BUFFER-MODE 里重建 session 即可。

(defun set-buffer-mode (buffer mode
                        &optional (frame eikonal.clim:*application-frame*))
  "把 BUFFER 换到 MODE，返回 MODE。

每个显示着 BUFFER 的 surface 窗格都会按 MODE 重建 session（同一个缓冲区在分区里可以
有好几个窗格，都得换）。缓冲区自己的编辑器变量不受影响——模式给的是默认值，用户设过
的值仍然压过它（见 BASE:EDITOR-VARIABLE）。

状态的时序：旧模式先 `MODE-LEAVE`，再跑 `MODE-LEAVE-HOOK`，最后丢状态；新模式
`MODE-ENTER` 建好状态之后再跑 `MODE-HOOK`，于是钩子看得见 `MODE-ENTER` 装的东西。
离开/进入或钩子报错都只显示一条消息，不把切模式本身打断（同 INIT-FILE 的处理：
配置错误不该让人卡在命令循环里）。"
  (when (and frame (frame-main-surface-pane frame))
    (return-main-document-surface frame))
  (let ((old (base:buffer-mode buffer)))
    (when (and old (not (eq old mode)))
      (base:leave-mode buffer old)
      (handler-case
          (base:run-mode-leave-hook buffer old)
        (error (condition)
          (mini:display-message "模式离开钩子出错：~a" condition)))
      (base:drop-mode-state buffer old)))
  (setf (base:buffer-mode buffer) mode)
  (base:invalidate-buffer-command-table buffer)
  (when mode
    (base:enter-mode buffer mode))
  (handler-case
      (base:run-mode-hook buffer mode)
    (error (condition)
      (mini:display-message "模式钩子出错：~a" condition)))
  (when frame
    ;; 显示着这个缓冲区的 surface：按新模式重建 session（光标保留）。
    (let ((main (frame-main-surface-pane frame)))
      (when (and main (eq (buffer-of-pane main) buffer))
        (ignore-errors (main-surface-show-buffer frame buffer)))))
  mode)

;;; ---------------------------------------------------------------------------
;;; M-x set-mode
;;; ---------------------------------------------------------------------------

;;; 模式的呈现类型定在这里，别的扩展也能用（比如以后按文件类型自动选模式时，把选中的
;;; 模式打印出来，那也能让它可点、可接受）。
(eikonal.clim:define-presentation-type mode () :inherit-from t)

(eikonal.clim:define-presentation-method eikonal.clim:accept
    ((type mode) stream (view eikonal.clim:textual-view) &key &allow-other-keys)
  "让用户从已登记的模式里挑一个，按名字补全。"
  (multiple-value-bind (object success string)
      (eikonal.clim:completing-from-suggestions (stream)
        (dolist (mode (base:all-modes))
          (eikonal.clim:suggest (base:mode-name mode) mode)))
    (if success
        object
        (eikonal.clim:simple-parse-error "~a 不是已知的模式名" string))))

(eikonal.editor.base:define-internal-command (com-set-mode :name "Set mode" :command-table global-table)
    ((mode 'mode :prompt "Mode"))
  "把当前缓冲区换到 MODE。"
  (set-buffer-mode (frame:current-buffer) mode))

;;; ---------------------------------------------------------------------------
;;; M-x toggle-minor-mode
;;; ---------------------------------------------------------------------------

;;; minor mode 自己的呈现类型：补全只列 minor，不把 major 混进来。`mode` 那个类型
;;; 仍只列 major（`ALL-MODES` 已经过滤）。
(eikonal.clim:define-presentation-type minor-mode () :inherit-from t)

(eikonal.clim:define-presentation-method eikonal.clim:accept
    ((type minor-mode) stream (view eikonal.clim:textual-view) &key &allow-other-keys)
  "让用户从已登记的 minor mode 里挑一个，按名字补全。"
  (multiple-value-bind (object success string)
      (eikonal.clim:completing-from-suggestions (stream)
        (dolist (mode (base:all-minor-modes))
          (eikonal.clim:suggest (base:mode-name mode) mode)))
    (if success
        object
        (eikonal.clim:simple-parse-error "~a 不是已知的 minor mode 名" string))))

(eikonal.editor.base:define-command (com-toggle-minor-mode :name "Toggle minor mode"
                                                   :command-table global-table)
    ((mode 'minor-mode :prompt "Minor mode"))
  "在当前缓冲区上打开/关掉 MODE。"
  (let* ((buffer (frame:current-buffer))
         (was-active (base:minor-mode-active-p buffer mode)))
    (base:toggle-minor-mode buffer mode)
    (mini:display-message "~a：~a" (base:mode-name mode)
                          (if was-active "关掉" "打开"))))

;;; ---------------------------------------------------------------------------
;;; M-x describe-mode
;;; ---------------------------------------------------------------------------

(declaim (ftype (function (t) t) help-show-mode))

(eikonal.editor.base:define-internal-command (com-describe-mode
                                     :name "Describe mode"
                                     :command-table global-table)
    ()
  "C-h m：把当前缓冲区的模式写进帮助缓冲区。

完整字段用 `BASE:MODE-SUMMARY` 取；帮助层不在时必须能退回一行摘要（见 HELP.LISP）。"
  (let ((buffer (frame:current-buffer)))
    (if (fboundp 'help-show-mode)
        (handler-case (help-show-mode buffer)
          (error (condition)
            (eikonal.clim:beep)
            (mini:display-message "描述模式失败：~a" condition)))
        (mini:display-message "~a" (base:mode-summary-string buffer)))))

(eikonal.editor.base:define-user-command (describe-mode :from com-describe-mode
                                          :name "Describe mode"
                                          :command-table eikonal.editor.base::global-table) ()
  "用户入口：描述当前缓冲区的模式（C-h m）。")


(eikonal.editor.base:define-user-command (set-mode :name "Set mode" :command-table global-table
                                                :safety :write :approval :never
                                                :undo-group nil :agent-callable :yes)
    ((mode 'mode :prompt "Mode"))
  "用户入口：把当前缓冲区换到 MODE。"
  (com-set-mode mode))

(eikonal.editor.base:define-user-command (toggle-minor-mode
                                          :name "Toggle minor mode"
                                          :command-table global-table)
    ((mode 'minor-mode :prompt "Minor mode"))
  "用户入口：在当前缓冲区上打开/关掉 MINOR MODE。"
  (com-toggle-minor-mode mode))
