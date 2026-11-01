;;; platform.lisp --- 平台的只读查询面
;;;
;;; C-h 的数据源（help-data）之上的一层组合：把「命令 / 模式 / 缓冲区 / 选区 /
;;; 节点 / 文档摘要」整理成 plist，供编辑器 UI、帮助与 agent 工具共用。
;;;
;;; 约定：
;;;   * 不写缓冲区、不开窗口、不弹提示；
;;;   * 能拿对象的函数（buffer/document）显式接收对象，便于无 frame 的审计；
;;;     只读当前上下文的包装（*-at-point / selection）才读 FRAME；
;;;   * 数据是 plist，渲染留给调用方（chat harness / help）。
;;;
;;; 见 eikonal.harness 的 docs/platform-introspection-plan.md（E1b）与
;;; docs/platform-contract.md。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun platform-position-pair (position)
  "DOCUMENT-POSITION → (INDEX OFFSET)；NIL → NIL。"
  (when position
    (list (eikonal.document:document-position-index position)
          (eikonal.document:document-position-offset position))))

(defun platform-range-pairs (range)
  "DOCUMENT-RANGE → ((START) (END))；NIL → NIL。"
  (when range
    (list (platform-position-pair (eikonal.document:document-range-start range))
          (platform-position-pair (eikonal.document:document-range-end range)))))

(defun platform-current-pane (frame)
  (and frame (ignore-errors (document-surface-pane-of-frame frame))))

(defun platform-current-session (frame)
  (let ((pane (platform-current-pane frame)))
    (and pane (ignore-errors (document-surface-session pane)))))

(defun platform-current-state (frame)
  (let ((session (platform-current-session frame)))
    (and session (ignore-errors (base:session-view-state session)))))

(defun platform-current-document (frame)
  (let ((session (platform-current-session frame)))
    (and session (ignore-errors (base:session-document session)))))

;;; ---------------------------------------------------------------------------
;;; 缓冲区
;;; ---------------------------------------------------------------------------

(defun platform-buffer-state (&optional buffer)
  "一块缓冲区的状态 plist：名字、路径、脏、格式、主/次模式。

不给 BUFFER 时用当前编辑区的缓冲区。"
  (let ((buffer (or buffer (ignore-errors (current-buffer)))))
    (when buffer
      (list :name (ignore-errors (utils:name buffer))
            :path (let ((path (ignore-errors (buf:filepath buffer))))
                    (and path (namestring path)))
            :modified (not (null (ignore-errors (base:buffer-modified-p buffer))))
            :format (ignore-errors (base:buffer-file-format buffer))
            :major-mode (let ((mode (ignore-errors (base:buffer-mode buffer))))
                          (and mode (ignore-errors (base:mode-name mode))))
            :minor-modes (mapcar (lambda (mode)
                                   (or (ignore-errors (base:mode-name mode)) mode))
                                 (ignore-errors (base:active-minor-modes buffer)))))))

(defun platform-modes ()
  "所有已注册的模式：名字、类、文档、命令表。"
  (mapcar (lambda (mode)
            (list :name (or (ignore-errors (base:mode-name mode))
                            (ignore-errors (class-name (class-of mode))))
                  :class (ignore-errors (class-name (class-of mode)))
                  :doc (ignore-errors (documentation (base:mode-name mode) 'function))
                  :command-table (ignore-errors (base:mode-command-table mode))))
          (ignore-errors (base:all-registered-modes))))

;;; ---------------------------------------------------------------------------
;;; 命令策略（E2 白名单）
;;; ---------------------------------------------------------------------------
;;;
;;; 默认 fail-closed：只有这里列出的命令能由 agent 调用；审批与撤销组也在这里。
;;; 与 docs/platform-contract.md §5 的白名单一一对应。

(defparameter *platform-command-policy*
  '(("undo" :safety :write :approval :never :undo-group nil)
    ("redo" :safety :write :approval :never :undo-group nil)
    ("comment-line" :safety :write :approval :never :undo-group t)
    ("uncomment-line" :safety :write :approval :never :undo-group t)
    ("toggle-read-only" :safety :write :approval :never :undo-group nil)
    ("set-mode" :safety :write :approval :never :undo-group nil)
    ("split-window" :safety :write :approval :never :undo-group nil)
    ("delete-window" :safety :write :approval :never :undo-group nil)
    ("delete-other-windows" :safety :write :approval :never :undo-group nil)
    ("toggle-main-document-surface" :safety :write :approval :never :undo-group nil)
    ("save-buffer" :safety :write :approval :never :undo-group nil
                   :conditional t :condition "缓冲区必须已有文件")
    ("revert-buffer" :safety :destructive :approval :ask :undo-group t
                     :conditional t :condition "缓冲区必须已有文件")
    ("chat-interrupt" :safety :write :approval :never :undo-group nil)
    ("new-chat" :safety :write :approval :never :undo-group nil))
  "首批白名单：命令名 → 安全级/审批/撤销组。未列出的命令一律不可调用。")

(defun platform-command-policy (symbol)
  "SYMBOL 的策略 plist；没有登记就是 fail-closed 的缺省。"
  (let* ((name (string-downcase (symbol-name symbol)))
         (entry (assoc name *platform-command-policy* :test #'string=)))
    (if entry
        (list :callable (if (getf (cdr entry) :conditional) :conditional :yes)
              :safety (getf (cdr entry) :safety :write)
              :approval (getf (cdr entry) :approval :never)
              :undo-group (getf (cdr entry) :undo-group)
              :condition (getf (cdr entry) :condition))
        (list :callable :no :safety :write :approval :ask :undo-group nil))))

;;; ---------------------------------------------------------------------------
;;; 选区与节点
;;; ---------------------------------------------------------------------------

(defun platform-selection (&optional frame)
  "当前 frame 的光标/选区/mark：全是 document position/range。"
  (let* ((state (platform-current-state frame))
         (caret (and state (ignore-errors (base:view-state-caret state))))
         (selection (and state (ignore-errors (base:view-state-selection state))))
         (mark (and state (ignore-errors (base:view-state-mark state)))))
    (list :buffer (let ((buffer (and frame (ignore-errors (editor-page-buffer frame)))))
                    (and buffer (ignore-errors (utils:name buffer))))
          :point (platform-position-pair caret)
          :selection (platform-range-pairs selection)
          :mark (platform-position-pair mark))))

(defun platform-node-details (node object offset)
  "NODE/OBJECT 的内省字段：先问节点，再问节点里的对象。

文档里现在装的是对象（公式是 FORMULA，外面包一层 INLINE-OBJECT），所以对象那一问
才是今天真正会命中的；先问节点是为将来把公式节点（FORMULA-NODE）直接放进文档留的口。
两者都没有时返回 NIL。"
  (or (and node
           (eikonal.document:document-object-details node :offset offset))
      (and object
           (eikonal.document:document-object-details object :offset offset))))

(defun platform-node-at (document index offset)
  "DOCUMENT 第 INDEX 个节点、偏移 OFFSET 处的节点摘要。

返回 plist：:index :offset :kind :object-kind :type :text，再并入节点/对象自己给的
DOCUMENT-OBJECT-DETAILS（例如公式的 :formula-path）。核心不认识具体扩展包。"
  (when (and document index)
    (let* ((node (ignore-errors (eikonal.document:document-node-at document index)))
           (object (and node (ignore-errors (eikonal.document:node-object node))))
           (text (cond ((null node) nil)
                       ((ignore-errors (eikonal.document:node-text node)))
                       (t (ignore-errors (eikonal.document:node-plain-text node))))))
      (when node
        (append
         (list :index index
               :offset offset
               :kind (ignore-errors (eikonal.document:node-kind node))
               :object-kind (and object
                                 (ignore-errors
                                   (eikonal.document:document-object-kind object)))
               :type (or (and object (type-of object))
                         (type-of node))
               :text (and text (subseq text 0 (min (length text) 200))))
         (platform-node-details node object offset))))))

(defun platform-node-at-point (&optional frame)
  "当前光标的节点摘要。"
  (let* ((state (platform-current-state frame))
         (caret (and state (ignore-errors (base:view-state-caret state))))
         (document (platform-current-document frame)))
    (when (and document caret)
      (platform-node-at document
                        (eikonal.document:document-position-index caret)
                        (eikonal.document:document-position-offset caret)))))

;;; ---------------------------------------------------------------------------
;;; 文档摘要
;;; ---------------------------------------------------------------------------

(defun platform-document-modified-p (document)
  "DOCUMENT 有没有未保存的改动。

BUFFER 用页面形式跟落盘那份比（`BUFFER-MODIFIED-P`）；tree document（`.eikon` /
`.eik`）走 `TREE-DOCUMENT-MODIFIED-P` 的落盘快照对比。帮助/聊天这类内存投影没有
「盘上那份」，一律 NIL。

以前这里只调 `BUFFER-MODIFIED-P`：它只接受 buffer，tree document 进来会报错，又被
`IGNORE-ERRORS` 吞成 NIL —— `editor-document` 工具于是对 `.eikon` 页面永远报「未保存
NIL」，哪怕刚改过。"
  (cond ((typep document 'base:standard-buffer)
         (not (null (ignore-errors (base:buffer-modified-p document)))))
        ((typep document 'base:tree-document)
         (not (null (ignore-errors (base:tree-document-modified-p document)))))
        (t nil)))

(defun platform-document-summary (document &key (full nil) (limit 200))
  "DOCUMENT 的摘要：节点数、按 kind 的计数、对象数、脏标记。

FULL 为真时附 :nodes（最多 LIMIT 个，每个只有 index/kind/type/text 前 80 字）。"
  (when document
    (let* ((count (or (ignore-errors (eikonal.document:document-node-count document)) 0))
           (counts (make-hash-table :test #'eq))
           (objects 0)
           (nodes '()))
      (dotimes (index count)
        (let* ((node (ignore-errors (eikonal.document:document-node-at document index)))
               (kind (and node (ignore-errors (eikonal.document:node-kind node))))
               (object (and node (ignore-errors (eikonal.document:node-object node)))))
          (when kind (incf (gethash kind counts 0)))
          (when object (incf objects))
          (when (and full (< (length nodes) limit))
            (push (list :index index
                        :kind kind
                        :type (or (and object (type-of object))
                                  (and node (type-of node)))
                        :text (let ((text (and node
                                               (or (ignore-errors
                                                     (eikonal.document:node-text node))
                                                   (ignore-errors
                                                     (eikonal.document:node-plain-text node))))))
                                (and text (subseq text 0 (min (length text) 80)))))
                  nodes))))
      (list :nodes count
            :objects objects
            :kinds (loop for kind being the hash-keys of counts using (hash-value n)
                         collect (cons kind n))
            :modified (platform-document-modified-p document)
            :full (not (null full))
            :truncated (and full (> count limit))
            :node-list (nreverse nodes)))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun platform-command-keys (symbol)
  "命令 SYMBOL 的按键串列表（没有绑定给 NIL）。"
  (mapcar (lambda (binding)
            (help-sequence-string (help-binding-sequence binding)))
          (ignore-errors (help-command-bindings symbol))))

(defun platform-command-plist (symbol &key (frame nil))
  "一条用户命令的数据：名字、显示名、按键、来源、文档、可见性。"
  (declare (ignore frame))
  (when (and symbol (fboundp symbol))
    (list :name (string-downcase (symbol-name symbol))
          :display (ignore-errors (help-command-display-name symbol))
          :keys (platform-command-keys symbol)
          :source (ignore-errors (command-source-string symbol))
          :line (ignore-errors (help-command-source-line symbol))
          :doc (ignore-errors (documentation symbol 'function))
          :visibility (ignore-errors (command-visibility symbol))
          :user-command-p (not (null (ignore-errors (user-command-p symbol))))
          :safety (getf (platform-command-policy symbol) :safety)
          :approval (getf (platform-command-policy symbol) :approval)
          :undo-group (getf (platform-command-policy symbol) :undo-group)
          :agent-callable (getf (platform-command-policy symbol) :callable)
          :condition (getf (platform-command-policy symbol) :condition))))

(defun platform-commands (&key filter)
  "全部用户命令的数据，按名字排序；FILTER 是名字/显示名的子串。"
  (let* ((symbols (ignore-errors (help-all-commands)))
         (rows
           (loop for symbol in symbols
                 when (and (ignore-errors (user-command-p symbol))
                           (ignore-errors (command-visible-p symbol)))
                   collect (platform-command-plist symbol))))
    (when (and filter (plusp (length filter)))
      (setf rows
            (remove-if-not (lambda (row)
                             (let ((needle (string-downcase filter)))
                               (or (search needle (or (getf row :name) "") :test #'char-equal)
                                   (search needle (or (getf row :display) "")
                                           :test #'char-equal))))
                           rows)))
    (sort rows #'string-lessp :key (lambda (row) (or (getf row :name) "")))))

(defun platform-command (name &key (frame nil))
  "按 M-x 名字/显示名/包限定名找一条用户命令；不是用户命令就给 NIL。"
  (let ((symbol (ignore-errors (help-find-symbol name :kind :function :frame frame))))
    (when (and symbol
               (ignore-errors (user-command-p symbol))
               (ignore-errors (command-visible-p symbol)))
      (platform-command-plist symbol))))

(defun platform-normalize-sequence (string)
  "键位串的规范形式：小写、去首尾空白、连续空白压成一个空格。"
  (when string
    (let* ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) string))
           (lower (string-downcase trimmed))
           (out (make-string-output-stream)))
      (loop for char across lower
            for previous = nil then char
            do (cond ((member char '(#\Space #\Tab) :test #'char=)
                      (unless (eq previous #\Space)
                        (write-char #\Space out)))
                     (t (write-char char out))))
      (string-trim '(#\Space) (get-output-stream-string out)))))

(defun platform-where-is (sequence &key (frame nil))
  "键位串 → 命令；找不到给 NIL。返回 (:sequence :command :display :source)。"
  (let ((wanted (platform-normalize-sequence sequence)))
    (when (and wanted (plusp (length wanted)))
      (block found
        (dolist (symbol (ignore-errors (help-all-commands)))
          (when (and (ignore-errors (user-command-p symbol))
                     (ignore-errors (command-visible-p symbol)))
            (dolist (key (platform-command-keys symbol))
              (when (string= wanted (platform-normalize-sequence key))
                (return-from found
                  (list :sequence (or key sequence)
                        :command (string-downcase (symbol-name symbol))
                        :display (ignore-errors (help-command-display-name symbol))
                        :source (ignore-errors (command-source-string symbol))))))))
        nil))))

;;; ---------------------------------------------------------------------------
;;; 命令调用（E2）
;;; ---------------------------------------------------------------------------

(defun platform-command-conditional-p (symbol frame)
  "SYMBOL 的条件是否满足（目前只有「缓冲区必须已有文件」）。"
  (let ((buffer (and frame (ignore-errors (editor-page-buffer frame)))))
    (and buffer (not (null (ignore-errors (buf:filepath buffer)))))))

(defun platform-convert-command-args (symbol strings)
  "把 STRINGS 按 SYMBOL 的必填参数表转换成 Lisp 值。"
  (let ((required (command-required-args symbol)))
    (unless (= (length strings) (length required))
      (error "COMMAND_ARGS_MISSING: ~a 需要 ~a 个参数，给了 ~a 个"
             (string-downcase (symbol-name symbol))
             (length required) (length strings)))
    (loop for arg in required
          for text in strings
          collect (let* ((name (first arg))
                         (ptype (second arg))
                         (options (cddr arg))
                         (type (eval ptype))
                         (default (and (member :default options)
                                       (eval (getf options :default)))))
                    (handler-case
                        (parse-command-argument type (princ-to-string text) default)
                      (error (condition)
                        (error "COMMAND_ARGS_UNSUPPORTED: ~a: ~a"
                               (string-downcase (symbol-name name)) condition)))))))

(defun platform-call-command (name args &key frame)
  "由 agent 调用一条白名单命令；ARGS 是字符串表。

走 M-x 同一条 `(execute-frame-command frame (cons command args))`；返回 plist。"
  (let* ((symbol (ignore-errors (help-find-symbol name :kind :function :frame frame))))
    (unless symbol
      (error "COMMAND_NOT_FOUND: 没有命令 ~s" name))
    (unless (ignore-errors (user-command-p symbol))
      (error "COMMAND_NOT_AGENT_CALLABLE: ~s 不是用户命令" name))
    (let ((policy (platform-command-policy symbol)))
      (unless (member (getf policy :callable) '(:yes :conditional))
        (error "COMMAND_NOT_AGENT_CALLABLE: ~a 不在 agent 白名单里"
               (string-downcase (symbol-name symbol))))
      (when (and (eq (getf policy :callable) :conditional)
                 (not (platform-command-conditional-p symbol frame)))
        (error "COMMAND_ARGS_UNSUPPORTED: ~a 需要已有文件的缓冲区"
               (string-downcase (symbol-name symbol))))
      (let ((values (platform-convert-command-args symbol args)))
        (editor-call-command-in-frame frame symbol values)
        (list :command (string-downcase (symbol-name symbol))
              :args values
              :undo-group (getf policy :undo-group))))))

;;; ---------------------------------------------------------------------------
;;; 产物：插件提供的平台工具
;;; ---------------------------------------------------------------------------
;;;
;;; core 只保留注册表和 dispatch；具体工具（例如 PDF 页 → PNG）由插件在加载时
;;; 注册。PROVIDER 是 plist，至少含 :RENDER；其余关键字由工具自己解释。
;;;
;;;   (register-platform-provider :pdf-page
;;;     :render (lambda (pdf page &key dpi root) ...)
;;;     :page-count (lambda (pdf) ...))

(defvar *platform-providers* (make-hash-table :test #'eq)
  "Platform tool name (keyword) -> provider plist.")

(defun register-platform-provider (name &rest provider)
  "Register NAME (a keyword) with PROVIDER (a plist); returns NAME.

The provider keys are tool-specific.  A tool that wants to replace another one
just registers the same NAME again; unregister on package teardown."
  (check-type name keyword)
  (setf (gethash name *platform-providers*) (copy-list provider))
  name)

(defun unregister-platform-provider (name)
  "Forget platform tool NAME; true when it was registered."
  (check-type name keyword)
  (let ((present (nth-value 1 (gethash name *platform-providers*))))
    (remhash name *platform-providers*)
    present))

(defun find-platform-provider (name)
  "The provider plist for NAME, or NIL."
  (check-type name keyword)
  (gethash name *platform-providers*))

(defun platform-page-root (frame)
  "工具路径的围栏根：主编辑区当前文件所在目录，没有文件就退回进程 cwd。

**不能给 NIL**：`eikonal.pdf` 的 provider 在 root 为 NIL 时整段跳过围栏（fail-open），
而聊天工具传的是任意路径。未保存缓冲区（新建/scratch）以前正好是 NIL，等于模型可以渲染
任意可读 PDF；退回 cwd 至少把范围收在启动目录（默认是工作区根）里。"
  (let* ((buffer (and frame (ignore-errors (editor-page-buffer frame))))
         (path (and buffer (ignore-errors (buf:filepath buffer)))))
    (or (and path (ignore-errors (uiop:pathname-directory-pathname path)))
        (ignore-errors (uiop:getcwd)))))

(defun platform-render-page (pdf page &key (dpi 96) root)
  "Render PAGE of PDF with the registered :PDF-PAGE provider.

The provider owns format-specific rendering and returns (:PATH :PAGE :DPI).
ROOT is the allowed project directory for tool calls; the provider uses it as a
path fence.  PAGE/DPI are validated here as a cheap backstop so a broken provider
cannot be handed nonsense.  Without a provider the error names the missing tool,
not a package."
  (unless (and (integerp page) (plusp page))
    (error "页号必须是正整数：~s" page))
  (unless (and (integerp dpi) (plusp dpi))
    (error "DPI 必须是正整数：~s" dpi))
  (let ((provider (find-platform-provider :pdf-page)))
    (unless provider
      (error "没有注册 :pdf-page 平台工具（需要加载 eikonal.pdf），无法渲染页面。"))
    (let ((render (getf provider :render)))
      (unless (functionp render)
        (error ":pdf-page provider 没有 :render 函数。"))
      (funcall render pdf page :dpi dpi :root root))))

;;; ---------------------------------------------------------------------------
;;; 统一入口（聊天桥只认这一个函数）
;;; ---------------------------------------------------------------------------

(defparameter +platform-frame-local-ops+
  '(:commands :command :where-is :modes :buffer :selection :node-at-point :document)
  "这些查询读的是 **frame/Cluffer 状态**，必须在 frame 线程上跑。

聊天桥在回合线程上调用；其余（`:page` / `:call-command` / 运行时写面）各有自己的
交接或耗时逻辑：`:call-command` 自己走 `editor-call-command-in-frame`，`:page` 的渲染
要跑子进程、不能占着 frame 线程，运行时查询不碰缓冲区。")

(defun platform-frame-local-op-p (op)
  "OP 是否必须在 frame 线程上执行（见 +PLATFORM-FRAME-LOCAL-OPS+）。"
  (member op +platform-frame-local-ops+ :test #'eq))

(defun platform-query (op args &optional frame)
  "平台查询的分派入口。OP 是关键字，ARGS 是 plist。

聊天层的 EDITOR-BRIDGE 只持有一个 QUERY 函数，新增查询不改桥的槽。帧局部查询由桥
（GUI 的 EDITOR-BRIDGE-FOR-FRAME）包进 EDITOR-CALL-ON-FRAME；这里只做分派。"
  (case op
    (:commands (platform-commands :filter (getf args :filter)))
    (:command (platform-command (getf args :name) :frame frame))
    (:where-is (platform-where-is (getf args :sequence) :frame frame))
    (:modes (platform-modes))
    (:buffer (platform-buffer-state (getf args :buffer)))
    (:selection (platform-selection frame))
    (:node-at-point (platform-node-at-point frame))
    (:document (let ((document (or (getf args :document)
                                   (platform-current-document frame))))
                 (platform-document-summary document
                                            :full (getf args :full)
                                            :limit (or (getf args :limit) 200))))
    (:page (platform-render-page (getf args :pdf) (or (getf args :page) 1)
                                 :dpi (or (getf args :dpi) 96)
                                 :root (platform-page-root frame)))
    (:call-command (platform-call-command (getf args :name)
                                          (getf args :args)
                                          :frame frame))
    (otherwise
     (case op
       ((:runtime-available :lisp-describe :lisp-arglist :lisp-callers
         :lisp-macroexpand :lisp-class :lisp-system)
        (platform-runtime-query op args))
       ((:lisp-compile :lisp-eval :lisp-load-system :lisp-load-file)
        (platform-write-query op args))
       ((:lisp-build :lisp-generation) (platform-self-query op args))
       (otherwise (error "未知的平台查询：~s" op))))))
