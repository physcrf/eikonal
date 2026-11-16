;;; document 里的块级动作：复制代码块。
;;;
;;; 与格式无关：只认 :BLOCK + block-kind :CODE 的节点，所以 `.md` 树文档、预览等
;;; 只要用块节点就能用。放在 DOCUMENT-EDITOR 之后加载（要用它的命令表与 session
;;; 取用函数）。
(cl:in-package #:eikonal.editor.base)

(defun %document-code-block-at-caret (session)
  "光标所在顶层代码块；不在代码块里给 NIL。"
  (let* ((document (base:session-document session))
         (caret (base:view-state-caret (base:session-view-state session)))
         (path (eikonal.document:document-position-path caret))
         (node (and (plusp (length path))
                    (eikonal.document:document-node-at document (aref path 0)))))
    (when (and node
               (eq (eikonal.document:node-kind node) :block)
               (eq (eikonal.document:node-block-kind node) :code))
      node)))

(define-internal-command (com-document-editor-copy-code-block
                          :name "Copy code block"
                          :command-table document-editor)
    ()
  "把光标所在代码块的文字放进 kill ring（C-y 可粘贴）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame pane))
    (let ((block (and session (%document-code-block-at-caret session))))
      (cond
        ((null block)
         (mini:display-message "光标不在代码块里"))
        (t
         (let ((text (eikonal.document:node-plain-text block)))
           (base:kill-ring-push text)
           (mini:display-message "已复制代码块（~d 字符）" (length text))))))))

(tbl:set-key 'com-document-editor-copy-code-block 'document-editor
             '((#\c :control) (#\b :control)))

;;; ---------------------------------------------------------------------------
;;; 块路径参数（Q3-G2a）：命令直接收一个块对象
;;; ---------------------------------------------------------------------------
;;;
;;; `(block 'block :prompt "block path")` 的字符串由 `PARSE-COMMAND-ARGUMENT` 按
;;; document 解析：路径段是顶层/嵌套子节点下标（"1" / "1.0"）。解析失败在迷你缓冲
;;; 里报出诊断并取消整条命令，不会把字符串硬塞给期待块对象的命令。

(defun block-node-for-path (path &optional document)
  "PATH（vector，如 #(1) / #(1 0)）在当前会话的 document 里对应的块节点。

M-x 的 `(block 'block ...)`、右键 translator 与 mark-block 都从这里解析，保证
「同一个路径指同一个块」。不是块节点、或路径不存在，都给出诊断。"
  (let* ((document (or document
                       (nth-value 2 (%document-editor-session-and-pane))))
         (node (or (eikonal.document:document-node-at-path document path)
                   (error "块路径 ~a 没有节点" path))))
    (unless (eq (eikonal.document:node-kind node) :block)
      (error "~a 不是块节点（kind 是 ~a）" path (eikonal.document:node-kind node)))
    node))

(define-user-command (copy-block :name "Copy block"
                      :command-table global-table
                      :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "block path"))
  "把一个块（路径如 1.0）的纯文本放进 kill ring。"
  (let ((text (eikonal.document:node-plain-text block)))
    (base:kill-ring-push text)
    (mini:display-message "已复制块（~d 字符）" (length text))))

(define-user-command (describe-block :name "Describe block"
                      :command-table global-table
                      :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "block path"))
  "报一个块的 kind、子节点数与首行；不修改文档。"
  (let* ((text (eikonal.document:node-plain-text block))
         (first-line (first (uiop:split-string text :separator '(#\Newline)))))
    (mini:display-message "块 ~a：~d 个子节点；~a"
                          (eikonal.document:node-block-kind block)
                          (length (eikonal.document:node-children block))
                          (or first-line ""))))

(define-user-command (mark-block :name "Select block"
                      :command-table global-table
                      :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "block path"))
  "把选区设成整个块；块必须在文档顶层（嵌套块先选父块）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (position block (eikonal.document:document-nodes document)
                            :test #'eq)))
      (unless index
        (return-from mark-block
          (mini:display-message "这个块不在顶层；先选它的父块")))
      (let* ((path (vector index))
             (text (eikonal.document:node-plain-text block))
             (start (eikonal.document:document-position-from-path document path 0))
             (end (eikonal.document:document-position-from-path
                   document path (length text))))
        (document-surface-set-caret pane end)
        (document-surface-set-selection
         pane (eikonal.document:make-document-range start end))
        (document-surface-refresh pane)
        (mini:display-message "已选中块（~d 字符）" (length text))))))

;;; 右键块 → describe-block（G2b 第一片）：presentation 的对象是路径，translator
;;; 用当前会话的 document 解析成节点再交给命令，和 M-x 的"块路径"是同一个指称。
(eikonal.clim:define-presentation-to-command-translator
    document-block->describe-block
    (document-block-path describe-block global-table
     :gesture :menu :priority 1)
    (path)
  "右键一个块：用 describe-block 报它的信息。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame pane))
    (declare (ignore session))
    (list (block-node-for-path path))))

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
         (path (and caret (eikonal.document:document-position-path caret)))
         (index (and path (plusp (length path)) (aref path 0)))
         (node (and index
                    (< index (eikonal.document:document-node-count document))
                    (eikonal.document:document-node-at document index))))
    (and node
         (eq (eikonal.document:node-kind node) :block)
         node)))

(define-internal-command (com-describe-block-at-caret
                          :name "Describe the block at point"
                          :command-table global-table)
    ()
  "C-h .：报光标所在块的 kind、子节点数与首行。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame pane))
    (let ((block (and session (%document-block-at-caret session))))
      (cond
        ((null block)
         (mini:display-message "光标不在块里"))
        (t
         (let* ((text (eikonal.document:node-plain-text block))
                (first-line (first (uiop:split-string text :separator '(#\Newline)))))
           (mini:display-message "块 ~a：~d 个子节点；~a"
                                 (eikonal.document:node-block-kind block)
                                 (length (eikonal.document:node-children block))
                                 (or first-line ""))))))))

(bind-key 'global-table '((#\h :control) (#\.)) 'com-describe-block-at-caret)
