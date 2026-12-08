;;; 补全的自动启动/命令钩子（GB1：从 COMPLETION.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; 自动触发（M3）
;;; ---------------------------------------------------------------------------
;;;
;;; `COMPLETION-MODE` 打开后，每打完一个词字符就悄悄问一次 provider；有候选就在光标
;;; 下面把框摆出来，**不往缓冲区里插任何字**（这点和手动 C-M-i 不同：手动是用户明确
;;; 要补，自动只是提示）。真正选中仍然要 C-n/C-p/TAB/RET。
;;;
;;; 只在光标停在词尾时触发（`SPEC` 的 END 等于光标）：词中间自动补全会把后半截吃掉，
;;; 不是用户想要的。前缀至少两个字符，免得打第一个字母就弹一屏。

(defparameter +completion-auto-minimum-prefix+ 2
  "自动补全至少要有几个字符的前缀。")

(base:define-minor-mode completion-mode
    (:description "Automatic completion"
     :documentation "自动补全 minor mode：按候选补全当前输入。"
     :lighter "Comp"
     :priority 10)
  "打词时自动把候选框摆出来（默认不开；用 M-x toggle-minor-mode 打开）。")

(defun completion-auto-start (frame buffer point)
  "给刚打完的那个字符自动开一轮会话；条件不满足就什么都不做。"
  (when (and (base:minor-mode-active-p buffer completion-mode)
             (not (base:buffer-read-only-p buffer))
             (null (frame-completion-session frame)))
    (let ((line (edit:cursor-line-number point))
          (column (edit:cursor-column point)))
      (when (plusp column)
        (let ((typed (base:completion-region-string
                      buffer line (1- column) column)))
          (when (and typed
                     (= 1 (length typed))
                     (base:completion-word-character-p (char typed 0)))
            (multiple-value-bind (spec prefix)
                (base:completion-at-point buffer point)
              (when (and spec
                         (>= (length prefix) +completion-auto-minimum-prefix+)
                         ;; 只在词尾：区间终点就是光标。
                         (= (base:completion-position-column
                             (base:completion-spec-end spec))
                            column))
                (cond
                  ((base:completion-spec-async spec)
                   (let ((session (base:make-completion-session
                                   :buffer buffer
                                   :pane (eikonal.clim.esa.frame:present-window frame)
                                   :line line
                                   :start-column
                                   (base:completion-position-column
                                    (base:completion-spec-start spec))
                                   :spec spec
                                   :prefix prefix
                                   :items '()
                                   :index -1
                                   :pending t)))
                     (setf (frame-completion-session frame) session)
                     (completion-request frame session spec prefix)))
                  (t
                   (let ((candidates
                           (base:completion-candidates
                            spec prefix :styles (base:completion-styles buffer))))
                     (when candidates
                       (let ((session (base:make-completion-session
                                       :buffer buffer
                                       :pane (eikonal.clim.esa.frame:present-window frame)
                                       :line line
                                       :start-column
                                       (base:completion-position-column
                                        (base:completion-spec-start spec))
                                       :spec spec
                                       :prefix prefix
                                       :items candidates
                                       :index -1
                                       :scroll 0)))
                         (setf (frame-completion-session frame) session)
                         (completion-session-scroll session)
                         (completion-session-repaint session)
                         (completion-session-show session))))))))))))))

;;; ---------------------------------------------------------------------------
;;; 挂到 frame 上
;;; ---------------------------------------------------------------------------

(defmethod base:completion-session-for-pane ((pane eikonal.editor.surface:document-surface-pane))
  "VIEW 画候选框时问它：这个窗格上有没有一轮会话。"
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
    (and frame (frame-completion-session frame))))

(defun completion-after-command (command frame)
  "命令结束后维护会话：会话命令自己管；别的命令只有在改动文本时才算收窄，否则收掉。"
  (let ((session (frame-completion-session frame)))
    (when session
      (unless (member command
                      '(complete-at-point
                        com-completion-next
                        com-completion-previous
                        com-completion-common-prefix
                        com-completion-accept
                        com-completion-cancel
                        ;; 异步结果也是这一轮会话的一部分：它只填候选，不要被
                        ;; 「文本没变就收掉」当成移动光标。
                        com-completion-deliver)
                      :test #'eq)
        (let* ((buffer (base:completion-session-buffer session))
               (point (and (eq buffer (eikonal.clim.esa.frame:current-buffer))
                           (edit:point buffer)))
               (line (base:completion-session-line session))
               (start (base:completion-session-start-column session)))
          (cond
            ((or (null point)
                 (/= (edit:cursor-line-number point) line)
                 (< (edit:cursor-column point) start))
             (completion-end-session frame))
            (t
             (let ((text (base:completion-region-string
                          buffer line start
                          (edit:cursor-column point))))
               (cond ((null text) (completion-end-session frame))
                     ;; 文本变了：这次命令是打字或删除，重新问源。
                     ((not (string= text (base:completion-session-prefix session)))
                      (completion-session-refresh frame session))
                     ;; 文本没变：光标移动/存盘/切标签之类，收掉会话。
                     (t (completion-end-session frame)))))))))
    ;; 这一条命令没有留下会话：如果刚打了一个词字符，并且 completion-mode 开着，
    ;; 自动开一轮（不插字）。放在会话维护之后，免得和「收窄到没有候选就收掉」打架。
    (unless (frame-completion-session frame)
      (when (eq command 'com-insert-item)
        (let ((buffer (eikonal.clim.esa.frame:current-buffer)))
          (when buffer
            (completion-auto-start frame buffer (edit:point buffer))))))))

(defun completion-flush-repaint (frame)
  "命令末尾把这一轮会话变化攒下的那次重画做掉。"
  (let ((pane (frame-completion-repaint-pane frame)))
    (when pane
      (setf (frame-completion-repaint-pane frame) nil)
      (when (eikonal.clim:sheet-grafted-p pane)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

(defun completion-after-command-wrapper (command frame)
  (unwind-protect
       (completion-after-command command frame)
    (completion-flush-repaint frame)))

(base:add-hook 'base:after-command-hook #'completion-after-command-wrapper)

(defun completion-abort (command-processor)
  "C-g 在查命令表之前就被 abort 手势吃掉；这里把会话收掉。"
  (let ((frame (if (typep command-processor 'eikonal.clim:application-frame)
                   command-processor
                   eikonal.clim:*application-frame*)))
    (when frame (completion-end-session frame))))

(pushnew 'completion-abort eikonal.clim.esa.command-processor:*abort-hooks*)

;;; C-M-i 是 Emacs 的 `completion-at-point`；M-TAB 是图形界面里那个老绑定。
(eikonal.editor.base:define-user-command (complete-at-point :from com-complete-at-point :name "Complete at point"
                                                   :command-table global-table) ()
  "用户入口：在光标处补全（C-M-i / M-TAB）。")

(bind-key 'global-table '(#\i :control :meta) 'complete-at-point)
(bind-key 'global-table '(#\Tab :meta) 'complete-at-point)
