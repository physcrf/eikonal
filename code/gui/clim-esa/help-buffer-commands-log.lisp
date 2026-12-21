;;; 帮助日志/手势/document 窗口选择（GB1：从 HELP-BUFFER-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 按键记录（C-h l）
;;; ---------------------------------------------------------------------------

(defun help-log-gesture (gesture)
  "把 GESTURE 记进 lossage；非键盘事件忽略。"
  (when (help-keyboard-gesture-p gesture)
    (let ((spec (help-gesture-spec gesture)))
      (when spec
        (push spec *help-lossage*)
        (when (> (length *help-lossage*) *help-lossage-limit*)
          (setf *help-lossage*
                (subseq *help-lossage* 0 *help-lossage-limit*))))))
  gesture)

(defmethod eikonal.clim.esa.command-processor:process-gesture :before ((processor eikonal.clim.esa.command-processor:command-processor) gesture)
  "命令循环每收到一个键就记一笔（帮助的 view-lossage）。"
  (declare (ignore processor))
  (help-log-gesture gesture))

;;; ---------------------------------------------------------------------------
;;; 按键
;;; ---------------------------------------------------------------------------
;;;
;;; C-h 是 Emacs 的老前缀。`TBL:SET-KEY` 对多手势序列会自动建子表，所以这里直接写
;;; `C-h f` 这样的两段，不用另手造一张 help 前缀表。

(set-key 'help-for-help 'global-table '((#\h :control) (#\h :control)))
(set-key 'help-for-help 'global-table '((#\h :control) (#\?)))
(set-key 'describe-function 'global-table '((#\h :control) (#\f)))
(set-key 'describe-variable 'global-table '((#\h :control) (#\v)))
(set-key 'describe-symbol 'global-table '((#\h :control) (#\o)))
(set-key 'describe-key 'global-table '((#\h :control) (#\k)))
(set-key 'describe-key-briefly 'global-table '((#\h :control) (#\c)))
(set-key 'where-is 'global-table '((#\h :control) (#\w)))
(set-key 'describe-bindings 'global-table '((#\h :control) (#\b)))
(set-key 'view-lossage 'global-table '((#\h :control) (#\l)))
(set-key 'apropos-command 'global-table '((#\h :control) (#\a)))

;;; help-mode：Emacs help-mode 的那几个字母。
(eikonal.editor.base:define-command (com-show-help-document
                                :name "Show help as document"
                                :command-table help-table) ()
  "把当前帮助缓冲区按 document 视图开到一个独立窗口（链接仍回帮助缓冲区里按）。"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (display-message "没有帮助缓冲区")
        (progn
          (help-show-document-window buffer)
          (display-message "帮助的 document 窗口已打开")))))

;;; 帮助 document 窗口里的键盘链接：Tab / Shift-Tab 选择，RET 跟随，l/r 后退/前进。
(defun help-document-frame-source (frame)
  "帮助 document 视图的源：旧 document-window 或新的只读 document session。"
  (cond ((typep frame 'eikonal.editor.surface:document-window) (document-window-source frame))
        ((typep frame 'document-editor) (eikonal.editor.surface:document-editor-source frame))
        (t nil)))

(defun help-document-window-spans (frame)
  (let ((source (help-document-frame-source frame)))
    (and (typep source 'help-buffer) (help-link-spans source))))

(eikonal.clim:define-command-table help-document-table
  :inherit-from (document-surface-table global-table))

(defun help-document-window-select-link (frame delta)
  (let* ((spans (help-document-window-spans frame))
         (count (length spans)))
    (when (plusp count)
      (let ((index (mod (+ (if (typep frame 'document-editor)
                               (document-editor-help-link-index frame)
                               (document-window-help-link-index frame))
                           delta)
                        count)))
        (if (typep frame 'document-editor)
            (setf (document-editor-help-link-index frame) index)
            (setf (document-window-help-link-index frame) index))
        (let* ((span (nth index spans))
               (source (help-document-frame-source frame)))
          (if (typep frame 'document-editor)
              (let* ((pane (eikonal.editor.surface:document-surface-pane-of-frame frame))
                     (start (base:document-line-column-position
                             source
                             (help-span-start-line span)
                             (help-span-start-column span)))
                     (end (base:document-line-column-position
                           source
                           (help-span-end-line span)
                           (help-span-end-column span))))
                (eikonal.editor.surface:document-surface-set-caret pane end)
                (eikonal.editor.surface:document-surface-set-selection
                 pane (doc:make-document-range start end))
                (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
                (eikonal.editor.surface:document-surface-refresh frame))
              (eikonal.editor.surface:document-window-scroll-to
               frame (* (help-span-start-line span) 20)))
          (display-message "帮助链接 ~d/~d" (1+ index) count))))))

(eikonal.clim:define-command (com-document-window-next-help-link
                              :name "Next help link in document window"
                              :command-table eikonal.editor.surface:document-window) ()
  (help-document-window-select-link eikonal.clim:*application-frame* 1))

(eikonal.clim:define-command (com-document-window-previous-help-link
                              :name "Previous help link in document window"
                              :command-table eikonal.editor.surface:document-window) ()
  (help-document-window-select-link eikonal.clim:*application-frame* -1))

(eikonal.clim:define-command (com-document-window-follow-help-link
                              :name "Follow help link in document window"
                              :command-table eikonal.editor.surface:document-window) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (spans (help-document-window-spans frame)))
    (when (plusp (length spans))
      (let ((span (nth (document-window-help-link-index frame) spans)))
        (help-follow (help-span-link span))
        (display-message "已跟随帮助链接。")))))

(bind-key 'eikonal.editor.surface:document-window '(#\Tab) 'com-document-window-next-help-link)
(bind-key 'eikonal.editor.surface:document-window '(:backtab) 'com-document-window-previous-help-link)
(bind-key 'eikonal.editor.surface:document-window '(#\Return) 'com-document-window-follow-help-link)
(eikonal.clim:define-command (com-document-window-help-back
                              :name "Help back in document window"
                              :command-table eikonal.editor.surface:document-window) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (and (typep frame 'eikonal.editor.surface:document-window)
                      (document-window-source frame))))
    (when (typep source 'help-buffer)
      (unless (help-history-back source)
        (display-message "没有更早的帮助主题。")))))

(eikonal.clim:define-command (com-document-window-help-forward
                              :name "Help forward in document window"
                              :command-table eikonal.editor.surface:document-window) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (and (typep frame 'eikonal.editor.surface:document-window)
                      (document-window-source frame))))
    (when (typep source 'help-buffer)
      (unless (help-history-forward source)
        (display-message "没有更晚的帮助主题。")))))

(bind-key 'eikonal.editor.surface:document-window '(#\l) 'com-document-window-help-back)
(bind-key 'eikonal.editor.surface:document-window '(#\r) 'com-document-window-help-forward)

;;; 只读 document session 里的帮助链接键。
(eikonal.editor.base:define-internal-command
    (com-help-document-next-link
     :name "Next help link in document session"
     :command-table help-document-table)
    ()
  (help-document-window-select-link eikonal.clim:*application-frame* 1))

(eikonal.editor.base:define-internal-command
    (com-help-document-previous-link
     :name "Previous help link in document session"
     :command-table help-document-table)
    ()
  (help-document-window-select-link eikonal.clim:*application-frame* -1))

(eikonal.editor.base:define-internal-command
    (com-help-document-follow-link
     :name "Follow help link in document session"
     :command-table help-document-table)
    ()
  (let* ((frame eikonal.clim:*application-frame*)
         (spans (help-document-window-spans frame)))
    (when (plusp (length spans))
      (let ((span (nth (document-editor-help-link-index frame) spans)))
        (help-follow (help-span-link span))
        (eikonal.editor.surface:document-surface-refresh frame)
        (display-message "已跟随帮助链接。")))))

(eikonal.editor.base:define-internal-command
    (com-help-document-back
     :name "Help back in document session"
     :command-table help-document-table)
    ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (help-document-frame-source frame)))
    (if (and (typep source 'help-buffer) (help-history-back source))
        (progn
          (eikonal.editor.surface:document-surface-refresh frame)
          (display-message "已后退"))
        (display-message "没有更早的帮助主题。"))))

(eikonal.editor.base:define-internal-command
    (com-help-document-forward
     :name "Help forward in document session"
     :command-table help-document-table)
    ()
  (let* ((frame eikonal.clim:*application-frame*)
         (source (help-document-frame-source frame)))
    (if (and (typep source 'help-buffer) (help-history-forward source))
        (progn
          (eikonal.editor.surface:document-surface-refresh frame)
          (display-message "已前进"))
        (display-message "没有更晚的帮助主题。"))))

(bind-key 'help-document-table '(#\Tab) 'com-help-document-next-link)
(bind-key 'help-document-table '(:backtab) 'com-help-document-previous-link)
(bind-key 'help-document-table '(#\Return) 'com-help-document-follow-link)
(bind-key 'help-document-table '(#\l) 'com-help-document-back)
(bind-key 'help-document-table '(#\r) 'com-help-document-forward)

(set-key 'com-help-quit 'help-table '((#\q)))
;; q 退出帮助页；Esc 由 ESCAPE-COMMAND.LISP 的 COM-FOCUS-ESCAPE 分派
;; （帮助占满窗口时落到 COM-HELP-QUIT）。
;;; C-c C-h 不再默认打开独立的帮助 document 窗口：帮助本身已经切到当前页的只读
;;; *Help* 缓冲区。要那个视图只能显式调用内部命令 COM-SHOW-HELP-DOCUMENT（M-x 无入口）。
(set-key 'com-help-follow-link 'help-table '((#\Return)))
(set-key 'com-help-next-link 'help-table '((#\Tab)))
(set-key 'com-help-previous-link 'help-table '((#\Tab :shift)))
(set-key 'com-help-back 'help-table '((#\l)))
(set-key 'com-help-forward 'help-table '((#\r)))
(set-key 'com-help-view-source 'help-table '((#\s)))
(set-key 'com-help-for-help 'help-table '((#\?)))
(set-key 'com-help-back 'help-table '((#\c :control) (#\b :control)))
(set-key 'com-help-forward 'help-table '((#\c :control) (#\f :control)))

;;; C-h m 走模式帮助：命令本身在 MODE.LISP（那里也保留没有帮助时的单行退路）。
(set-key 'describe-mode 'global-table '((#\h :control) (#\m)))
