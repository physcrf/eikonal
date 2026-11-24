;;; document-editor 的编辑命令与存盘入口（GB1：从 DOCUMENT-EDITOR.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令：只读表提供查看/移动/选区/复制，编辑表在这些之上加文本编辑
;;; ---------------------------------------------------------------------------

(define-internal-command (com-document-editor-quit
                          :name "Quit document editor"
                          :command-table document-editor)
    ()
  (eikonal.clim:frame-exit (document-editor-current)))
(defun %document-editor-session-and-pane (&key (focus t))
  "焦点窗格、它的 session，以及编辑前的 buffer point 同步。

命令作用于**焦点 session**（主编辑区/输入框/帮助页），不再固定主窗格；buffer point
在编辑前对齐到 surface 光标，否则 `%SESSION-INSERT` 会插到旧 point 上。"
  (let* ((frame (document-editor-current))
         (pane (cond ((typep frame 'document-editor)
                      (document-editor-pane frame))
                     ((and focus (typep frame 'eikonal))
                      (or (with-noted-errors () (document-surface-current-pane))
                          (document-editor-pane frame)))
                     ((typep frame 'eikonal)
                      (document-editor-pane frame))
                     (t nil)))
         (session (and pane (document-surface-session pane))))
    (when (and pane session)
      (with-noted-errors () (document-surface-sync-buffer-point pane)))
    (values frame pane session)))

(defun %document-editor-after-edit (pane)
  ;; CH1-D：编辑之后 buffer point 跟着 view-state caret 走。以前只在编辑**前**同步，
  ;; 撤销/重做这类不经过这里；现在每次编辑收尾都把两份表示对齐，审计逐操作比较。
  (with-noted-errors () (document-surface-sync-buffer-point pane))
  ;; 普通字符插入也要记「人在动」：以前只记方向键/聊天输入，编辑区连续打字时
  ;; 流式思考仍在 60ms 一次整段重排（长会话 300ms/次），字符输入排在重排后面
  ;; （用户 2026-11-24：思考时普通输入卡顿）。
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
    (when (typep frame 'eikonal)
      (setf (frame-chat-caret-activity-at frame) (get-internal-real-time))))
  (setf (document-surface-mark pane) nil)
  (document-surface-ensure-caret-visible pane)
  (document-surface-refresh pane))


(define-internal-command (com-document-editor-insert
                          :name "Insert character in document"
                          :command-table document-editor)
    ((character 'character))
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (unless (document-surface-try-inline-object-insert pane character)
        (let ((position (document-surface-caret pane)))
          (base:session-edit
           session :insert-text
           :range (doc:make-document-range position position)
           :nodes (string character))
          (%document-editor-after-edit pane))))))

(defun %document-editor-backspace-range (document index offset)
  "Flat backspace at INDEX/OFFSET -> (values START END), or NIL when there is
nothing to delete.

At a LINE-BREAK node, 7:3 and 8:0 canonicalise to the same document point, so
asking `%DOCUMENT-SURFACE-MOVE-LEFT' for 7:3 and deleting 7:3..8:0 collapses to
an empty range.  Delete the line-break node itself (8:0..9:0) instead; that is
what Backspace at the start of a line/empty last line means."
  (let* ((count (doc:document-node-count document))
         (node (and (< index count)
                    (doc:document-node-at document index))))
    (if (and node
             (eq (doc:node-kind node) :line-break)
             (zerop offset))
        (values (doc:make-document-position index 0)
                (doc:make-document-position (1+ index) 0))
        (multiple-value-bind (previous-index previous-offset)
            (%document-surface-move-left document index offset)
          (unless (and (= previous-index index)
                       (= previous-offset offset))
            (values (doc:make-document-position
                     previous-index previous-offset)
                    (doc:make-document-position index offset)))))))

(define-internal-command (com-document-editor-backspace
                          :name "Backspace in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (unless (document-surface-try-inline-object-delete pane :backward)
        (let ((position (document-surface-caret pane)))
              (if (> (length (doc:document-position-path position)) 1)
                  ;; 块内光标：邻居要按路径算（光标移动自己就懂路径），不能拿顶层
                  ;; index 去算扁平邻居，否则会拼出跨块区间。
                  (progn
                    (document-surface-move-caret pane :left)
                    (let ((previous (document-surface-caret pane)))
                      (if (doc:position< previous position)
                          (progn
                            (base:session-edit
                             session :delete-text
                             :range (doc:make-document-range
                                     previous position))
                            (%document-editor-after-edit pane))
                          (document-surface-move-caret pane :right))))
                  (let* ((document (base:session-document session))
                         (index (doc:document-position-index position))
                         (offset (doc:document-position-offset position)))
                    (multiple-value-bind (start end)
                        (%document-editor-backspace-range document index offset)
                      (when start
                        (base:session-edit
                         session :delete-text
                         :range (doc:make-document-range start end))
                        (%document-editor-after-edit pane))))))))))

(define-internal-command (com-document-editor-delete
                          :name "Delete in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (unless (document-surface-try-inline-object-delete pane :forward)
        (let ((position (document-surface-caret pane)))
              (if (> (length (doc:document-position-path position)) 1)
                  (progn
                    (document-surface-move-caret pane :right)
                    (let ((next (document-surface-caret pane)))
                      (if (doc:position< position next)
                          (progn
                            (base:session-edit
                             session :delete-text
                             :range (doc:make-document-range
                                     position next))
                            (%document-editor-after-edit pane))
                          (document-surface-move-caret pane :left))))
                  (let* ((document (base:session-document session))
                         (index (doc:document-position-index position))
                         (offset (doc:document-position-offset position)))
                    (multiple-value-bind (next-index next-offset)
                        (%document-surface-move-right document index offset)
                      (unless (and (= next-index index) (= next-offset offset))
                        (base:session-edit
                         session :delete-text
                         :range (doc:make-document-range
                                 position
                                 (%document-editor-position next-index
                                                            next-offset)))
                        (%document-editor-after-edit pane))))))))))

(define-internal-command (com-document-editor-left
                          :name "Document caret left"
                          :command-table text-editing-table)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane (document-surface-move-caret-with-object pane :left))))

(define-internal-command (com-document-editor-right
                          :name "Document caret right"
                          :command-table text-editing-table)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane (document-surface-move-caret-with-object pane :right))))

(define-internal-command (com-document-editor-undo
                          :name "Undo document edit"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (base:session-undo session))
      (with-noted-errors () (document-surface-sync-buffer-point pane))
      (document-surface-ensure-caret-visible pane)
      (document-surface-refresh pane))))

(define-internal-command (com-document-editor-redo
                          :name "Redo document edit"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (base:session-redo session))
      (with-noted-errors () (document-surface-sync-buffer-point pane))
      (document-surface-ensure-caret-visible pane)
      (document-surface-refresh pane))))

;;; 编辑表在只读表的基础上加文本编辑键；只读 session 的 frame 用只读表，所以这些
;;; 绑定根本不在它的命令表里。
(defun %ensure-page-saveable (session document)
  "树文档存盘前的只读门：PAGE-READ-ONLY-P 同时看 session 与 document 标志。

`TREE-DOCUMENT-SAVE` 自己只查 document 标志；line view / 文件权限这类「session
只读」的页面以前仍能另存（2026-11-21）。
"
  (when (base:page-read-only-p session document)
    (error "~a 是只读页面，不能保存。"
           (or (base:document-pathname document) "文档"))))

(define-internal-command (com-document-editor-save
                          :name "Save document"
                          :command-table document-editor)
    ()
  "把 tree document 存回它的文件；其他 document 没有可保存的文件。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane :focus nil)
    (declare (ignore pane))
    (when session
      (let ((document (base:session-document session)))
        (cond
          ((typep document 'base:buffer)
           (handler-case
               (let ((path (save-buffer-file document)))
                 (document-surface-refresh frame)
                 (mini:display-message "已保存：~a" (namestring path)))
             (error (condition)
               (mini:display-message "存不了：~a" condition))))
          ((base:document-saveable-p document)
           (handler-case
               (let ((path (progn (%ensure-page-saveable session document)
                                  (base:document-save document))))
                 (document-surface-refresh frame)
                 (mini:display-message "已保存：~a" (namestring path)))
             (error (condition)
               (mini:display-message "存不了：~a" condition))))
          (t
           (mini:display-message "这个 document 没有可保存的文件")))))))

(tbl:set-key 'com-document-editor-save 'document-editor
             '((#\x :control) (#\s :control)))

(defun document-surface-write-file (session path)
  "把 SESSION 的 document 另存到 PATH；不支持的类型给 NIL。

C-x C-w 的公共部分：命令层只负责读路径，写盘与名字由这里管。tree document 走
`TREE-DOCUMENT-SAVE`（按后缀选格式），buffer 走 `WRITE-BUFFER-TO-PATH`。"
  (let ((document (and session (base:session-document session))))
    (cond
      ((typep document 'base:buffer)
       (base:document-save document path)
       path)
      ((base:document-saveable-p document)
       (%ensure-page-saveable session document)
       (base:document-save document path)
       path)
      (t nil))))

(define-internal-command (com-document-editor-write-file
                          :name "Write document to a file"
                          :command-table document-editor)
    ()
  "C-x C-w：问一个路径，把当前 surface 的 buffer document 存过去（另存为）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane :focus nil)
    (declare (ignore pane))
    (if (null session)
        (mini:display-message "没有 document")
        (let ((path (read-path-argument frame "Write file: ")))
          (if (null path)
              (mini:display-message "没有输入路径，取消")
              (handler-case
                  (if (document-surface-write-file session path)
                      (progn
                        (document-surface-refresh frame)
                        (mini:display-message "已保存：~a" (namestring path)))
                      (mini:display-message "这个 document 不能另存"))
                (error (condition)
                  (mini:display-message "存不了：~a" condition))))))))

(tbl:set-key 'com-document-editor-write-file 'document-editor
             '((#\x :control) (#\w :control)))

(define-internal-command (com-document-editor-newline
                          :name "New line in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      ;; 光标在行内对象上时先让对象处理 Enter：公式会收尾并把光标交到自己后面，
      ;; 换行才落在公式之后（用户 2026-11-22）。
      (document-surface-try-inline-object-newline pane)
      (let ((caret (document-surface-caret pane)))
        (base:session-edit
         session :insert-text
         :range (doc:make-document-range caret caret)
         :nodes (list (doc:make-line-break)))
        (%document-editor-after-edit pane)))))

(defun %document-editor-caret-after-delete (document position)
  "删除从 POSITION 开始时，光标该落在哪里（行首 line-break 落到上一行行尾）。"
  (let ((index (doc:document-position-index position))
        (offset (doc:document-position-offset position)))
    (let ((node (and (< index (doc:document-node-count document))
                     (doc:document-node-at document index))))
      (cond
        ((and (>= index 1)
              node
              (eq (doc:node-kind node) :line-break))
         (let ((previous (doc:document-node-at document (1- index))))
           (if (and previous
                    (eq (doc:node-kind previous) :text))
               (doc:make-document-position
                (1- index) (length (doc:node-text previous)))
               (doc:make-document-position index 0))))
        ((and node (eq (doc:node-kind node) :text))
         (doc:make-document-position
          index (min offset (length (doc:node-text node)))))
        (t (doc:make-document-position index 0))))))

(defun %document-editor-kill-range (pane session range)
  (let* ((document (base:session-document session))
         (range (%document-surface-normalize-range document range))
         (start (doc:document-range-start range))
         (caret-after (%document-editor-caret-after-delete document start))
         (fragment (doc:document-fragment document range)))
    (base:kill-ring-push fragment)
    (base:session-edit session :delete-text :range range)
    (base::%session-note-caret session caret-after)
    (%document-editor-after-edit pane)
    fragment))

(define-internal-command (com-document-editor-kill-region
                          :name "Kill document region"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (let ((range (document-surface-selection pane)))
        (when (and range (not (doc:range-empty-p range)))
          (%document-editor-kill-range pane session range))))))

(define-internal-command (com-document-editor-yank
                          :name "Yank into document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (let ((fragment (yank-source-fragment)))
        (when fragment
          (yank-fragment-into-session
           session fragment :position (document-surface-caret pane))
          (%document-editor-after-edit pane))))))

;;; ---------------------------------------------------------------------------
;;; 用户入口
;;; ---------------------------------------------------------------------------

(define-internal-command (com-show-document-editor
                          :name "Show document editor"
                          :command-table global-table)
    ()
  "Open the current buffer in an editable document window."
  (let ((buffer (current-buffer)))
    (if buffer
        (progn
          (open-document-editor buffer)
          (mini:display-message "Document editor 已打开：~a" (utils:name buffer)))
        (mini:display-message "当前没有缓冲区"))))

(define-user-command (show-document-editor :from com-show-document-editor
                      :name "Show document editor"
                      :command-table global-table)
    ()
  "用户入口：把当前缓冲区按可编辑 document 视图打开。")
