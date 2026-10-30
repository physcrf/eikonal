;;; 可编辑的 document 窗口：document-surface-pane + document-session + 兼容入口。
;;;
;;; Phase B 起，窗口不再直接接缓冲区：`open-document-editor` 只是给 buffer/document
;;; 建一个 session（buffer → `:buffer`，tree document → `:tree`）的兼容入口。真正
;;; 的窗格是 `document-surface-pane`，编辑命令走 `SESSION-EDIT`，只读 session 用
;;; 只读命令表（没有编辑键）。
;;;
;;; 下面的 `document-editor-*` 文本编辑原语仍保留：它们是审计和旧调用方的低层入口，
;;; 直接改 document 节点；窗口命令不再用它们。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 文本编辑原语（兼容层，直接改 document 节点）
;;; ---------------------------------------------------------------------------

(defun %document-editor-position (index offset)
  (eikonal.document:make-document-position index offset))

(defun %document-editor-range (start-index end-index)
  (eikonal.document:make-document-range
   (%document-editor-position start-index 0)
   (%document-editor-position end-index 0)))

(defun %document-editor-replace-node-text (source index text)
  "Replace the text-run node at INDEX with TEXT (empty TEXT deletes the node)."
  (eikonal.document:document-replace
   source
   (%document-editor-range index (1+ index))
   (if (zerop (length text))
       '()
       (list (eikonal.document:make-text-run text)))))

(defun document-editor-insert-character (source index offset character)
  "Insert CHARACTER at (INDEX, OFFSET); answer the new (values index offset).

The edit runs as one document transaction, so a buffer source gets a node-level
undo step (not only Cluffer's primitive edits).  At a line-break/object boundary
the character joins the previous text run when there is one; otherwise a new
text-run node is inserted.
"
  (eikonal.document:with-document-edit (source)
    (let* ((nodes (eikonal.document:document-nodes source))
           (node (nth index nodes))
           (previous (and (plusp index) (nth (1- index) nodes))))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text))
         (let* ((text (eikonal.document:node-text node))
                (offset (min (max 0 offset) (length text)))
                (new (concatenate 'string
                                  (subseq text 0 offset)
                                  (string character)
                                  (subseq text offset))))
           (%document-editor-replace-node-text source index new)
           (values index (1+ offset))))
        ((and previous (eq (eikonal.document:node-kind previous) :text))
         (let* ((text (eikonal.document:node-text previous))
                (new (concatenate 'string text (string character))))
           (%document-editor-replace-node-text source (1- index) new)
           (values (1- index) (1+ (length text)))))
        (t
         (eikonal.document:document-insert
          source (%document-editor-position index 0)
          (list (eikonal.document:make-text-run (string character))))
         (values index 1))))))

(defun document-editor-backspace (source index offset)
  "Delete the character before (INDEX, OFFSET); answer the new position."
  (eikonal.document:with-document-edit (source)
    (let* ((nodes (eikonal.document:document-nodes source))
           (node (nth index nodes)))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text) (plusp offset))
         (let* ((text (eikonal.document:node-text node))
                (offset (min offset (length text)))
                (new (concatenate 'string
                                  (subseq text 0 (1- offset))
                                  (subseq text offset))))
           (%document-editor-replace-node-text source index new)
           (values index (1- offset))))
        ((and (plusp index) (zerop offset))
         (let* ((previous-index (1- index))
                (previous (nth previous-index nodes)))
           (if (and previous
                    (eq (eikonal.document:node-kind previous) :text))
               (let* ((previous-text (eikonal.document:node-text previous))
                      (current-text (if (and node
                                             (eq (eikonal.document:node-kind node)
                                                 :text))
                                        (eikonal.document:node-text node)
                                        ""))
                      (previous-length (length previous-text))
                      (merged (concatenate
                               'string
                               (subseq previous-text 0 (max 0 (1- previous-length)))
                               current-text)))
                 (eikonal.document:document-replace
                  source (%document-editor-range previous-index (1+ index))
                  (if (zerop (length merged))
                      '()
                      (list (eikonal.document:make-text-run merged))))
                 (values previous-index (max 0 (1- previous-length))))
               (let ((before (and (plusp previous-index)
                                  (nth (1- previous-index) nodes))))
                 (eikonal.document:document-replace
                  source (%document-editor-range previous-index index) '())
                 ;; 删掉行首的 line-break 会合并两行；光标落在上一行文本末尾。
                 (if (and (eq (eikonal.document:node-kind previous) :line-break)
                          before
                          (eq (eikonal.document:node-kind before) :text))
                     (values (1- previous-index)
                             (length (eikonal.document:node-text before)))
                     (values previous-index 0))))))
        (t (values index offset))))))

(defun document-editor-delete (source index offset)
  "Delete the character after (INDEX, OFFSET); answer the new position."
  (eikonal.document:with-document-edit (source)
    (let* ((nodes (eikonal.document:document-nodes source))
           (node (nth index nodes)))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text)
              (< offset (length (eikonal.document:node-text node))))
         (let* ((text (eikonal.document:node-text node))
                (offset (max 0 offset))
                (new (concatenate 'string
                                  (subseq text 0 offset)
                                  (subseq text (1+ offset)))))
           (%document-editor-replace-node-text source index new)
           (values index offset)))
        ((< (1+ index) (length nodes))
         (let* ((next-index (1+ index))
                (next (nth next-index nodes)))
           (if (and next (eq (eikonal.document:node-kind next) :text))
               (let* ((current-text (if (and node
                                             (eq (eikonal.document:node-kind node)
                                                 :text))
                                        (eikonal.document:node-text node)
                                        ""))
                      (merged (concatenate 'string current-text
                                           (eikonal.document:node-text next))))
                 (eikonal.document:document-replace
                  source (%document-editor-range index (1+ next-index))
                  (if (zerop (length merged))
                      '()
                      (list (eikonal.document:make-text-run merged))))
                 (values index offset))
               (progn
                 (eikonal.document:document-replace
                  source (%document-editor-range next-index (1+ next-index)) '())
                 (values index offset)))))
        (t (values index offset))))))

(defun document-editor-move-left (source index offset)
  (let* ((nodes (eikonal.document:document-nodes source))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text) (plusp offset))
       (values index (1- offset)))
      ((plusp index)
       (let ((previous (nth (1- index) nodes)))
         (values (1- index)
                 (if (and previous
                          (eq (eikonal.document:node-kind previous) :text))
                     (length (eikonal.document:node-text previous))
                     0))))
      (t (values index offset)))))

(defun document-editor-move-right (source index offset)
  (let* ((nodes (eikonal.document:document-nodes source))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text)
            (< offset (length (eikonal.document:node-text node))))
       (values index (1+ offset)))
      ((< (1+ index) (length nodes))
       (values (1+ index) 0))
      (t (values index offset)))))

;;; ---------------------------------------------------------------------------
;;; Frame
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-application-frame document-editor
    (eikonal.clim:standard-application-frame)
  ((session :initarg :session :initform nil :accessor document-editor-session)
   (editor-pane :initform nil :accessor document-editor-editor-pane)
   ;; 只读面板（帮助等）可以指定专用命令表；其余按 session 能力选。
   (command-table-override :initarg :command-table :initform nil
                            :accessor document-editor-command-table-override)
   ;; 帮助 document 视图里的链接游标。
   (help-link-index :initform 0 :accessor document-editor-help-link-index)
   ;; 只读面板的内容构建器；有它时定时重建 session（聊天 document 用）。
   (refresh-builder :initform nil :accessor document-editor-refresh-builder))
  (:command-table (document-editor :inherit-from (document-surface-table
                                                      eikonal.clim:global-command-table)))
  (:panes
   (editor
    (let ((pane (eikonal.clim:make-pane
                 'document-surface-pane
                 :display-function 'document-surface-display)))
      (setf (document-editor-editor-pane eikonal.clim:*application-frame*) pane)
      pane)))
  (:layouts
   (default editor)))

(defmethod document-surface-pane-of-frame ((frame document-editor))
  (document-editor-editor-pane frame))

(defmethod document-surface-frame-session ((frame document-editor))
  (document-editor-session frame))

(defun document-editor-current ()
  eikonal.clim:*application-frame*)

(defun document-editor-pane (frame)
  "FRAME 的 document surface 窗格；主编辑区临时切到 surface 时也走这里。"
  (cond ((typep frame 'document-editor)
         (document-editor-editor-pane frame))
        ((typep frame 'eikonal)
         (frame-main-surface-pane frame))
        (t nil)))

(defun document-editor-source (frame)
  "兼容入口：FRAME 的 session 里的 document（缓冲区或 tree document）。

pane 在 frame adopt 之前可能还没生成，这时从 frame 的 session 读，不要因为
`EDITOR-PANE` 还是 NIL 就报没有源。
"
  (let ((pane (document-editor-pane frame)))
    (if pane
        (document-surface-document pane)
        (let ((session (document-editor-session frame)))
          (and session (base:session-document session))))))

(defun document-editor-current-source (frame)
  (document-editor-source frame))

(defun document-editor-source-of-current ()
  (document-editor-current-source (document-editor-current)))

;;; ---------------------------------------------------------------------------
;;; 兼容的窗格访问器：旧审计/调用方按这些名字读（读的是 session 的 view state）
;;; ---------------------------------------------------------------------------

(defun document-editor-wrap-width (pane)
  (document-surface-wrap-width pane))

(defun document-editor-pane-layout (pane)
  (document-surface-pane-layout pane))

(defun document-editor-pane-content-height (pane)
  (document-surface-content-height pane))

(defun document-editor-pane-scroll (pane)
  (let ((session (and pane (document-surface-session pane))))
    (if session
        (base:view-state-scroll (base:session-view-state session))
        0)))

(defun (setf document-editor-pane-scroll) (value pane)
  (let ((session (and pane (document-surface-session pane))))
    (when session
      (setf (base:view-state-scroll (base:session-view-state session)) value)))
  value)

(defun document-editor-pane-caret-node (pane)
  (let ((session (and pane (document-surface-session pane))))
    (if session
        (eikonal.document:document-position-index
         (base:view-state-caret (base:session-view-state session)))
        0)))

(defun document-editor-pane-caret-offset (pane)
  (let ((session (and pane (document-surface-session pane))))
    (if session
        (eikonal.document:document-position-offset
         (base:view-state-caret (base:session-view-state session)))
        0)))

(defun document-editor-caret-clamped (pane)
  (let ((caret (document-surface-caret pane)))
    (if caret
        (values (eikonal.document:document-position-index caret)
                (eikonal.document:document-position-offset caret))
        (values 0 0))))

(defun document-editor-set-caret (pane index offset)
  (document-surface-set-caret pane (%document-editor-position index offset)))

(defun document-editor-refresh (frame)
  (document-surface-refresh frame))

(defun document-editor-display (frame pane)
  (document-surface-display frame pane))

;;; ---------------------------------------------------------------------------
;;; 打开
;;; ---------------------------------------------------------------------------

(defun document-editor-title (document fallback)
  (or (and (typep document 'utils:name-mixin) (utils:name document))
      fallback))

;;; ---------------------------------------------------------------------------
;;; 只读 document session（Phase G 的面板基座）
;;; ---------------------------------------------------------------------------

(base:define-mode read-only-document-mode
    (:description "Read-only document"
     :lighter "RO"
     :priority 10)
  nil)

(defmethod base:mode-document-capabilities ((mode read-only-document-mode))
  (declare (ignore mode))
  '(:document.read-only :selection :copy))

(defmethod base:mode-document-editable-p ((mode read-only-document-mode))
  (declare (ignore mode))
  nil)

(defun make-read-only-session (document)
  "只读显示用的 session。

**模式仍取缓冲区自己的模式**：帮助缓冲区是 help-mode，按键（q / RET / TAB / 链接）都
绑在 help-mode 的 HELP-TABLE 上；一律用 READ-ONLY-DOCUMENT-MODE 的话，帮助页里 q 会被
当成普通输入（T8d：主窗格不再挂视图之后暴露出来的问题）。缓冲区没有模式时才回落到
只读模式。"
  (if (typep document 'base:buffer)
      (base:make-document-session
       document :mode (or (base:buffer-mode document) read-only-document-mode)
       :backend :buffer :read-only t)
      (base:make-document-session
       document :mode read-only-document-mode
       :backend :tree :read-only t)))

(defun refresh-read-only-document-session (frame document)
  "用 DOCUMENT 重建 FRAME 的只读 session，保留原光标/选区/滚动。"
  (let* ((old (document-editor-session frame))
         (new (make-read-only-session document))
         (pane (document-surface-pane-of-frame frame)))
    (when old
      (let ((old-state (base:session-view-state old))
            (new-state (base:session-view-state new)))
        (setf (base:view-state-caret new-state)
              (base:view-state-caret old-state)
              (base:view-state-selection new-state)
              (base:view-state-selection old-state)
              (base:view-state-scroll new-state)
              (base:view-state-scroll old-state))))
    (setf (document-editor-session frame) new)
    (when pane
      (setf (document-surface-session pane) new))
    (ignore-errors (document-surface-refresh frame))
    frame))

(defparameter +document-refresh-interval+ 0.5
  "带 builder 的只读 document 面板多久重建一次（秒）。")

(defclass document-refresh-tick-event (eikonal.clim:timer-event) ())

(defun schedule-document-refresh-tick (frame)
  (ignore-errors
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'document-refresh-tick-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     +document-refresh-interval+)))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event document-refresh-tick-event))
  (declare (ignore event))
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (and (typep frame 'document-editor)
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (let ((builder (document-editor-refresh-builder frame)))
        (when builder
          (ignore-errors
            (refresh-read-only-document-session frame (funcall builder))))))
    (when (typep frame 'document-editor)
      (schedule-document-refresh-tick frame))))

(defun open-read-only-document-session (document &key title command-table builder)
  "把 DOCUMENT 以只读 session 开在 document surface 里；返回 frame。

主题列表、包列表、帮助这类面板用这个：只读、可选中/复制/滚动，没有编辑键。
BUILDER 非空时每 0.5 秒重新生成 document（聊天 document）。
"
  (let ((session (make-read-only-session document)))
    (let ((frame (open-document-session
                  session :title title :command-table command-table)))
      (when builder
        (setf (document-editor-refresh-builder frame) builder)
        (schedule-document-refresh-tick frame))
      frame)))

(defun open-document-session (session &key title command-table)
  "把 SESSION 开在一个 document-editor frame 里（Phase B 的新入口）。

COMMAND-TABLE 非空时覆盖按 session 能力选出的只读/可编辑表；帮助面板用它挂链接键。
"
  (check-type session base:document-session)
  (let* ((document (base:session-document session))
         (frame (eikonal.clim:make-application-frame
                 'document-editor
                 :session session
                 :command-table command-table))
         (pane (document-editor-editor-pane frame)))
    ;; pane 在 make-application-frame 之后可能还没生成（adopt 时才生成），所以只
    ;; 有存在时才设；命令表按 frame 的 session 先选好，enable-frame 里再补一次。
    (when pane
      (setf (document-surface-session pane) session))
    (document-surface-sync-command-table frame)
    (setf (eikonal.clim:frame-pretty-name frame)
          (or title (document-editor-title document "Document editor")))
    (eikonal.clim.sys:make-process
     (lambda ()
       (eikonal.clim:run-frame-top-level frame))
     :name "eikonal document surface")
    frame))

(defmethod eikonal.clim:enable-frame :after ((frame document-editor))
  "frame 真正启用、窗格已经生成之后，把 session 接到窗格上。

命令表在 run 之前已经按 frame 的 session 选好；这里不再 setf frame-command-table，
因为 frame 已经 graft 时换表会触发菜单栏重建，离屏 frame 没有 port 会报错。"
  (let ((pane (document-editor-editor-pane frame))
        (session (document-editor-session frame)))
    (when (and pane session)
      (setf (document-surface-session pane) session)))
  (when (document-editor-refresh-builder frame)
    (schedule-document-refresh-tick frame)))

(defun open-document-editor (source &key title)
  "兼容入口：SOURCE 可以是 buffer、document 或 document-session。

buffer 建 `:buffer` session（源码真相），document 建 `:tree` session。"
  (let ((session (cond ((typep source 'base:document-session) source)
                       ((typep source 'base:buffer)
                        (base:make-buffer-document-session source))
                       ((typep source 'eikonal.document:document)
                        (base:make-document-session source :backend :tree))
                       (t
                        (error "~s 不是 buffer、document 或 document-session。"
                               source)))))
    (open-document-session session :title title)))

;;; ---------------------------------------------------------------------------
;;; 命令：只读表提供查看/移动/选区/复制，编辑表在这些之上加文本编辑
;;; ---------------------------------------------------------------------------

(define-internal-command (com-document-editor-quit
                          :name "Quit document editor"
                          :command-table document-editor)
    ()
  (eikonal.clim:frame-exit (document-editor-current)))

(defun %document-editor-session-and-pane ()
  (let* ((frame (document-editor-current))
         (pane (document-editor-pane frame)))
    (values frame pane (and pane (document-surface-session pane)))))

(defun %document-editor-after-edit (pane)
  (setf (document-surface-mark pane) nil)
  (document-surface-ensure-caret-visible pane)
  (document-surface-refresh (eikonal.clim:pane-frame pane)))

(defun %document-editor-object-at-caret (pane session)
  "光标所在节点如果是行内对象，返回 (values OBJECT NODE)；否则 NIL。"
  (let* ((document (base:session-document session))
         (caret (document-surface-caret pane))
         (index (eikonal.document:document-position-index caret))
         (count (eikonal.document:document-node-count document)))
    (when (< index count)
      (let ((node (eikonal.document:document-node-at document index)))
        (when (typep node 'eikonal.document:inline-object)
          (values (eikonal.document:node-object node) node))))))

(define-internal-command (com-document-editor-insert
                          :name "Insert character in document"
                          :command-table document-editor)
    ((character 'character))
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (multiple-value-bind (object node)
          (%document-editor-object-at-caret pane session)
        (if (and object node
                 (document-surface-object-editable-p pane node)
                 (inline-object-insert-character object character))
            (progn
              ;; 对象原地改了自己；document revision 不动，手动丢布局缓存。
              (document-surface-invalidate-layout pane)
              (document-surface-refresh (eikonal.clim:pane-frame pane)))
            (let ((position (document-surface-caret pane)))
              (base:session-edit
               session :insert-text
               :range (eikonal.document:make-document-range position position)
               :nodes (string character))
              (%document-editor-after-edit pane)))))))

(define-internal-command (com-document-editor-backspace
                          :name "Backspace in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (multiple-value-bind (object node)
          (%document-editor-object-at-caret pane session)
        (if (and object node
                 (document-surface-object-editable-p pane node)
                 (inline-object-delete object :backward))
            (progn
              (document-surface-invalidate-layout pane)
              (document-surface-refresh (eikonal.clim:pane-frame pane)))
            (let* ((document (base:session-document session))
                   (position (document-surface-caret pane))
                   (index (eikonal.document:document-position-index position))
                   (offset (eikonal.document:document-position-offset position)))
              (multiple-value-bind (previous-index previous-offset)
                  (%document-surface-move-left document index offset)
                (unless (and (= previous-index index) (= previous-offset offset))
                  (base:session-edit
                   session :delete-text
                   :range (eikonal.document:make-document-range
                           (%document-editor-position previous-index previous-offset)
                           position))
                  (%document-editor-after-edit pane)))))))))

(define-internal-command (com-document-editor-delete
                          :name "Delete in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (multiple-value-bind (object node)
          (%document-editor-object-at-caret pane session)
        (if (and object node
                 (document-surface-object-editable-p pane node)
                 (inline-object-delete object :forward))
            (progn
              (document-surface-invalidate-layout pane)
              (document-surface-refresh (eikonal.clim:pane-frame pane)))
            (let* ((document (base:session-document session))
                   (position (document-surface-caret pane))
                   (index (eikonal.document:document-position-index position))
                   (offset (eikonal.document:document-position-offset position)))
              (multiple-value-bind (next-index next-offset)
                  (%document-surface-move-right document index offset)
                (unless (and (= next-index index) (= next-offset offset))
                  (base:session-edit
                   session :delete-text
                   :range (eikonal.document:make-document-range
                           position
                           (%document-editor-position next-index next-offset)))
                  (%document-editor-after-edit pane)))))))))

(define-internal-command (com-document-editor-left
                          :name "Document caret left"
                          :command-table document-editor)
    ()
  (let ((pane (document-editor-pane (document-editor-current))))
    (when pane (document-surface-move-caret pane :left))))

(define-internal-command (com-document-editor-right
                          :name "Document caret right"
                          :command-table document-editor)
    ()
  (let ((pane (document-editor-pane (document-editor-current))))
    (when pane (document-surface-move-caret pane :right))))

(define-internal-command (com-document-editor-undo
                          :name "Undo document edit"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (base:session-undo session))
      (document-surface-ensure-caret-visible pane)
      (document-surface-refresh (eikonal.clim:pane-frame pane)))))

(define-internal-command (com-document-editor-redo
                          :name "Redo document edit"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (base:session-redo session))
      (document-surface-ensure-caret-visible pane)
      (document-surface-refresh (eikonal.clim:pane-frame pane)))))

;;; 编辑表在只读表的基础上加文本编辑键；只读 session 的 frame 用只读表，所以这些
;;; 绑定根本不在它的命令表里。
(define-internal-command (com-document-editor-save
                          :name "Save document"
                          :command-table document-editor)
    ()
  "把 tree document 存回它的文件；其他 document 没有可保存的文件。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore pane))
    (when session
      (let ((document (base:session-document session)))
        (cond
          ((typep document 'base:tree-document)
           (handler-case
               (let ((path (base:tree-document-save document)))
                 (document-surface-refresh frame)
                 (mini:display-message "已保存：~a" (namestring path)))
             (error (condition)
               (mini:display-message "存不了：~a" condition))))
          ((typep document 'base:buffer)
           (handler-case
               (let ((path (save-buffer-file document)))
                 (document-surface-refresh frame)
                 (mini:display-message "已保存：~a" (namestring path)))
             (error (condition)
               (mini:display-message "存不了：~a" condition))))
          (t
           (mini:display-message "这个 document 没有可保存的文件")))))))

(tbl:set-key 'com-document-editor-save 'document-editor
             '((#\x :control) (#\s :control)))

(defun document-surface-write-file (session path)
  "把 SESSION 的 buffer document 另存到 PATH；不是 buffer document 给 NIL。

C-x C-w 的公共部分：命令层只负责读路径，写盘与名字由这里管（tree document 走
`TREE-DOCUMENT-SAVE`，没有另存为）。"
  (let ((document (and session (base:session-document session))))
    (when (typep document 'base:buffer)
      (write-buffer-to-path document path)
      path)))

(define-internal-command (com-document-editor-write-file
                          :name "Write document to a file"
                          :command-table document-editor)
    ()
  "C-x C-w：问一个路径，把当前 surface 的 buffer document 存过去（另存为）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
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
      (let ((caret (document-surface-caret pane)))
        (base:session-edit
         session :insert-text
         :range (eikonal.document:make-document-range caret caret)
         :nodes (list (eikonal.document:make-line-break)))
        (%document-editor-after-edit pane)))))

(defun %document-editor-caret-after-delete (document position)
  "删除从 POSITION 开始时，光标该落在哪里（行首 line-break 落到上一行行尾）。"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position)))
    (let ((node (and (< index (eikonal.document:document-node-count document))
                     (eikonal.document:document-node-at document index))))
      (cond
        ((and (>= index 1)
              node
              (eq (eikonal.document:node-kind node) :line-break))
         (let ((previous (eikonal.document:document-node-at document (1- index))))
           (if (and previous
                    (eq (eikonal.document:node-kind previous) :text))
               (eikonal.document:make-document-position
                (1- index) (length (eikonal.document:node-text previous)))
               (eikonal.document:make-document-position index 0))))
        ((and node (eq (eikonal.document:node-kind node) :text))
         (eikonal.document:make-document-position
          index (min offset (length (eikonal.document:node-text node)))))
        (t (eikonal.document:make-document-position index 0))))))

(defun %document-editor-normalize-position (document position)
  "把光标位置折成 fragment/删除合法的节点边界（文本尾 = 下一节点 0）。"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position)))
    (let ((node (and (< index (eikonal.document:document-node-count document))
                     (eikonal.document:document-node-at document index))))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text))
         (if (>= offset (length (eikonal.document:node-text node)))
             (eikonal.document:make-document-position (1+ index) 0)
             (eikonal.document:make-document-position index offset)))
        ((and node (plusp offset))
         (eikonal.document:make-document-position index 0))
        (t position)))))

(defun %document-editor-normalize-range (document range)
  (let* ((start (%document-editor-normalize-position
                 document (eikonal.document:document-range-start range)))
         (end (%document-editor-normalize-position
               document (eikonal.document:document-range-end range))))
    (if (eikonal.document:position<= start end)
        (eikonal.document:make-document-range start end)
        (eikonal.document:make-document-range end start))))

(defun %document-editor-kill-range (pane session range)
  (let* ((document (base:session-document session))
         (range (%document-editor-normalize-range document range))
         (start (eikonal.document:document-range-start range))
         (caret-after (%document-editor-caret-after-delete document start))
         (fragment (eikonal.document:document-fragment document range)))
    (base:kill-ring-push fragment)
    (base:session-edit session :delete-text :range range)
    (setf (base:view-state-caret (base:session-view-state session))
          caret-after)
    (%document-editor-after-edit pane)
    fragment))

(define-internal-command (com-document-editor-kill-line
                          :name "Kill document line"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (let* ((document (base:session-document session))
             (caret (document-surface-caret pane))
             (index (eikonal.document:document-position-index caret))
             (offset (eikonal.document:document-position-offset caret))
             (count (eikonal.document:document-node-count document))
             (node (and (< index count)
                        (eikonal.document:document-node-at document index)))
             (next (and (< (1+ index) count)
                        (eikonal.document:document-node-at document (1+ index))))
             ;; 光标落在行首的 line-break 上时，杀的是下一行文本。
             (line-index (cond ((and node
                                     (eq (eikonal.document:node-kind node)
                                         :text))
                                index)
                               ((and node
                                     (eq (eikonal.document:node-kind node)
                                         :line-break)
                                     next
                                     (eq (eikonal.document:node-kind next)
                                         :text))
                                (1+ index))
                               (t nil)))
             (line-node (and line-index
                             (eikonal.document:document-node-at
                              document line-index))))
        (cond
          ;; 整行文本：从光标杀到文本节点之后的 gap（不是节点内 len，那个位置
          ;; 在 fragment 协议里不是合法 boundary）。
          ((and line-node
                (eq (eikonal.document:node-kind line-node) :text)
                (or (/= line-index index) (< offset (length (eikonal.document:node-text line-node)))))
           (%document-editor-kill-range
            pane session
            (eikonal.document:make-document-range
             (if (= line-index index)
                 caret
                 ;; 光标在行首 line-break 上：连换行一起杀，Emacs 的 C-k 行为。
                 (eikonal.document:make-document-position index 0))
             (eikonal.document:make-document-position (1+ line-index) 0))))
          ;; 空行：杀掉那个 line-break。
          ((and node
                (eq (eikonal.document:node-kind node) :line-break))
           (%document-editor-kill-range
            pane session
            (eikonal.document:make-document-range
             (eikonal.document:make-document-position index 0)
             (eikonal.document:make-document-position (1+ index) 0)))))))))

(define-internal-command (com-document-editor-kill-region
                          :name "Kill document region"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (let ((range (document-surface-selection pane)))
        (when (and range (not (eikonal.document:range-empty-p range)))
          (%document-editor-kill-range pane session range))))))

(define-internal-command (com-document-editor-yank
                          :name "Yank into document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (let ((fragment (base:kill-ring-current)))
        (when fragment
          (let* ((text (eikonal.document:document-fragment-plain-text fragment))
                 (caret (document-surface-caret pane))
                 (index (eikonal.document:document-position-index caret))
                 (offset (eikonal.document:document-position-offset caret)))
            (base:session-edit
             session :insert-text
             :range (eikonal.document:make-document-range caret caret)
             :nodes text)
            (let ((node (and (< index
                                (eikonal.document:document-node-count
                                 (base:session-document session)))
                             (eikonal.document:document-node-at
                              (base:session-document session) index))))
              (when (and node (eq (eikonal.document:node-kind node) :text))
                (setf (base:view-state-caret
                       (base:session-view-state session))
                      (eikonal.document:make-document-position
                       index (+ offset (length text))))))
            (%document-editor-after-edit pane)))))))

(bind-key 'document-editor '(#\Return) 'com-document-editor-newline)
(bind-key 'document-editor '(#\Newline) 'com-document-editor-newline)
(bind-key 'document-editor '(#\k :control) 'com-document-editor-kill-line)
(bind-key 'document-editor '(#\w :control) 'com-document-editor-kill-region)
(bind-key 'document-editor '(#\y :control) 'com-document-editor-yank)
(bind-key 'document-editor '(#\d :control) 'com-document-editor-delete)
(tbl:set-key 'com-document-editor-undo 'document-editor
             '((#\x :control) (#\u :control)))

(bind-key 'document-editor '(:left) 'com-document-editor-left)
(bind-key 'document-editor '(:right) 'com-document-editor-right)
(bind-key 'document-editor '(#\Backspace) 'com-document-editor-backspace)
(bind-key 'document-editor '(:delete) 'com-document-editor-delete)
(bind-key 'document-editor '(#\_ :control) 'com-document-editor-undo)
(bind-key 'document-editor '(#\? :control) 'com-document-editor-redo)

;; 可打印字符：在 DOCUMENT-EDITOR 表里覆盖只读表的 Space/Backspace/n/p 等。
(loop for i from 32 to 126
      for character = (code-char i)
      do (bind-key 'document-editor `(,character)
                   'com-document-editor-insert character))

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

(define-user-command (show-document-editor
                      :name "Show document editor"
                      :command-table global-table)
    ()
  "用户入口：把当前缓冲区按可编辑 document 视图打开。"
  (com-show-document-editor))
