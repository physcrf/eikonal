;;; 切模式：把缓冲区换到另一个模式，并把显示它的窗格都换成新模式给的视图。
;;;
;;; 模式本身（名字、变量、命令表、视图工厂）在 EIKONAL.BASE（code/base/mode.lisp），
;;; 「显示一个缓冲区该用哪个视图」在 EIKONAL.EDITOR.BASE 的 base/mode.lisp
;;; （MAKE-VIEW-FOR-BUFFER）。这里是有副作用的那一步：已经挂着的视图要换掉，那要动
;;; 窗格和 frame 的视图表。
;;;
;;; **命令表不用另外动**：视图的 COMMAND-TABLE 方法现读缓冲区的模式（见
;;; view/fundamental/view.lisp），缓冲区一换模式，下一次按键查的就是新的那张表。
(cl:in-package #:eikonal.editor.base)

(defun replace-buffer-view (pane buffer frame)
  "把 PANE 上显示 BUFFER 的那个视图换成按 BUFFER 当前模式建的新视图。

**位置要保住**：ATTACH-VIEW 会把新视图推给 (BASE:VIEWS FRAME)，而那张表就是标签表
（frame:buffers 从它来），所以不先占好位置的话，换个模式会让这个标签跳到最前面——
SHOW-BUFFER 的注释里记着同一类问题。这里先把新视图塞进旧视图在表里的位置，
ATTACH-VIEW 里那句「已经在表里就不推」于是正好挡住那次 push。"
  (let* ((old (eikonal.clim:stream-default-view pane))
         (old-view (and (typep old 'eikonal.clim.view) (eikonal.view old)))
         (new-view (make-view-for-buffer buffer)))
    (when old-view
      (setf (base:views frame)
            (substitute new-view old-view (base:views frame) :test #'eq)))
    (attach-view pane new-view :replace t)
    (update-view pane (eikonal.clim:stream-default-view pane))))

(defun set-buffer-mode (buffer mode
                        &optional (frame eikonal.clim:*application-frame*))
  "把 BUFFER 换到 MODE，返回 MODE。

每个显示着 BUFFER 的窗格都会换成按 MODE 建的新视图（同一个缓冲区在分区里可以有好几个
窗格，都得换）。缓冲区自己的编辑器变量不受影响——模式给的是默认值，用户设过的值仍然
压过它（见 BASE:EDITOR-VARIABLE）。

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
    (let ((displayed nil))
      (dolist (pane (frame:windows frame))
        (when (eq (buffer-of-pane pane) buffer)
          (setf displayed t)
          ;; surface 没有视图可换：重建它的 session 才反映新模式（下面统一做一次）。
          (unless (typep pane 'document-surface-pane)
            (replace-buffer-view pane buffer frame))))
      ;; T8d-2：主 surface 显示着这个缓冲区时，按新模式重建 session（光标保留）。
      (let ((main (frame-main-surface-pane frame)))
        (when (and displayed main
                   (eq (buffer-of-pane main) buffer))
          (ignore-errors (main-surface-show-buffer frame buffer))))
      (cond
        ;; 显示着的缓冲区：那些**没挂窗格**、显示同一缓冲区的视图是按旧模式建的，而
        ;; SHOW-BUFFER 下次会优先复用它（HIDDEN-VIEW-OF）——留着就等于模式没换。删掉
        ;; 标签不会少：挂在窗格上的新视图还在表里，标签由它撑着。
        (displayed
         (setf (base:views frame)
               (remove-if (lambda (view)
                            (and (null (base:window view))
                                 (eq (base:buffer (base:analyzer view)) buffer)))
                          (base:views frame))))
        ;; 没显示在任何窗格里的缓冲区：那些「没挂窗格」的视图**就是它的标签**，不能删，
        ;; 但同样得按新模式重建（位置照旧），否则以后切过去还是旧模式的视图。
        (t
         (let ((hidden (find-if (lambda (view)
                                  (and (null (base:window view))
                                       (eq (base:buffer (base:analyzer view)) buffer)))
                                (base:views frame))))
           (when hidden
             (setf (base:views frame)
                   (substitute (make-view-for-buffer buffer) hidden
                               (base:views frame) :test #'eq))))))))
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

(eikonal.editor.base:define-user-command (describe-mode
                                          :name "Describe mode"
                                          :command-table eikonal.editor.base::global-table) ()
  "用户入口：描述当前缓冲区的模式（C-h m）。"
  (com-describe-mode))


(eikonal.editor.base:define-user-command (set-mode :name "Set mode" :command-table global-table)
    ((mode 'mode :prompt "Mode"))
  "用户入口：把当前缓冲区换到 MODE。"
  (com-set-mode mode))

(eikonal.editor.base:define-user-command (toggle-minor-mode
                                          :name "Toggle minor mode"
                                          :command-table global-table)
    ((mode 'minor-mode :prompt "Minor mode"))
  "用户入口：在当前缓冲区上打开/关掉 MINOR MODE。"
  (com-toggle-minor-mode mode))
