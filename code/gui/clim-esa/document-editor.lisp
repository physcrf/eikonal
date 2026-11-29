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
  (doc:make-document-position index offset))

(defun %document-editor-range (start-index end-index)
  (doc:make-document-range
   (%document-editor-position start-index 0)
   (%document-editor-position end-index 0)))

(defun %document-editor-replace-node-text (source index text)
  "Replace the text-run node at INDEX with TEXT (empty TEXT deletes the node)."
  (doc:document-replace
   source
   (%document-editor-range index (1+ index))
   (if (zerop (length text))
       '()
       (list (doc:make-text-run text)))))

(defun document-editor-insert-character (source index offset character)
  "Insert CHARACTER at (INDEX, OFFSET); answer the new (values index offset).

The edit runs as one document transaction, so a buffer source gets a node-level
undo step (not a per-item primitive).  At a line-break/object boundary
the character joins the previous text run when there is one; otherwise a new
text-run node is inserted.
"
  (doc:with-document-edit (source)
    (let* ((nodes (doc:document-nodes source))
           (node (nth index nodes))
           (previous (and (plusp index) (nth (1- index) nodes))))
      (cond
        ((and node (eq (doc:node-kind node) :text))
         (let* ((text (doc:node-text node))
                (offset (min (max 0 offset) (length text)))
                (new (concatenate 'string
                                  (subseq text 0 offset)
                                  (string character)
                                  (subseq text offset))))
           (%document-editor-replace-node-text source index new)
           (values index (1+ offset))))
        ((and previous (eq (doc:node-kind previous) :text))
         (let* ((text (doc:node-text previous))
                (new (concatenate 'string text (string character))))
           (%document-editor-replace-node-text source (1- index) new)
           (values (1- index) (1+ (length text)))))
        (t
         (doc:document-insert
          source (%document-editor-position index 0)
          (list (doc:make-text-run (string character))))
         (values index 1))))))

(defun document-editor-backspace (source index offset)
  "Delete the character before (INDEX, OFFSET); answer the new position."
  (doc:with-document-edit (source)
    (let* ((nodes (doc:document-nodes source))
           (node (nth index nodes)))
      (cond
        ((and node (eq (doc:node-kind node) :text) (plusp offset))
         (let* ((text (doc:node-text node))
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
                    (eq (doc:node-kind previous) :text))
               (let* ((previous-text (doc:node-text previous))
                      (current-text (if (and node
                                             (eq (doc:node-kind node)
                                                 :text))
                                        (doc:node-text node)
                                        ""))
                      (previous-length (length previous-text))
                      (merged (concatenate
                               'string
                               (subseq previous-text 0 (max 0 (1- previous-length)))
                               current-text)))
                 (doc:document-replace
                  source (%document-editor-range previous-index (1+ index))
                  (if (zerop (length merged))
                      '()
                      (list (doc:make-text-run merged))))
                 (values previous-index (max 0 (1- previous-length))))
               (let ((before (and (plusp previous-index)
                                  (nth (1- previous-index) nodes))))
                 (doc:document-replace
                  source (%document-editor-range previous-index index) '())
                 ;; 删掉行首的 line-break 会合并两行；光标落在上一行文本末尾。
                 (if (and (eq (doc:node-kind previous) :line-break)
                          before
                          (eq (doc:node-kind before) :text))
                     (values (1- previous-index)
                             (length (doc:node-text before)))
                     (values previous-index 0))))))
        (t (values index offset))))))

(defun document-editor-delete (source index offset)
  "Delete the character after (INDEX, OFFSET); answer the new position."
  (doc:with-document-edit (source)
    (let* ((nodes (doc:document-nodes source))
           (node (nth index nodes)))
      (cond
        ((and node (eq (doc:node-kind node) :text)
              (< offset (length (doc:node-text node))))
         (let* ((text (doc:node-text node))
                (offset (max 0 offset))
                (new (concatenate 'string
                                  (subseq text 0 offset)
                                  (subseq text (1+ offset)))))
           (%document-editor-replace-node-text source index new)
           (values index offset)))
        ((< (1+ index) (length nodes))
         (let* ((next-index (1+ index))
                (next (nth next-index nodes)))
           (if (and next (eq (doc:node-kind next) :text))
               (let* ((current-text (if (and node
                                             (eq (doc:node-kind node)
                                                 :text))
                                        (doc:node-text node)
                                        ""))
                      (merged (concatenate 'string current-text
                                           (doc:node-text next))))
                 (doc:document-replace
                  source (%document-editor-range index (1+ next-index))
                  (if (zerop (length merged))
                      '()
                      (list (doc:make-text-run merged))))
                 (values index offset))
               (progn
                 (doc:document-replace
                  source (%document-editor-range next-index (1+ next-index)) '())
                 (values index offset)))))
        (t (values index offset))))))

;; 与 document surface 共用同一套移动规则：兼容原语只做委托，不再各留一份实现。
(defun document-editor-move-left (source index offset)
  (%document-surface-move-left source index offset))

(defun document-editor-move-right (source index offset)
  (%document-surface-move-right source index offset))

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
  (:command-table (document-editor :inherit-from (text-editing-table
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

;;; ---------------------------------------------------------------------------
;;; 兼容的窗格访问器：旧审计/调用方按这些名字读（读的是 session 的 view state）
;;; ---------------------------------------------------------------------------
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
        (doc:document-position-index
         (base:view-state-caret (base:session-view-state session)))
        0)))

(defun document-editor-pane-caret-offset (pane)
  (let ((session (and pane (document-surface-session pane))))
    (if session
        (doc:document-position-offset
         (base:view-state-caret (base:session-view-state session)))
        0)))

(defun document-editor-caret-clamped (pane)
  (let ((caret (document-surface-caret pane)))
    (if caret
        (values (doc:document-position-index caret)
                (doc:document-position-offset caret))
        (values 0 0))))
;;; ---------------------------------------------------------------------------
;;; 打开
;;; ---------------------------------------------------------------------------

(defun document-editor-title (document fallback)
  (or (with-noted-errors () (eikonal.esclados.utils:name document))
      fallback))

;;; ---------------------------------------------------------------------------
;;; 只读 document session（Phase G 的面板基座）
;;; ---------------------------------------------------------------------------

(base:define-mode read-only-document-mode
    (:description "Read-only document"
     :documentation "只读 document 模式：查看帮助、聊天等派生的只读文档。"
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
    (with-noted-errors () (document-surface-refresh frame))
    frame))

(defparameter +document-refresh-interval+ 0.5
  "带 builder 的只读 document 面板多久重建一次（秒）。")

(defclass document-refresh-tick-event (eikonal.clim:timer-event) ())

(defun schedule-document-refresh-tick (frame)
  (with-noted-errors ()
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'document-refresh-tick-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     +document-refresh-interval+)))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event document-refresh-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (and (typep frame 'document-editor)
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (let ((builder (document-editor-refresh-builder frame)))
        (when builder
          (with-noted-errors ()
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
                       ((typep source 'doc:document)
                        (base:make-document-session source :backend :tree))
                       (t
                        (error "~s 不是 buffer、document 或 document-session。"
                               source)))))
    (open-document-session session :title title)))
