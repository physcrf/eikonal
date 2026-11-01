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

(defun platform-node-at (document index offset)
  "DOCUMENT 第 INDEX 个节点、偏移 OFFSET 处的节点摘要。

返回 plist：:index :offset :kind :type :text；节点是公式时（math 已加载）多一个
:formula-path。核心不依赖 math：只在包存在且函数可用时软取。"
  (when (and document index)
    (let* ((node (ignore-errors (eikonal.document:document-node-at document index)))
           (object (and node (ignore-errors (eikonal.document:node-object node))))
           (text (cond ((null node) nil)
                       ((ignore-errors (eikonal.document:node-text node)))
                       (t (ignore-errors (eikonal.document:node-plain-text node))))))
      (when node
        (list :index index
              :offset offset
              :kind (ignore-errors (eikonal.document:node-kind node))
              :type (or (and object (type-of object))
                        (type-of node))
              :text (and text (subseq text 0 (min (length text) 200)))
              :formula-path (platform-formula-path object offset))))))

(defun platform-formula-path (object offset)
  "OBJECT 是 math 的 formula-node 时，取 OFFSET 处的子式路径；否则 NIL。"
  (let* ((package (find-package :eikonal.math))
         (class-symbol (and package (find-symbol "FORMULA-NODE" package)))
         (class (and class-symbol (find-class class-symbol nil)))
         (path-symbol (and package (find-symbol "FORMULA-NODE-PATH-AT-OFFSET" package))))
    (when (and class path-symbol (typep object class) (fboundp path-symbol))
      (ignore-errors (funcall path-symbol object (or offset 0))))))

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
;;; 产物：PDF 页 → PNG
;;; ---------------------------------------------------------------------------

(defun platform-pdf-symbol (name)
  "在已加载的 PDF 包里找一个函数符号；没有给 NIL。"
  (let* ((package (find-package "PDF"))
         (symbol (and package (find-symbol name package))))
    (and symbol (fboundp symbol) symbol)))

(defun platform-page-root (frame)
  "主编辑区当前缓冲区所在目录；没有文件就给 NIL。"
  (let* ((buffer (and frame (ignore-errors (editor-page-buffer frame))))
         (path (and buffer (ignore-errors (buf:filepath buffer)))))
    (and path (ignore-errors (uiop:pathname-directory-pathname path)))))

(defun platform-render-page (pdf page &key (dpi 96) root)
  "把 PDF 的第 PAGE 页渲染成 PNG，返回 (:path :page :dpi)。

PDF 包（eikonal.pdf，包名 `PDF`）按需软取：核心不依赖它，没装就报错。
给了 ROOT（当前项目目录）时，PDF 必须在其下——这是工具路径的围栏；直接调用
（审计）不传 ROOT 就没有这层限制。"
  (let ((open (platform-pdf-symbol "PDF-OPEN-DOCUMENT"))
        (backend (platform-pdf-symbol "FIND-PDF-BACKEND"))
        (render (platform-pdf-symbol "PDF-RENDER-PAGE"))
        (page-count (platform-pdf-symbol "PDF-PAGE-COUNT")))
    (unless (and open backend render)
      (error "没有加载 PDF 包（eikonal.pdf），无法渲染页面。"))
    (unless (and (integerp page) (plusp page))
      (error "页号必须是正整数：~s" page))
    (unless (and (integerp dpi) (plusp dpi))
      (error "DPI 必须是正整数：~s" dpi))
    (when root
      (let ((truename (or (probe-file pdf)
                          (error "PDF 不存在：~a" pdf))))
        (unless (uiop:subpathp truename (uiop:ensure-directory-pathname root))
          (error "PDF 不在当前项目目录 ~a 下：~a" root pdf))))
    (let ((document (funcall open (funcall backend) pdf)))
      (when page-count
        (let ((count (funcall page-count document)))
          (unless (<= 1 page count)
            (error "页号 ~a 超出范围 1..~a" page count))))
      (list :path (namestring (funcall render document page :dpi dpi))
            :page page
            :dpi dpi))))

;;; ---------------------------------------------------------------------------
;;; 统一入口（聊天桥只认这一个函数）
;;; ---------------------------------------------------------------------------

(defun platform-query (op args &optional frame)
  "平台查询的分派入口。OP 是关键字，ARGS 是 plist。

聊天层的 EDITOR-BRIDGE 只持有一个 QUERY 函数，新增查询不改桥的槽。"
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
       ((:lisp-compile :lisp-eval :lisp-load-system)
        (platform-write-query op args))
       ((:lisp-build) (platform-self-query op args))
       (otherwise (error "未知的平台查询：~s" op))))))
