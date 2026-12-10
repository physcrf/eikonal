;;; Markdown 主模式：命令表继承 fundamental-table，视图类换成 markdown 视图。
(cl:in-package #:eikonal.markdown)

(eikonal.clim:define-command-table markdown-table
  :inherit-from (fundamental-table))

;;; Document 模式要有文本插入键：MARKDOWN-TABLE 继承的是 fundamental-table
;;; （ASCII 键进 COM-INSERT-ITEM，改缓冲区），而 tree document 没有 buffer。
;;; 这里显式继承 text-editing-table，把可打印字符接到
;;; COM-DOCUMENT-EDITOR-INSERT；source 模式仍用 global-table。
(eikonal.clim:define-command-table markdown-document-table
  :inherit-from (text-editing-table markdown-table))

;;; ---------------------------------------------------------------------------
;;; 一份派生缓存（IN1.2）
;;; ---------------------------------------------------------------------------
;;;
;;; 以前是四份 buffer-local 值（document/source、blocks/source），每次查询都用
;;; `(string= source cached-source)` 全串比较。现在是一份派生对象，键是
;;; DOCUMENT-EDIT-EPOCH：内容在一个 epoch 内不会变，所以命中判断是一次整数比较；
;;; 且一次重解析同时算 blocks 与 document，不再解析两遍。

(defstruct (markdown-derivation (:constructor %make-markdown-derivation))
  (epoch nil)
  (source "")
  (blocks '())
  (document nil))

(defun markdown-derivation (buffer)
  "BUFFER 当前的派生对象；epoch 变了就重解析（块只解析一次）。"
  (let* ((epoch (eikonal.document:document-edit-epoch buffer))
         (cached (buffer-local-value buffer :markdown-derivation)))
    (if (and cached (eql epoch (markdown-derivation-epoch cached)))
        cached
        (let* ((source (buffer-text buffer))
               (blocks (markdown-blocks source))
               (derivation (%make-markdown-derivation
                            :epoch epoch
                            :source source
                            :blocks blocks
                            :document (make-markdown-document-from-blocks blocks))))
          (setf (buffer-local-value buffer :markdown-derivation) derivation)
          derivation))))

(defun markdown-buffer-document (buffer)
  "BUFFER 的**渲染投影**缓存（块摊平成行内节点），正文变了就重解析。

内容真相是 `:MARKDOWN` codec 解析出的树；这个投影只给预览和按行绘制的消费方。
"
  (markdown-derivation-document (markdown-derivation buffer)))

(defun markdown-buffer-blocks (buffer)
  "BUFFER 的解析块缓存（块 plist，含 :SOURCE-START/:SOURCE-END）。

UD1 Stage 2.4：blocks 只是解析缓存，不是内容真相；结构命令靠它定位 span，序列化
永远走树（`:MARKDOWN` codec）的 raw/span，不读这里。
"
  (markdown-derivation-blocks (markdown-derivation buffer)))

(define-hook markdown-mode-hook
  :documentation "Markdown 模式进入时刷新 document 缓存。")

(defun markdown-mode-enter (buffer)
  (setf (buffer-local-value buffer :markdown-derivation) nil)
  ;; Warm the one derivation (it parses blocks and builds the document once).
  (markdown-derivation buffer)
  (markdown-refresh-decorations buffer)
  (setf (buffer-local-value buffer :markdown-change-listener)
        (document-add-change-listener buffer #'markdown-on-change)))

(add-hook 'markdown-mode-hook #'markdown-mode-enter)

(define-mode markdown-mode
    (:description "Markdown"
     :lighter "MD"
     :command-table 'markdown-table
     :comment-syntax "<!-- "
     :hook markdown-mode-hook
     :leave-hook 'markdown-mode-leave)
  ;; 模式体在加载时跑；真正的每缓冲区状态以后要加就在这里。
  nil)

(define-mode markdown-document-mode
    (:description "Markdown (document)"
     :lighter "MD·结构"
     :parent markdown-mode
     :command-table 'markdown-document-table
     ;; GM1.1：结构视图是阅读面，默认比例字体；source 模式仍是等宽。
     :variables ((:font-profile :prose))
     :hook markdown-mode-hook
     :leave-hook 'markdown-mode-leave)
  nil)

(define-mode markdown-source-mode
    (:description "Markdown (source)"
     :lighter "MD·源"
     :parent markdown-mode
     :command-table 'global-table
     :hook markdown-mode-hook
     :leave-hook 'markdown-mode-leave)
  nil)

(define-file-type ("md" "markdown" "mdown" "mkd") markdown-mode)

(defun markdown-canonical-text-p (text)
  "TEXT 是否已经是 canonical Markdown（允许恰好一个结尾换行）。"
  (string= (string-right-trim '(#\Newline) text)
           (markdown-canonical-serialize text)))

(defun markdown-enhance-document (document)
  "显式切到 document 模式（模型即真相，canonical 写回）。"
  (setf (markdown-tree-document-source-mode-p document) nil)
  'markdown-document-mode)

(defun markdown-source-document (document)
  "显式切到 source 模式（文本即真相，源保真写回）。"
  (setf (markdown-tree-document-source-mode-p document) t)
  'markdown-source-mode)

(defun markdown-source-text-file-p (path)
  "PATH 不是 canonical Markdown 时，打开成纯文本 source 缓冲区。"
  (handler-case
      (not (markdown-canonical-text-p
            (uiop:read-file-string path :external-format :utf-8)))
    (error () nil)))

(defun markdown-mode-for-document (document)
  "G6e：canonical 文件直接 document 模式；非规范文件默认 source 模式。"
  (let* ((source (markdown-tree-document-source document))
         (canonical (markdown-canonical-text-p source)))
    (setf (markdown-tree-document-source-mode-p document) (not canonical))
    (if canonical 'markdown-document-mode 'markdown-source-mode)))

;;; ---------------------------------------------------------------------------
;;; WB1 Stage 3：围栏代码块里的词边界按标识符走
;;; ---------------------------------------------------------------------------
;;;
;;; mode 只给「这个位置是什么 kind」的意见，怎么切词由 core 的 `NEXT-WORD-BOUNDARY`
;;; 决定。围栏行本身（开/闭）仍按散文 —— 那是语法，不是内容。

(defun markdown-fence-line-p (line)
  "行首（去空白后）是 ``` 或 ~~~：围栏的开/闭行。"
  (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
    (and (>= (length trimmed) 3)
         (or (every (lambda (character) (char= character #\`))
                    (subseq trimmed 0 3))
             (every (lambda (character) (char= character #\~))
                    (subseq trimmed 0 3))))))

(defun markdown-fence-code-offset-p (text offset)
  "OFFSET 落在围栏代码块**内容行**里给 T；开/闭行与正文给 NIL。"
  (let ((length (length text))
        (start 0)
        (inside nil)
        (target (min (max offset 0) (length text))))
    (loop while (< start length)
          for line-end = (or (position #\Newline text :start start) length)
          for line = (subseq text start line-end)
          do (cond ((markdown-fence-line-p line)
                    (setf inside (not inside)))
                   ((and inside (<= start target) (< target line-end))
                    (return-from markdown-fence-code-offset-p t)))
             (setf start (1+ line-end)))
    nil))

(defmethod eikonal.editor.api:mode-word-boundary-kind
    ((mode markdown-mode) document text offset)
  "Markdown：围栏代码块里是 :CODE，其余交给 core 按节点类型兜底。"
  (declare (ignore mode document))
  (and (markdown-fence-code-offset-p text offset) :code))

;;; ---------------------------------------------------------------------------
;;; document 能力与 codec（roadmap §3.2）
;;;
;;; Markdown 的源码是真相：document 是源码的投影，结构命令改源码 span，未编辑区域
;;; 逐字保留。能力集合包含行内标记与块结构，但不含 :INLINE.OBJECT —— 任意对象是
;;; eik mode 的事；链接和图片单独列出，因为它们有明确的 Markdown 写法。
;;; ---------------------------------------------------------------------------

(defmethod mode-document-capabilities ((mode markdown-mode))
  (declare (ignore mode))
  '(:text.edit
    :text.markup
    :inline.link
    :inline.image
    :block.heading
    :block.list
    :block.quote
    :block.code
    :block.table
    :block.edit
    :selection
    :copy))

(defmethod mode-parse-document ((mode markdown-mode) source &key path)
  (declare (ignore mode path))
  (document-parse source :markdown))

(defmethod mode-serialize-document ((mode markdown-mode) document &key path)
  (declare (ignore mode path))
  ;; 缓冲区正文就是当前源码；解析出来的树（`:MARKDOWN` codec）按 raw/span 序列化
  ;; （未编辑逐字节、编辑最小重写）。渲染投影没有内容存储，不参与序列化。
  (cond ((typep document 'buffer) (buffer-text document))
        ((typep document 'markdown-tree-document)
         (document-serialize document :markdown))
        ((typep document 'markdown-document)
         (error "渲染投影不能反向序列化；请用文档树或缓冲区正文。"))
        (t (document-serialize document :markdown))))

;;; 保存前的规范化入口：解析 Markdown，按规范标记重新生成纯文本，再通过 document
;;; replace 写回缓冲区。未编辑区域本来就有 :SOURCE，所以默认序列化其实逐字不变；
;;; 这个命令显式走 :MARKDOWN-CANONICAL，用来整理手写标记（例如 __x__ -> **x**）。
(defun markdown-normalize-buffer (buffer)
  (let* ((source (buffer-text buffer))
         (normalized (markdown-serialize-blocks (markdown-buffer-blocks buffer)
                                                :prefer-source nil))
         (nodes (document-nodes (make-text-document normalized))))
    (unless (string= source normalized)
      (let ((session (make-buffer-document-session buffer :mode markdown-mode)))
        (session-edit
         session :replace-text
         :range (make-document-range (make-document-position 0 0)
                                     (document-end-position buffer))
         :nodes nodes)))
    normalized))

(eikonal.editor.api:define-internal-command (com-markdown-normalize-buffer
                 :name "Normalize Markdown buffer"
                 :command-table markdown-table) ()
  "用 :MARKDOWN-CANONICAL 重写当前 Markdown 缓冲区（规范标记）。"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (eikonal.editor.api:display-message "当前没有缓冲区")
        (progn
          (markdown-normalize-buffer buffer)
          (eikonal.editor.api:display-message "Markdown 已规范化")))))

;; UD1 Stage 2.4：不再有「保存前把块序列化写回缓冲区」的钩子 —— 缓冲区正文就是用户
;; 保存的东西；`:MARKDOWN` 树的 raw/span 只在程序化解析/重写时用。

;;; 行内 Markdown：把强调/代码/链接落成 decoration（编辑器里就能看到粗体/斜体/代码/蓝链）。
(defun markdown-split-lines (text)
  (let ((lines '()) (start 0))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (push (subseq text start (or newline (length text))) lines)
        (if newline (setf start (1+ newline)) (return))))
    (nreverse lines)))

(defun markdown-inline-spans (line)
  "Return (START END ATTRIBUTES) spans inside LINE for common inline markup.

Attributes name a face (`:face :markdown-link' ...), not a resolved color: the
layout resolves it per redraw, so loading a theme changes existing buffers
without reparsing or refreshing their decorations."
  (let ((spans '())
        (length (length line))
        (index 0))
    (labels ((emit (start end attributes)
               (when (< start end)
                 (push (list start end attributes) spans)))
             (find-close (marker from)
               (search marker line :start2 from)))
      (loop while (< index length)
            do (let ((char (char line index)))
                 (cond
                   ((char= char #\`)
                    (let ((close (position #\` line :start (1+ index))))
                      (if close
                          (progn (emit (1+ index) close
                                       (list :face :markdown-code-inline))
                                 (setf index (1+ close)))
                          (incf index))))
                   ((and (char= char #\*) (< (1+ index) length)
                         (char= (char line (1+ index)) #\*))
                    (let ((close (find-close "**" (+ index 2))))
                      (if close
                          (progn (emit (+ index 2) close
                                       (list :face :markdown-strong))
                                 (setf index (+ close 2)))
                          (incf index))))
                   ((and (char= char #\~) (< (1+ index) length)
                         (char= (char line (1+ index)) #\~))
                    (let ((close (find-close "~~" (+ index 2))))
                      (if close
                          (progn (emit (+ index 2) close
                                       '(:face :markdown-emphasis :underline t))
                                 (setf index (+ close 2)))
                          (incf index))))
                   ((char= char #\[)
                    (let ((close (position #\] line :start (1+ index))))
                      (if (and close (< (1+ close) length)
                               (char= (char line (1+ close)) #\())
                          (let ((url-close (position #\) line :start (+ close 2))))
                            (if url-close
                                (progn (emit (1+ index) close
                                             (list :face :markdown-link))
                                       (setf index (1+ url-close)))
                                (incf index)))
                          (incf index))))
                   ((member char '(#\* #\_))
                    (let ((close (position char line :start (1+ index))))
                      (if close
                          (progn (emit (1+ index) close
                                       (list :face :markdown-emphasis))
                                 (setf index (1+ close)))
                          (incf index))))
                   (t (incf index)))))
      (nreverse spans))))

(defun markdown-refresh-decorations (buffer)
  "Recompute inline decorations for BUFFER from its current text."
  (clear-decorations buffer)
  (let ((lines (markdown-split-lines (buffer-text buffer))))
    (loop for line in lines
          for line-number from 0
          do (dolist (span (markdown-inline-spans line))
               (destructuring-bind (start end attributes) span
                 (add-decoration buffer line-number start line-number end
                                 attributes)))))
  buffer)

(defun markdown-mode-leave (buffer mode)
  (declare (ignore mode))
  (document-remove-change-listener
   buffer (buffer-local-value buffer :markdown-change-listener))
  (setf (buffer-local-value buffer :markdown-change-listener) nil)
  (clear-decorations buffer))

(defun markdown-common-prefix-length (old new)
  (let ((limit (min (length old) (length new))))
    (loop for index below limit
          while (char= (char old index) (char new index))
          finally (return index))))

(defun markdown-common-suffix-length (old new prefix)
  (let ((old-length (length old))
        (new-length (length new)))
    (loop for count from 0
          while (and (< (+ prefix count) old-length)
                     (< (+ prefix count) new-length)
                     (char= (char old (- old-length 1 count))
                            (char new (- new-length 1 count))))
          finally (return count))))

(defun markdown-invalidate-caches (buffer)
  "正文变了：丢掉派生缓存（下次按需重解析）。

编辑期间不做「把改过的块标 :EDITED」——块不再是内容真相，保存写的就是缓冲区正文。
派生对象的 epoch 键本来就会让旧缓存失效；这个函数留给显式丢弃（模式切换、测试）。
"
  (setf (buffer-local-value buffer :markdown-derivation) nil)
  buffer)

(defun markdown-on-change (buffer)
  ;; The derivation revalidates itself by epoch; only the decorations are eager.
  (markdown-refresh-decorations buffer))

(defun markdown-preview-document (buffer)
  "预览用的 document：**树**（块/表格/代码是真结构），不是摊平投影。

预览窗口只读、只滚动、没有光标，所以不需要位置映射；用树之后代码卡/表格框由
`PAINT-BLOCK-FRAME` 画（UD1 Stage 3.5）。行内样式仍由 `MARKDOWN-RUN-NODES` 解析
（标题加粗、行内代码、链接/图片 resolver 不变）。
"
  (let* ((file (buffer-file buffer))
         (*default-pathname-defaults*
           (if file
               (make-pathname :name nil :type nil :defaults file)
               *default-pathname-defaults*)))
    (eikonal.document:document-parse (buffer-text buffer) :markdown)))

(eikonal.editor.api:define-internal-command (com-markdown-preview
                 :name "Preview Markdown"
                 :command-table markdown-table) ()
  "把当前缓冲区解析成 document，在只读 document 窗口里渲染（标记隐藏）。

窗口用 builder 源，每 0.5 秒重新解析缓冲区，所以边写边看。
"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (eikonal.editor.api:display-message "当前没有缓冲区")
        (progn
          (open-document-window
           nil
           :builder (lambda () (markdown-preview-document buffer))
           :title "*Markdown Preview*")
          (eikonal.editor.api:display-message "Markdown 预览已打开")))))

(eikonal.editor.api:define-internal-command (com-markdown-view-rendered
                 :name "View Markdown rendered"
                 :command-table markdown-table) ()
  "把当前缓冲区解析成树，在**只读** document surface 里打开（渲染块、光标可走）。

和 `markdown-preview` 的区别：预览是只滚动、没有光标的 document 窗口；这里是真正的
document surface session（树 document + path 光标/选区），只是 `:read-only t`。编辑仍回
缓冲区（Stage 4 的可编辑树 surface 还没接，见 UD1 4.1/4.4）。
"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (eikonal.editor.api:display-message "当前没有缓冲区")
        (let* ((document (eikonal.document:document-parse (buffer-text buffer) :markdown))
               (session (eikonal.editor.api:make-document-session
                         document :mode markdown-mode :backend :tree
                         :read-only t)))
          (eikonal.editor.api:open-document-session
           session :title "*Markdown (rendered)*")
          (eikonal.editor.api:display-message "Markdown 渲染视图已打开（只读）")))))

(bind-key 'markdown-table '((#\c :control) (#\v :control))
          'markdown-view-rendered)
(bind-key 'markdown-table '((#\c :control) (#\p :control))
          'markdown-preview)
(bind-key 'markdown-table '((#\c :control) (#\n :control))
          'normalize-markdown-buffer)

(defun markdown-toggle-task (buffer)
  "Toggle `[ ]` / `[x]` on BUFFER's current line; answer T when changed."
  (let* ((line (current-line-number buffer))
         (text (buffer-line-string buffer line)))
    (when text
      (let ((position (or (search "[ ]" text)
                          (search "[x]" text)
                          (search "[X]" text))))
        (when position
          (let* ((replacement (if (char= (char text (1+ position)) #\Space)
                                  "x"
                                  " "))
                 (session (make-buffer-document-session
                           buffer :mode markdown-mode))
                 (range (make-document-range
                         (document-line-column-position buffer line (1+ position))
                         (document-line-column-position buffer line (+ position 2)))))
            (session-edit session :replace-text :range range
                          :nodes (document-nodes (make-text-document replacement)))
            t))))))

(eikonal.editor.api:define-internal-command (com-markdown-toggle-task
                 :name "Toggle Markdown task" :command-table markdown-table) ()
  (let ((buffer (current-buffer)))
    (cond ((null buffer)
           (eikonal.editor.api:display-message "当前没有缓冲区"))
          ((markdown-toggle-task buffer)
           (eikonal.editor.api:display-message "任务状态已切换"))
          (t
           (eikonal.editor.api:display-message "这一行没有任务复选框")))))

(bind-key 'markdown-table '((#\c :control) (#\t :control))
          'markdown-toggle-task-at-point)


;;; 用户入口：M-x/键绑定只暴露无 COM- 的名字。
;;; ---------------------------------------------------------------------------
;;; ---------------------------------------------------------------------------
;;; 树 session 里插入新块（Stage 4.4 结构命令）
;;; ---------------------------------------------------------------------------
;;;
;;; 光标所在行/块之后插入一个骨架块（标题/代码/引用/列表），源码文本记在
;;; `MARKDOWN-TREE-INSERT-BLOCK` 的插入表里；撤销删掉节点后插入记录自动失效。

(defun %markdown-tree-insert-index (document caret)
  "光标所在行之后的插入下标：段落行取行尾断点之后，块取块的下一项。"
  (let* ((nodes (eikonal.document:document-nodes document))
         (top (aref (eikonal.document:document-position-path caret) 0))
         (node (nth top nodes)))
    (if (and node (eq (eikonal.document:node-kind node) :block))
        top
        (let ((break-index
                (loop for index from top below (length nodes)
                      when (getf (eikonal.document:node-attributes
                                  (nth index nodes))
                                 :source-start)
                        return index)))
          (or break-index (1- (length nodes)))))))

(defun %markdown-tree-insert-block-command (kind &key (level 2))
  (let ((session (eikonal.editor.api:current-document-session)))
    (if (null session)
        (eikonal.editor.api:display-message "当前窗口不是 document 编辑窗口")
        (let ((document (eikonal.editor.api:session-document session)))
          (if (not (typep document 'markdown-tree-document))
              (eikonal.editor.api:display-message "当前文档不是 Markdown 树文档")
              (handler-case
                  (let* ((caret (eikonal.editor.api:view-state-caret
                                 (eikonal.editor.api:session-view-state session)))
                         (index (%markdown-tree-insert-index document caret)))
                    (eikonal.document:with-document-transaction (document)
                      (let ((transaction
                              (eikonal.document:current-document-transaction
                               document)))
                        (when (and transaction
                                   (null (eikonal.document:document-transaction-owner
                                          transaction)))
                          (setf (eikonal.document:document-transaction-owner
                                 transaction)
                                session)))
                      (markdown-tree-insert-block document index kind
                                                  :level level :after t)
                      (setf (eikonal.editor.api:view-state-caret
                             (eikonal.editor.api:session-view-state session))
                            (eikonal.document:make-document-position
                             (min (1+ index)
                                  (1- (length (eikonal.document:document-nodes
                                               document))))
                             0)))
                    (eikonal.editor.api:refresh-current-pane)
                    (eikonal.editor.api:display-message "已插入新块"))
                (error (condition)
                  (eikonal.editor.api:display-message "~a" condition))))))))

(eikonal.editor.api:define-internal-command (com-markdown-tree-insert-heading
                 :name "Insert heading block") ()
  (eikonal.markdown::%markdown-tree-insert-block-command :heading :level 2))

(eikonal.editor.api:define-internal-command (com-markdown-tree-insert-code-block
                 :name "Insert code block") ()
  (eikonal.markdown::%markdown-tree-insert-block-command :code))

(eikonal.editor.api:define-internal-command (com-markdown-tree-insert-quote
                 :name "Insert quote block") ()
  (eikonal.markdown::%markdown-tree-insert-block-command :quote))

(eikonal.editor.api:define-internal-command (com-markdown-tree-insert-list-item
                 :name "Insert list item") ()
  (eikonal.markdown::%markdown-tree-insert-block-command :list-item))

(ignore-errors
  (dolist (binding
           (list (cons 'com-markdown-tree-insert-heading
                       '((#\c :control) (#\h :control)))
                 (cons 'com-markdown-tree-insert-code-block
                       '((#\c :control) (#\e :control)))
                 (cons 'com-markdown-tree-insert-quote
                       '((#\c :control) (#\q :control)))
                 (cons 'com-markdown-tree-insert-list-item
                       '((#\c :control) (#\l :control)))))
    (eikonal.clim.esa.command-table-manipulation:set-key
     (car binding)
     (find-symbol "DOCUMENT-EDITOR" :eikonal.editor.base)
     (cdr binding))))

;;; 树 session 里的表格结构命令（Stage 4.3 UI）
;;; ---------------------------------------------------------------------------
;;;
;;; `.md` 是树文档，缓冲区那套表格结构命令不可达；这里按光标所在单元格给
;;; document-editor 补五条命令（插/删行、插/删列、循环对齐）。每条都在事务里跑，
;;; 事务记在当前 session 名下（撤销可撤），改完把光标放回表格块起点。

(defun %markdown-tree-table-context (session)
  "从光标路径取 (values DOCUMENT TABLE-INDEX ROW COLUMN)；不在表格里给 NIL。"
  (let* ((document (eikonal.editor.api:session-document session))
         (caret (eikonal.editor.api:view-state-caret
                 (eikonal.editor.api:session-view-state session)))
         (path (eikonal.document:document-position-path caret)))
    (when (and (typep document 'markdown-tree-document)
               (>= (length path) 3))
      (let ((table (eikonal.document:document-node-at
                    document (aref path 0))))
        (when (and table
                   (eq (eikonal.document:node-kind table) :block)
                   (eq (eikonal.document:node-block-kind table) :table))
          (values document (aref path 0) (aref path 1) (aref path 2)))))))

(defun %markdown-tree-table-command (operation &key (row-delta 0) (column-delta 0))
  "统一的表格结构命令入口；OPERATION 见 ECASE。"
  (let ((session (eikonal.editor.api:current-document-session)))
    (multiple-value-bind (document table-index row column)
        (and session (%markdown-tree-table-context session))
      (if (null document)
          (eikonal.editor.api:display-message "光标不在 Markdown 表格里")
          (handler-case
              (progn
                (eikonal.document:with-document-transaction (document)
                  (let ((transaction
                          (eikonal.document:current-document-transaction document)))
                    (when (and transaction
                               (null (eikonal.document:document-transaction-owner
                                      transaction)))
                      (setf (eikonal.document:document-transaction-owner transaction)
                            session)))
                  (ecase operation
                    (:insert-row
                     (markdown-tree-insert-table-row
                      document table-index (+ row row-delta) nil))
                    (:delete-row
                     (markdown-tree-delete-table-row
                      document table-index (+ row row-delta)))
                    (:insert-column
                     (markdown-tree-insert-table-column
                      document table-index (+ column column-delta) nil))
                    (:delete-column
                     (markdown-tree-delete-table-column document table-index column))
                    (:cycle-align
                     (let* ((table (eikonal.document:document-node-at
                                    document table-index))
                            (aligns (or (getf (eikonal.document:node-attributes
                                               table)
                                              :aligns)
                                        '()))
                            (next (case (nth column aligns)
                                    (:left :center)
                                    (:center :right)
                                    (t :left))))
                       (markdown-tree-set-table-align
                        document table-index column next))))
                  (setf (eikonal.editor.api:view-state-caret
                         (eikonal.editor.api:session-view-state session))
                        (eikonal.document:make-document-position-path
                         (vector table-index) 0)))
                (eikonal.editor.api:refresh-current-pane))
            (error (condition)
              (eikonal.editor.api:display-message "~a" condition)))))))

(eikonal.editor.api:define-internal-command (com-markdown-tree-insert-row
                 :name "Insert table row after") ()
  (eikonal.markdown::%markdown-tree-table-command :insert-row :row-delta 1))

(eikonal.editor.api:define-internal-command (com-markdown-tree-delete-row
                 :name "Delete table row") ()
  (eikonal.markdown::%markdown-tree-table-command :delete-row :row-delta 0))

(eikonal.editor.api:define-internal-command (com-markdown-tree-insert-column
                 :name "Insert table column after") ()
  (eikonal.markdown::%markdown-tree-table-command :insert-column :column-delta 1))

(eikonal.editor.api:define-internal-command (com-markdown-tree-delete-column
                 :name "Delete table column") ()
  (eikonal.markdown::%markdown-tree-table-command :delete-column))

(eikonal.editor.api:define-internal-command (com-markdown-tree-cycle-align
                 :name "Cycle table column alignment") ()
  (eikonal.markdown::%markdown-tree-table-command :cycle-align))

(ignore-errors
  (dolist (binding
           (list (cons 'com-markdown-tree-insert-row
                       '((#\c :control) (#\i :control)))
                 (cons 'com-markdown-tree-delete-row
                       '((#\c :control) (#\k :control)))
                 (cons 'com-markdown-tree-insert-column
                       '((#\c :control) (#\j :control)))
                 (cons 'com-markdown-tree-delete-column
                       '((#\c :control) (#\m :control)))
                 (cons 'com-markdown-tree-cycle-align
                       '((#\c :control) (#\a :control)))))
    (eikonal.clim.esa.command-table-manipulation:set-key
     (car binding)
     (find-symbol "DOCUMENT-EDITOR" :eikonal.editor.base)
     (cdr binding))))

;;; 树 session 里的任务复选框：`.md` 现在是树文档，缓冲区的
;;; `markdown-toggle-task` 不在 document-editor 的命令表里，这里补一条。
(eikonal.editor.api:define-internal-command (com-markdown-tree-toggle-task
                 :name "Toggle Markdown task in tree") ()
  "切换光标所在任务列表项的复选框（只对树文档有效）。"
  (let* ((session (eikonal.editor.api:current-document-session))
         (document (and session (eikonal.editor.api:session-document session))))
    (cond
      ((null session)
       (eikonal.editor.api:display-message "当前窗口不是 document 编辑窗口"))
      ((not (typep document 'markdown-tree-document))
       (eikonal.editor.api:display-message "当前文档不是 Markdown 树文档"))
      (t
       (let* ((caret (eikonal.editor.api:view-state-caret
                      (eikonal.editor.api:session-view-state session)))
              (path (eikonal.document:document-position-path caret))
              (index (aref path 0)))
         (handler-case
             (progn
               (eikonal.document:with-document-transaction (document)
                 ;; 结构命令也要记在当前 session 名下，C-/ 才撤得动。
                 (let ((transaction
                         (eikonal.document:current-document-transaction document)))
                   (when (and transaction
                              (null (eikonal.document:document-transaction-owner
                                     transaction)))
                     (setf (eikonal.document:document-transaction-owner transaction)
                           session)))
                 (markdown-tree-toggle-task document index))
               (eikonal.editor.api:refresh-current-pane)
               (eikonal.editor.api:display-message "任务状态已切换"))
           (error (condition)
             (eikonal.editor.api:display-message "~a" condition))))))))

(ignore-errors
  (eikonal.clim.esa.command-table-manipulation:set-key
   'com-markdown-tree-toggle-task
   (find-symbol "DOCUMENT-EDITOR" :eikonal.editor.base)
   '((#\c :control) (#\t :control))))

(eikonal.editor.api:define-user-command (markdown-view-rendered
                                  :name "View Markdown rendered"
                                  :command-table markdown-table) ()
  "用户入口：在只读 document surface 里渲染当前 Markdown 缓冲区。"
  (com-markdown-view-rendered))
(eikonal.editor.api:define-user-command (markdown-preview :name "Preview Markdown"
                                                   :command-table markdown-table) ()
  "用户入口：在只读 document 窗口预览 Markdown。"
  (com-markdown-preview))

(eikonal.editor.api:define-user-command (markdown-format-buffer
                                  :name "Format Markdown buffer (canonical)"
                                  :command-table markdown-table) ()
  "规范输出当前 Markdown 缓冲区（G6f 的 M-x 批量入口）。"
  (com-markdown-normalize-buffer))

(eikonal.editor.api:define-user-command (normalize-markdown-buffer
                                  :name "Normalize Markdown buffer"
                                  :command-table markdown-table) ()
  "用户入口：规范化当前 Markdown 缓冲区。"
  (com-markdown-normalize-buffer))

(eikonal.editor.api:define-user-command (markdown-toggle-task-at-point :name "Toggle Markdown task"
                                                       :command-table markdown-table) ()
  "用户入口：切换当前行的任务复选框。"
  (com-markdown-toggle-task))

;;; ---------------------------------------------------------------------------
;;; 文件格式：`.md` 以树文档打开（UD1 Stage 4.4）
;;; ---------------------------------------------------------------------------
;;;
;;; 读出源文本、解析成树；保存走 `MARKDOWN-TREE-SERIALIZE`（未编辑逐字节回原文、
;;; 编辑只重写被碰到的行/块）。`.md` 从此是**可编辑树 session**：光标走 path、块内
;;; 打字/拆行/跨块删除都由 tree backend 处理，保存直接落盘。
;;;
;;; 缓冲区的 Markdown 命令（表格结构、任务复选框、C-c C-p 预览）仍只在 buffer
;;; session 里；document-editor 的键表由框架选，不冲突。

(defparameter *markdown-tree-format* nil
  "`.md` 的树文档格式对象（REGISTER-MARKDOWN-TREE-FORMAT 登记）。")

(defun markdown-tree-load (path)
  "读 PATH 的源文本并解析成树文档；BOM/CRLF 原样保留在 SOURCE 里。"
  (let ((text (uiop:read-file-string path :external-format :utf-8)))
    (make-markdown-tree-document text)))

(defun markdown-tree-serialize-for-mode (document)
  (if (markdown-tree-document-source-mode-p document)
      (markdown-tree-serialize document)
      (markdown-tree-serialize-canonical document)))

(defun markdown-tree-write (document stream)
  (write-string (markdown-tree-serialize-for-mode document) stream))

(defun markdown-tree-form (document)
  (markdown-tree-serialize-for-mode document))

(defun register-markdown-tree-format ()
  "把 `.md` / `.markdown` 登记成树文档格式（可编辑、canonical 写回）。"
  (setf *markdown-tree-format*
        (eikonal.editor.api:register-document-format
         "markdown-tree"
         :types '("md" "markdown")
         :mode 'markdown-document-mode
         :source-mode 'markdown-source-mode
         :document-mode 'markdown-document-mode
         :mode-function #'markdown-mode-for-document
         :source-text-function #'markdown-source-text-file-p
         :profile eikonal.markdown:*markdown-block-profile*
         :reader #'markdown-tree-load
         :writer #'markdown-tree-write
         :serializer #'markdown-tree-serialize-for-mode
         :form-function #'markdown-tree-form
         :suggested-extension "md"
         :description "Markdown 规范树文档（可编辑）")))

(defun unregister-markdown-tree-format ()
  (when *markdown-tree-format*
    (eikonal.editor.api:unregister-document-format '("md" "markdown"))
    (setf *markdown-tree-format* nil)))

(register-markdown-tree-format)

;;; ---------------------------------------------------------------------------
;;; 生命周期：撤掉加载时挂的 hook
;;; ---------------------------------------------------------------------------
;;;
;;; MARKDOWN-MODE-HOOK 是在文件加载阶段挂的，包退役时必须自己摘掉（清单的 :hooks +
;;; 加载前快照也会兜一层）。UD1 Stage 2.4 之后不再有 before-save-hook 写回：缓冲区
;;; 正文就是保存的内容，块只在程序化解析/重写时用。
(eikonal.editor.api:register-package-lifecycle
 "markdown"
 :teardown (lambda (descriptor)
             (declare (ignore descriptor))
             (ignore-errors (eikonal.editor.api:remove-hook 'markdown-mode-hook
                                                     #'markdown-mode-enter))
             (ignore-errors (unregister-markdown-tree-format))))
