;;; 命令调用（E2）、platform provider 与 page/query 分派。
;;; 只读查询面见 PLATFORM.LISP。
(cl:in-package #:eikonal.editor.platform)

;;; ---------------------------------------------------------------------------
;;; 命令调用（E2）
;;; ---------------------------------------------------------------------------

(defparameter +paredit-ai-command-allowlist+
  '("save-buffer" "write-file" "undo" "redo" "revert-buffer")
  "AI 对 Lisp 缓冲区还能用 call-command 调的命令（PA1.1）。

只收**不把正文改成不平衡形式**的命令：保存、另存、撤销、重做，以及从盘上整份
重读的 revert-buffer（盘上那份是完整的，重读不会留下半截括号）。其余写命令在
`PLATFORM-CALL-COMMAND` 里执行前拒绝，AI 必须改用 `editor-act edit` 或
`lisp-source replace-form` / `write-file`，那条路才过 PAREDIT-MODE 的平衡闸门。
按符号名比较，避免把 `eikonal.editor.base` 的内部命令符号导进本包。")

(defun platform-lisp-buffer-p (document)
  "DOCUMENT 是不是 Lisp 主模式的缓冲区。"
  (and (typep document 'base:buffer)
       (eq (base:buffer-mode document) eikonal.lisp-mode:lisp-mode)))

(defun platform-paredit-command-allowed-p (command)
  "AI 能否在 Lisp 缓冲区上用 call-command 调 COMMAND。"
  (member (string-downcase (symbol-name command))
          +paredit-ai-command-allowlist+ :test #'string=))

(defun platform-buffer-has-file-p (frame)
  "默认前置条件：当前页面已经关联文件（缓冲区或 `.md` / `.eikon` 树文档）。"
  (let ((document (and frame (with-noted-errors () (platform-current-document frame)))))
    (and document
         (not (null (with-noted-errors () (base:document-pathname document)))))))

(defun platform-command-condition-satisfied-p (policy frame)
  "POLICY 的前置条件是否满足。

条件谓词来自命令元数据的 `:condition-predicate`（符号/函数，接收 FRAME）；
没有写时用默认的 `PLATFORM-BUFFER-HAS-FILE-P`。"
  (let ((predicate (getf policy :condition-predicate)))
    (not (null (if predicate
                   (funcall predicate frame)
                   (platform-buffer-has-file-p frame))))))

(defun platform-convert-command-args (symbol strings &key document frame)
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
                        (parse-command-argument type (princ-to-string text) default
                                                :document document :frame frame)
                      (error (condition)
                        (error "COMMAND_ARGS_UNSUPPORTED: ~a: ~a"
                               (string-downcase (symbol-name name)) condition)))))))

(defparameter *buffer-checkpoint-directory-name* "buffer-checkpoints/"
  "Where destructive editor commands put the pre-image of unsaved buffers (EA1).
Same state directory as the source checkpoints, but a separate namespace: a
buffer checkpoint is one sexp, not a turn generation.")

(defun %buffer-checkpoint-root ()
  (merge-pathnames *buffer-checkpoint-directory-name*
                   (eikonal.editor.base:editor-state-directory)))

(defun %document-checkpoint-data (document session command)
  (let* ((state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state))))
    (list :format 1
          :created (get-universal-time)
          :command (string-downcase (symbol-name command))
          :buffer (and (typep document 'base:buffer)
                       (with-noted-errors () (base:buffer-name document)))
          :path (and (typep document 'base:buffer)
                     (with-noted-errors () (buffer-file document)))
          :revision (with-noted-errors () (doc:document-revision document))
          :caret (and caret
                      (list (doc:document-position-index caret)
                            (doc:document-position-offset caret)))
          ;; The full text is the pre-image; it is never printed to the model,
          ;; only written 0600 under the state directory.
          :text (with-noted-errors () (doc:document-plain-text document)))))

(defun %checkpoint-unsaved-document (frame symbol)
  "Write the current buffer's pre-image before a destructive command (EA1).

Returns (VALUES ID PATH), or NIL when the buffer has nothing unsaved.  A failed
write signals CHECKPOINT_FAILED so the command is refused instead of running
with no way back.  Only buffers are checkpointed; tree documents are a later
slice (their text is not a single buffer string)."
  (let* ((session (platform-current-session frame))
         (document (and session (base:session-document session)))
         (unsaved-p (and (typep document 'base:buffer)
                         (with-noted-errors () (base:buffer-modified-p document)))))
    (when unsaved-p
      (let* ((root (%buffer-checkpoint-root))
             (id (format nil "~d-~d" (get-universal-time) (random 1000000)))
             (path (merge-pathnames (format nil "~a.sexp" id) root))
             (data (%document-checkpoint-data document session symbol)))
        (handler-case
            (progn
              (ensure-directories-exist path)
              (eikonal.file-io:call-with-atomic-output-file
               path
               (lambda (out)
                 (let ((*print-readably* t)
                       (*print-pretty* t))
                   (write data :stream out)
                   (terpri out)))
               :mode #o600))
          (error (condition)
            (error "CHECKPOINT_FAILED: 无法为 ~a 写缓冲区 checkpoint（~a）；命令没有执行。"
                   (string-downcase (symbol-name symbol)) condition)))
        (values id (namestring path))))))

(defun platform-call-command (name args &key frame recovery)
  "由 agent 调用一条命令；能否调用只看命令元数据（fail-closed）。

走 M-x 同一条 `(execute-frame-command frame (cons command args))`；返回 plist。

拒绝时（`:agent-callable` 不是 :yes/:conditional、内部命令、没声明、条件不满足）
在**执行前**报错，绝不「先跑再说」。"
  (let* ((symbol (with-noted-errors () (help-find-symbol name :kind :function :frame frame))))
    (unless symbol
      (error "COMMAND_NOT_FOUND: 没有命令 ~s" name))
    (unless (with-noted-errors () (user-command-p symbol))
      (error "COMMAND_NOT_AGENT_CALLABLE: ~s 不是用户命令" name))
    (let* ((document (platform-current-document frame))
           (lisp-buffer-p (platform-lisp-buffer-p document)))
      ;; PA1.1：Lisp 缓冲区只放行不改正文的命令。命令一执行再校验就晚了——
      ;; COM-DELETE 一类直接删 document 节点，未必留下能回滚的撤销条目。
      (when (and lisp-buffer-p
                 (not (platform-paredit-command-allowed-p symbol)))
        (editor-edit-fail
         "PAREDIT_COMMAND_BLOCKED"
         "~a 会改动 Lisp 缓冲区，call-command 被拒；请改用 editor-act edit / lisp-source replace-form / write-file（PAREDIT_UNBALANCED 会整批回滚）。"
         (string-downcase (symbol-name symbol))))
      (let ((policy (platform-command-policy symbol)))
        (unless (member (getf policy :callable) '(:yes :conditional))
          (error "COMMAND_NOT_AGENT_CALLABLE: ~a ~a"
                 (string-downcase (symbol-name symbol))
                 (if (getf policy :declared)
                     "声明为不可由 agent 调用（:agent-callable :no）"
                     "没有声明 :agent-callable（缺省 fail-closed）")))
        (when (and (eq (getf policy :callable) :conditional)
                   (not (platform-command-condition-satisfied-p policy frame)))
          (error "COMMAND_ARGS_UNSUPPORTED: ~a 不满足前置条件：~a"
                 (string-downcase (symbol-name symbol))
                 (or (getf policy :condition) "命令作者没有写明条件")))
        (let* ((checkpoint (and (getf policy :discards-unsaved)
                                (multiple-value-bind (id path)
                                    (%checkpoint-unsaved-document frame symbol)
                                  (and id (list :id id :path path)))))
               (values (platform-convert-command-args
                        symbol args
                        :frame frame
                        :document document))
               (outcome (editor-call-command-in-frame frame symbol values
                                                     :recovery recovery)))
          ;; 成功的调用继续给原来的 plist（多了 :status/:value，旧读者不受影响）；
          ;; 命令体失败给 COMMAND-FAILED，条件带着完整 outcome（:code/:recoveries）。
          (if (command-outcome-ok-p outcome)
              (list :status :ok
                    :command (string-downcase (symbol-name symbol))
                    :args values
                    :undo-group (getf policy :undo-group)
                    :checkpoint (getf checkpoint :id)
                    :checkpoint-path (getf checkpoint :path)
                    :value (command-outcome-value outcome))
              (error 'eikonal.editor.base:command-failed :outcome outcome)))))))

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
  (let* ((document (and frame (with-noted-errors () (platform-current-document frame))))
         (path (and document (with-noted-errors () (base:document-pathname document)))))
    (or (and path (with-noted-errors () (uiop:pathname-directory-pathname path)))
        (with-noted-errors () (uiop:getcwd)))))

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
  '(:commands :command :where-is :modes :buffer :selection :node-at-point :document
    :output-records :ui-state :scene
    :inspect :debug-report :lisp-state
    ;; SF1：outline 读 buffer 文本、REPLACE-FORM 改它（必要时先打开文件），都要在
    ;; buffer 所在线程跑。READ-FILE 先查已打开 buffer，也放这里。
    :lisp-source-outline :lisp-source-form :lisp-source-replace-form
    :lisp-source-write-file :read-file)
  "这些查询读的是 **frame/buffer 状态**，必须在 frame 线程上跑。

聊天桥在回合线程上调用；其余（`:page` / `:call-command` / 运行时写面）各有自己的
交接或耗时逻辑：`:call-command` 自己走 `editor-call-command-in-frame`，`:page` 的渲染
要跑子进程、不能占着 frame 线程，运行时查询不碰缓冲区。")

(defun platform-frame-local-op-p (op)
  "OP 是否必须在 frame 线程上执行（见 +PLATFORM-FRAME-LOCAL-OPS+）。"
  (member op +platform-frame-local-ops+ :test #'eq))

(defgeneric platform-agent-query (op args &optional frame)
  (:documentation "DL1 后续：镜像内 agent 的编译/内省查询。

EVAL-AGENT 定义方法；放在泛型里，PLATFORM-QUERY 编译时不需要 EVAL-AGENT 先加载。
FRAME 只给需要缓冲区/打开文件的 source 查询（SF1）；其余实现忽略它。"))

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
    ;; 2026-12-11：history 里的高亮记录（光标重影 = 两条 :CARET）。像素只能看到
    ;; 结果，这里给记录层的事实；PANE 省略时取当前焦点窗格，:all 给全部 surface。
    (:output-records (platform-output-records frame (getf args :pane)))
    ;; 2026-12-11：agent 的界面快照（焦点/各窗格 caret/滚动/输入框/浮层）。
    (:ui-state (platform-ui-state frame
                                  :pane (getf args :pane)
                                  :records (if (getf args :records) t nil)
                                  :trace (or (getf args :trace) 20)))
    ;; 2026-12-11：把「验的是哪个 image、哪个窗口、哪个 composer」合成一次查询。
    ;; 冷启动和热装载会给出不同的 :image / :composer，先看这个再判断 UI。
    (:scene (platform-scene frame))
    ;; 2026-12-11：最后落笔者。哪个线程、哪个入口（refresh/局域重画/expose）
    ;; 画了哪块矩形；配合 :scene 的 :frame 几何判断「谁擦掉了圆角」。
    (:paint-trace (platform-paint-trace frame
                                        :limit (or (getf args :limit) 50)))
    ;; 输入仿真**不是** frame-local：它要推送 SDL 事件、等队列，再经
    ;; EDITOR-CALL-ON-FRAME 读状态；在本线程编排，绝不在这里绘制。
    (:input-simulate (platform-input frame
                                     :keys (getf args :keys)
                                     :text (getf args :text)
                                     :click (getf args :click)
                                     :wheel (getf args :wheel)
                                     :pane (getf args :pane)
                                     :steps (getf args :steps)
                                     :settle-ms (or (getf args :settle-ms) 40)
                                     :timeout-ms (or (getf args :timeout-ms) 2000)
                                     :dry-run (getf args :dry-run)
                                     :restore (getf args :restore)))
    (:eval-log (list :path (namestring (eval-log-path))
                     :entries (eval-log-entries
                               :limit (or (getf args :limit) 20))))
    (:inspect (platform-inspect :target (getf args :target)
                                :buffer (getf args :buffer)
                                :index (getf args :index)
                                :limit (getf args :limit)
                                :frame frame))
    ;; LD1.1：失败现场合并视图（文本给人，plist 给 agent）。
    (:debug-report (eikonal.editor.platform:platform-debug-report frame))
    ;; AS1: per-conversation eval session.  The harness supplies :SESSION-ID
    ;; ("chat:<id>"); direct callers share "default".
    (:lisp-session
     (eval-session-plist (getf args :session-id)))
    (:lisp-transcript
     (eval-session-transcript-summary (getf args :session-id)
                                      :limit (or (getf args :limit) 20)
                                      :offset (or (getf args :offset) 0)))
    (:lisp-session-reset
     (eval-session-reset (getf args :session-id)))
    ;; SP1: explicit replay.  The gate/symbol check live in EVAL-SESSION-REPLAY;
    ;; approval is decided by the harness tool (it is a live write).
    (:lisp-session-replay
     (eval-session-replay (getf args :session-id)
                          :limit (or (getf args :limit) 20)
                          :since (getf args :since)
                          :dry-run (getf args :dry-run)
                          :continue-on-error (getf args :continue-on-error)
                          :approval (or (getf args :approval) :ask)))
    (:page (platform-render-page (getf args :pdf) (or (getf args :page) 1)
                                 :dpi (or (getf args :dpi) 96)
                                 :root (platform-page-root frame)))
    (:run-audit (run-audit (getf args :name)
                           :timeout (or (getf args :timeout) 180)))
    (:run-test (run-test (getf args :system)
                         :suite (getf args :suite)
                         :package (getf args :package)
                         :timeout (or (getf args :timeout) 120)))
    (:eval-child (platform-eval-child (getf args :form)
                                      :profile (getf args :profile)
                                      :package (getf args :package)
                                      :timeout (or (getf args :timeout) 60)
                                      :restart (getf args :restart)
                                      :replay-session (getf args :replay-session)
                                      :replay-limit (getf args :replay-limit)
                                      :replay-stop-on-error
                                      (getf args :replay-stop-on-error)
                                      :session-id (getf args :session-id)))
    (:image-status (eikonal.editor.platform:image-status))
    (:call-command (platform-call-command (getf args :name)
                                          (getf args :args)
                                          :frame frame
                                          :recovery (getf args :recovery)))
    (otherwise
     (case op
       ((:runtime-available :lisp-describe :lisp-arglist :lisp-callers
         :lisp-macroexpand :lisp-class :lisp-slots :lisp-methods
         :lisp-who-references :lisp-who-binds :lisp-who-sets :lisp-state
         :lisp-system :project)
        (platform-runtime-query op args frame))
       ((:eval :eval-batch :lisp-compile :lisp-eval :lisp-load-system :lisp-load-file)
        (platform-write-query op args))
       ((:lisp-build :lisp-generation :lisp-checkpoint :lisp-stale)
        (platform-self-query op args))
       ((:lisp-compile-file :lisp-compile-load :lisp-apropos :lisp-find-definition
         :lisp-disassemble :lisp-source-outline :lisp-source-form
         :lisp-source-replace-form :lisp-source-write-file :screenshot
         :read-file :run-test-image)
        (platform-agent-query op args frame))
       (otherwise (error "未知的平台查询：~s" op))))))
