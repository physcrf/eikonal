;;; 帮助缓冲区的链接跟随/前进后退/源码/退出、lossage 与按键绑定。
;;; 主题渲染见 HELP-TOPICS.LISP，C-h 命令见 HELP-DESCRIBE-COMMANDS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 帮助缓冲区自己的按键：跟随、前后、链接、源码、退出
;;; ---------------------------------------------------------------------------

(defun help-link-at-position (buffer line column)
  "BUFFER 里 (LINE, COLUMN) 处的链接；不在任何链接上给 NIL。"
  (loop for span in (help-link-spans buffer)
        when (and (or (> line (help-span-start-line span))
                      (and (= line (help-span-start-line span))
                           (>= column (help-span-start-column span))))
                  (or (< line (help-span-end-line span))
                      (and (= line (help-span-end-line span))
                           (< column (help-span-end-column span)))))
          return span))

(defun help-link-at-point (&optional (buffer (current-buffer)))
  "当前光标下的链接；没有给 NIL。"
  (when (typep buffer 'help-buffer)
    (let ((point (with-noted-errors () (edit:point buffer))))
      (when point
        (let ((span (help-link-at-position
                     buffer
                     (edit:cursor-line-number point)
                     (edit:cursor-column point))))
          (and span (help-span-link span)))))))

(defun help-follow (link)
  "跟随一个 HELP-LINK。返回被打开的目标（或 NIL）。"
  (let ((target (and link (help-link-target link))))
    (when target
      (case (first target)
        (:source
         (destructuring-bind (path offset line) (rest target)
           (declare (ignore offset))
           (help-open-source path line)))
        (otherwise
         (help-show-topic target))))
    target))

(defun help-open-source (path &optional line)
  "在编辑区打开 PATH，光标落在 LINE（1 起）；返回缓冲区或 NIL。

   跳之前把当前位置记进回跳栈（M-, 用），所以 M-.、引用页的 RET、帮助里的 `s`
   都能原路返回。源码链接还可能来自占满整窗的帮助页：先还原布局并保证编辑区可见，
   否则源码会开在收起的编辑区里（用户看到的像是链接无效）。"
  (when path
    (let ((frame eikonal.clim:*application-frame*))
      (when (typep (current-buffer) 'help-buffer)
        (with-noted-errors () (help-leave-layout-for-source frame)))))
  (when path
    (let ((current (with-noted-errors () (current-buffer))))
      (when current
        (help-xref-push-position current (with-noted-errors () (edit:point current)))))
    (let ((object (with-noted-errors () (open-path (namestring path)))))
      (when object
        (let ((buffer (find-buffer-for-object object)))
          (when (and buffer line (plusp line))
            (with-noted-errors ()
              (edit:move-cursor-to-line (edit:point buffer) (1- line) 0))
            (show-buffer buffer))
          (when line
            (display-message "~a:~a" (file-namestring path) line))
          buffer)))))

(defun help-goto-position (line column)
  "把帮助缓冲区的光标挪到 (LINE, COLUMN) 并重画。

帮助页显示在 document surface 上时，可见光标是 session view state 里那一个；只挪
CLUFFER 的 point（以前的写法）屏幕上的光标不会动。DOCUMENT-SURFACE-SET-CARET 会顺带
把 point 同步过去，`HELP-LINK-AT-POINT` 仍然读得到同一处。"
  (let ((buffer (current-buffer)))
    (when (typep buffer 'help-buffer)
      (let* ((pane (eikonal.editor.surface:document-surface-current-pane))
             (session (and pane (eikonal.editor.surface:document-surface-session pane))))
        (if (and pane session
                 (eq (base:session-document session) buffer))
            (let ((position (base:document-line-column-position
                             buffer line column)))
              (eikonal.editor.surface:document-surface-set-caret pane position)
              (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
              (eikonal.editor.surface:document-surface-refresh pane))
            (progn
              (edit:move-cursor-to-line (edit:point buffer) line column)
              (refresh-current-pane))))
      t)))

(defun help-position< (line-a column-a line-b column-b)
  (or (< line-a line-b)
      (and (= line-a line-b) (< column-a column-b))))

(define-command (com-help-follow-link :name "Follow help link"
                 :command-table help-table) ()
  "RET：跟随光标下的帮助链接。"
  (with-help-errors (:label "跟随链接失败")
    (let ((link (help-link-at-point)))
      (if link
          (help-follow link)
          (display-message "光标处没有链接。")))))

(define-internal-command (com-help-follow-link-at :name "Follow help link (mouse)"
                 :command-table global-table)
    ((link 'help-link :prompt "link"))
  "鼠标点帮助链接时走这条命令。"
  (with-help-errors (:label "跟随链接失败")
    (help-follow link)))

(define-user-command (help-follow-link-at :name "Follow help link (mouse)"
                 :command-table global-table)
    ((link 'help-link :prompt "link"))
  "用户入口：跟随帮助链接（鼠标 presentation）。"
  (com-help-follow-link-at link))

(eikonal.clim:define-presentation-to-command-translator
    help-link->help-follow-link-at
    (help-link help-follow-link-at global-table
     :gesture :select :priority 1)
    (object)
  (list object))

(define-command (com-help-next-link :name "Next help link"
                 :command-table help-table) ()
  "TAB：把光标挪到下一个帮助链接；到末尾绕回第一个。"
  (with-help-errors (:label "移动链接失败")
    (let* ((buffer (current-buffer))
           (spans (and (typep buffer 'help-buffer) (help-link-spans buffer)))
           (point (and buffer (edit:point buffer))))
      (cond ((null spans)
             (display-message "这块帮助没有链接。"))
            (t
             (let* ((line (edit:cursor-line-number point))
                    (column (edit:cursor-column point))
                    (next (or (find-if (lambda (span)
                                         (help-position<
                                          line column
                                          (help-span-start-line span)
                                          (help-span-start-column span)))
                                       spans)
                              (first spans))))
               (help-goto-position (help-span-start-line next)
                                   (help-span-start-column next))))))))

(define-command (com-help-previous-link :name "Previous help link"
                 :command-table help-table) ()
  "S-TAB：把光标挪到上一个帮助链接；到开头绕回最后一个。"
  (with-help-errors (:label "移动链接失败")
    (let* ((buffer (current-buffer))
           (spans (and (typep buffer 'help-buffer) (help-link-spans buffer)))
           (point (and buffer (edit:point buffer))))
      (cond ((null spans)
             (display-message "这块帮助没有链接。"))
            (t
             (let* ((line (edit:cursor-line-number point))
                    (column (edit:cursor-column point))
                    (previous (or (car (last (remove-if-not
                                              (lambda (span)
                                                (help-position<
                                                 (help-span-start-line span)
                                                 (help-span-start-column span)
                                                 line column))
                                              spans)))
                                  (car (last spans)))))
               (help-goto-position (help-span-start-line previous)
                                   (help-span-start-column previous))))))))

(defun help-history-back (buffer)
  "Pop BUFFER's help back stack, answer T when a topic was shown."
  (let ((back (help-back-stack buffer)))
    (when back
      (let ((topic (first back)))
        (setf (help-back-stack buffer) (rest back))
        (when (help-current-topic buffer)
          (push (help-current-topic buffer) (help-forward-stack buffer)))
        (setf (help-current-topic buffer) topic)
        (help-render-output buffer (help-render-topic topic))
        (help-present-buffer buffer)
        t))))

(defun help-history-forward (buffer)
  (let ((forward (help-forward-stack buffer)))
    (when forward
      (let ((topic (first forward)))
        (setf (help-forward-stack buffer) (rest forward))
        (when (help-current-topic buffer)
          (push (help-current-topic buffer) (help-back-stack buffer)))
        (setf (help-current-topic buffer) topic)
        (help-render-output buffer (help-render-topic topic))
        (help-present-buffer buffer)
        t))))

(define-command (com-help-back :name "Help go back"
                 :command-table help-table) ()
  "l：回到上一个帮助主题。"
  (with-help-errors (:label "帮助后退失败")
    (let ((buffer (current-buffer)))
      (if (not (typep buffer 'help-buffer))
          (display-message "当前不是帮助缓冲区。")
          (unless (help-history-back buffer)
            (display-message "没有更早的帮助主题。"))))))

(define-command (com-help-forward :name "Help go forward"
                 :command-table help-table) ()
  "r：前进到下一个帮助主题。"
  (with-help-errors (:label "帮助前进失败")
    (let ((buffer (current-buffer)))
      (if (not (typep buffer 'help-buffer))
          (display-message "当前不是帮助缓冲区。")
          (unless (help-history-forward buffer)
            (display-message "没有更晚的帮助主题。"))))))

(define-command (com-help-view-source :name "View help source"
                 :command-table help-table) ()
  "s：打开当前帮助主题的源码。"
  (with-help-errors (:label "打开源码失败")
    (let* ((buffer (current-buffer))
           (topic (and (typep buffer 'help-buffer) (help-current-topic buffer))))
      (cond
        ((null topic)
         (display-message "这块帮助没有主题。"))
        ((eq (first topic) :function)
         (multiple-value-bind (path offset line)
             (help-symbol-source-info (second topic) :kind :function)
           (declare (ignore offset))
           (if path
               (help-open-source path line)
               (display-message "这条命令没有源码位置。"))))
        ((eq (first topic) :variable)
         (multiple-value-bind (path offset line)
             (help-symbol-source-info (second topic) :kind :variable)
           (declare (ignore offset))
           (if path
               (help-open-source path line)
               (display-message "这个变量没有源码位置。"))))
        ((member (first topic) '(:symbol :where-is) :test #'eq)
         (multiple-value-bind (path offset line)
             (help-symbol-source-info (second topic))
           (declare (ignore offset))
           (if path
               (help-open-source path line)
               (display-message "当前主题没有源码位置。"))))
        ((eq (first topic) :key)
         (let* ((table (second topic))
                (sequence (third topic))
                (binding (help-find-binding-for table sequence))
                (command (and binding (help-binding-command binding))))
           (if command
               (multiple-value-bind (path offset line)
                   (help-symbol-source-info command :kind :function)
                 (declare (ignore offset))
                 (if path
                     (help-open-source path line)
                     (display-message "这条按键没有源码位置。")))
               (display-message "这条按键背后没有命令。"))))
        ((eq (first topic) :mode)
         (let* ((mode (second topic))
                (class (class-of mode)))
           (multiple-value-bind (path offset line)
               (help-source-info class)
             (declare (ignore offset))
             (if path
                 (help-open-source path line)
                 (display-message "这个模式没有源码位置。")))))
        (t (display-message "当前主题没有源码。"))))))

(define-command (com-help-quit :name "Quit help"
                 :command-table help-table) ()
  "q：关掉帮助缓冲区；不是最后一块标签时才关。"
  (with-help-errors (:label "关闭帮助失败")
    ;; 用 FIND-HELP-BUFFER，不要 CURRENT-BUFFER：帮助页占满窗口后 FRAME:CURRENT-WINDOW
    ;; 可能指到另一块 view，CURRENT-BUFFER 会拿到 *scratch*，q 就关错缓冲区、也找不到
    ;; 布局恢复状态（用户报过「q 之后聊天列没回来」）。
    (let* ((frame eikonal.clim:*application-frame*)
           (layout-buffer
             (loop for candidate being the hash-keys of *help-layout-states*
                   when (typep candidate 'help-buffer)
                     return candidate))
           (editor (editor-window frame))
           (buffer (or layout-buffer
                       (and editor (buffer-of-pane editor))
                       (find-help-buffer frame)
                       (current-buffer))))
      (if (typep buffer 'help-buffer)
          (let ((state (gethash buffer *help-layout-states*)))
            (if state
                (progn
                  (setf *pending-help-quit* (cons frame buffer))
                  (schedule-help-layout-watch frame))
                (help-close-buffer buffer frame)))
          (display-message "当前不是帮助缓冲区。")))))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
