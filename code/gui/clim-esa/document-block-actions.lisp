;;; document 里的块级动作：复制代码块。
;;;
;;; 与格式无关：只认 :BLOCK + block-kind :CODE 的节点，所以 `.md` 树文档、预览等
;;; 只要用块节点就能用。放在 DOCUMENT-EDITOR 之后加载（要用它的命令表与 session
;;; 取用函数）。
(cl:in-package #:eikonal.editor.surface)

(defun %document-code-block-at-caret (session)
  "光标所在代码块（含代码格里的源码块）；不在代码块里给 NIL。"
  (let* ((document (base:session-document session))
         (caret (base:view-state-caret (base:session-view-state session)))
         (path (doc:document-position-path caret)))
    (multiple-value-bind (cell cell-path)
        (eikonal.code-cell:nearest-code-cell document caret)
      (declare (ignore cell-path))
      (cond
        (cell
         (eikonal.code-cell:code-cell-source-node cell))
        ((plusp (length path))
         (let ((node (doc:document-node-at document (aref path 0))))
           (when (and node
                      (eq (doc:node-kind node) :block)
                      (eq (doc:node-block-kind node) :code))
             node)))))))

(define-internal-command (com-document-editor-copy-code-block
                          :name "Copy code block"
                          :command-table document-editor)
    ()
  "把光标所在代码块的文字放进 kill ring（C-y 可粘贴）。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame pane))
    (let ((block (and session (%document-code-block-at-caret session))))
      (cond
        ((null block)
         (display-message "光标不在代码块里"))
        (t
         (let ((text (doc:node-plain-text block)))
           (base:kill-ring-push text)
           (display-message "已复制代码块（~d 字符）" (length text))))))))

(set-key 'com-document-editor-copy-code-block 'document-editor
             '((#\c :control) (#\b :control)))

;;; ---------------------------------------------------------------------------
;;; 块路径参数（Q3-G2a）：命令直接收一个块对象
;;; ---------------------------------------------------------------------------
;;;
;;; `(block 'block :prompt "block path")` 的 M-x 参数走 `ACCEPT-PRESENTATION`
;;; （点块，或输入路径/类型名）。没有编辑区窗格时回落到
;;; `PARSE-COMMAND-ARGUMENT`：路径段是顶层/嵌套子节点下标（"1" / "1.0"），解析
;;; 失败在迷你缓冲里报诊断并取消整条命令，不会把字符串硬塞给期待块对象的命令。

(define-user-command (copy-block :name "Copy block"
                      :command-table global-table
                      :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "block path"))
  "把一个块（路径如 1.0）的纯文本放进 kill ring。"
  (let ((text (doc:node-plain-text block)))
    (base:kill-ring-push text)
    (display-message "已复制块（~d 字符）" (length text))))

(define-user-command (describe-block :name "Describe block"
                      :command-table global-table
                      :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "block path"))
  "报一个块的 kind、子节点数与首行；不修改文档。"
  (let* ((text (doc:node-plain-text block))
         (first-line (first (uiop:split-string text :separator '(#\Newline)))))
    (display-message "块 ~a：~d 个子节点；~a"
                          (doc:node-block-kind block)
                          (length (doc:node-children block))
                          (or first-line ""))))

(define-user-command (mark-block :name "Select block"
                      :command-table global-table
                      :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "block path"))
  "把选区设成整个块；块必须在文档顶层（嵌套块先选父块）。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (position block (doc:document-nodes document)
                            :test #'eq)))
      (unless index
        (return-from mark-block
          (display-message "这个块不在顶层；先选它的父块")))
      (let* ((path (vector index))
             (text (doc:node-plain-text block))
             (start (doc:document-position-from-path document path 0))
             (end (doc:document-position-from-path
                   document path (length text))))
        (eikonal.editor.surface:document-surface-set-caret pane end)
        (eikonal.editor.surface:document-surface-set-selection
         pane (doc:make-document-range start end))
        (eikonal.editor.surface:document-surface-refresh pane)
        (display-message "已选中块（~d 字符）" (length text))))))

;;; 右键块 → describe-block（G2b 第一片）：presentation 的对象是节点 handle，
;;; translator 用同一个 PRESENTATION-ARGUMENT-VALUE（M-x 的 accept 也走它）把它
;;; 解析成块节点。右键和 M-x 因此是同一个命令、同一种指称。
(eikonal.clim:define-presentation-to-command-translator
    document-node->describe-block
    (eikonal.presentation.types:block describe-block global-table
     :gesture :menu :priority 1)
    (handle)
  "右键一个块：用 describe-block 报它的信息。"
  (incf *block-describe-translator-count*)
  (list (presentation-argument-value handle 'block)))

;;; 键盘：C-h . 报**光标所在块**的信息（与右键、M-x 同一个命令语义）。
;;;
;;; **不能写成 presentation translator**：这套 CLIM 的 translator 只支持**一个**手势，
;;; `:gesture ((#\h :control) (#\.))` 这种序列会被原样存下来，之后
;;; `EVENT-MATCHES-GESTURE-NAME-P` / `GESTURES-FOR-POINTER-DOCUMENTATION` 把它当「手势名」
;;; 去查，鼠标一划到块上就在迷你缓冲里报「... is not a valid gesture name」（用户
;;; 2026-11-16 报，2026-11-11 加的那条 translator 一直没生效过）。改成一个普通命令绑定。
(defun %document-block-at-caret (session)
  "光标所在顶层块节点；不在块里给 NIL。

**先查节点数再取节点**：空文档（聊天输入框）上 `(0,0)` 是个合法位置，但
`DOCUMENT-NODE-AT ... 0` 会报 `DOCUMENT-BOUNDARY-ERROR`；按键命令不该把错误甩到
迷你缓冲里，也不该为了正常路径去吞错。"
  (let* ((document (base:session-document session))
         (caret (base:view-state-caret (base:session-view-state session)))
         (path (and caret (doc:document-position-path caret)))
         (index (and path (plusp (length path)) (aref path 0)))
         (node (and index
                    (< index (doc:document-node-count document))
                    (doc:document-node-at document index))))
    (and node
         (eq (doc:node-kind node) :block)
         node)))

(define-internal-command (com-describe-block-at-caret
                          :name "Describe the block at point"
                          :command-table global-table)
    ()
  "C-h .：报光标所在块的 kind、子节点数与首行。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame pane))
    (let ((block (and session (%document-block-at-caret session))))
      (cond
        ((null block)
         (display-message "光标不在块里"))
        (t
         (let* ((text (doc:node-plain-text block))
                (first-line (first (uiop:split-string text :separator '(#\Newline)))))
           (display-message "块 ~a：~d 个子节点；~a"
                                 (doc:node-block-kind block)
                                 (length (doc:node-children block))
                                 (or first-line ""))))))))

(bind-key 'global-table '((#\h :control) (#\.)) 'com-describe-block-at-caret)

;;; 左键块 → 交给原来的“按像素处理点击”逻辑（CG1.5 第五片，CG2.1 修正）。
;;;
;;; record 路径的块现在是 CLIM presentation；命令循环里点击命中 presentation 时
;;; STREAM-INPUT-WAIT 先跑 translator，命中就不再把这个点击交给 pane 的
;;; HANDLE-EVENT。命令从 *PRESENTATION-CLICK-EVENT* 取同一次点击的坐标，调
;;; DOCUMENT-SURFACE-NOTE-PRESS（与 HANDLE-EVENT 共用，含拖动锚点），
;;; 光标/选区/对象/链接的语义与未记录路径完全一致，且不会被处理两次。
(defvar *block-describe-translator-count* 0
  "Test instrumentation: describe-block translator invocations.")

(defvar *document-click-translator-count* 0
  "Test instrumentation: number of translator-driven document clicks.")

(defvar *document-block-action-hook* nil
  "Optional click hook for block-specific controls: (lambda (handle event) -> handled-p).")

(defun %document-click-from-presentation (event)
  "Run the document click for the original presentation pointer EVENT.

EVENT is captured in the translator body: by the time the command runs the
dynamic *PRESENTATION-CLICK-EVENT* binding is gone, so it must travel as a
command argument."
  (incf *document-click-translator-count*)
  (when event
    (let ((pane (eikonal.clim:event-sheet event)))
      (when (typep pane 'document-surface-pane)
        (document-surface-note-press pane event)))))

(define-internal-command (com-document-block-click
                          :name "Click block"
                          :command-table global-table)
    ((object t) (event t))
  "把块 presentation 的左键点击交给 DOCUMENT-SURFACE-NOTE-PRESS。
先给块内控件（例如代码格运行按钮）一个拦截机会。"
  (if (and *document-block-action-hook*
           (funcall *document-block-action-hook* object event))
      t
      (%document-click-from-presentation event)))

(define-internal-command (com-document-node-click
                          :name "Click document node"
                          :command-table global-table)
    ((object t) (event t))
  "把任意节点 presentation 的左键点击交给 DOCUMENT-SURFACE-NOTE-PRESS。"
  (declare (ignore object))
  (%document-click-from-presentation event))

(eikonal.clim:define-presentation-to-command-translator
    document-node->click
    (eikonal.presentation.types:block com-document-block-click global-table
     :gesture :select :priority 200)
    (handle)
  "左键一个块：把这次点击事件传给命令（动态变量到命令执行时已经出界）。"
  (list handle (eikonal.clim:current-presentation-click-event)))

(eikonal.clim:define-presentation-to-command-translator
    document-node->click-base
    (eikonal.presentation.types:document-node com-document-node-click global-table
     :gesture :select :priority 200)
    (handle)
  "左键文本/链接等节点：同样把点击事件传给命令。"
  (list handle (eikonal.clim:current-presentation-click-event)))
