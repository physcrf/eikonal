;;; 自 HARNESS.LISP 拆出：平台查询的 op → 文本渲染。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 平台查询 → 文本
;;; ---------------------------------------------------------------------------
;;;
;;; 桥梁只提供一个 QUERY 函数（见 CHAT:EDITOR-QUERY）；这里把 op 映射成工具，
;;; 每个工具自己把 plist 渲染成一行/一段文本。查询本身不写缓冲区。

(defun %platform-arg-value (args key)
  "JSON 参数 KEY 的值与是否出现。"
  (multiple-value-bind (value present)
      (eikonal.harness.util.json:json-object-field args key)
    (values (if present value nil) present)))

(defparameter +editor-session-ops+
  '(:lisp-eval :eval-batch :eval-child :lisp-session :lisp-transcript
    :lisp-session-reset :lisp-session-replay)
  "Ops whose result belongs to one conversation's eval session.

Only these get the extra :SESSION-ID argument; everything else keeps the same
query shape (the eval layer, not the harness, owns the session key).")

(defun %platform-query-without-bridge (op args)
  "Run OP on the in-image platform when no editor bridge is installed.

The image tools (lisp-eval / lisp-load / lisp-inspect / stale / run-test) do not
need a window; only the buffer tools do.  Chat:editor-query refuses without a
bridge, so a headless deployment would register those tools and then fail every
call.  This path calls PLATFORM-QUERY directly with NIL FRAME: frame-local ops
still answer the honest NO_FRAME error, the rest work.

It is a symbol lookup, not a compile-time reference: EIKONAL.CHAT.HARNESS also
loads in a bare harness image that has no editor at all (and no platform)."
  (let* ((package (or (find-package "EIKONAL.EDITOR.PLATFORM")
                      (find-package "EIKONAL.EDITOR.BASE")))
         (symbol (and package (find-symbol "PLATFORM-QUERY" package))))
    (unless (and symbol (fboundp symbol))
      (error "当前 image 没有平台查询（eikonal.editor.platform 未加载）。"))
    (funcall symbol op args nil)))

(defun %platform-query (op args exec)
  (let ((args (if (member op +editor-session-ops+ :test #'eq)
                  (append args (list :session-id (%editor-session-key exec)))
                  args)))
    (if (chat:editor-bridge-active-p)
        (chat:editor-query op args (%editor-session exec))
        (%platform-query-without-bridge op args))))

(defun %platform-command-line (row)
  (format nil "~a~@[  ~a~]~@[  [~{~a~^, ~}]~]~@[  (~a~@[:~a~])~]"
          (or (getf row :name) "?")
          (getf row :display)
          (getf row :keys)
          (let ((source (getf row :source)))
            ; swallow-ok: 平台命令行的 source path 探测是可选元数据
            (and source (ignore-errors (file-namestring source))))
          (getf row :line)))

(defun %platform-command-text (row)
  (if (null row)
      "没有这条用户命令。"
      (with-output-to-string (out)
        (format out "~a~@[ — ~a~]~%"
                (getf row :name) (getf row :display))
        (format out "  按键：~{~a~^, ~}~%" (or (getf row :keys) '("（无绑定）")))
        (format out "  来源：~a~@[:~a~]~%"
                (or (getf row :source) "（未知）") (getf row :line))
        (format out "  可见性：~a~%" (getf row :visibility))
        (when (getf row :doc)
          (format out "  文档：~a~%" (getf row :doc))))))

(defun %platform-modes-text (rows)
  (if (null rows)
      "没有已注册的模式。"
      (with-output-to-string (out)
        (dolist (row rows)
          (format out "~a~@[ — ~a~]~%"
                  (getf row :name)
                  (let ((doc (getf row :doc)))
                    (and doc (subseq doc 0 (min (length doc) 100)))))))))

(defun %platform-buffer-text (row)
  (if (null row)
      "没有当前缓冲区。"
      (format nil "~a~@[  (~a)~]~:[~;  [未保存]~]~%  模式：~a~@[ + ~{~a~^, ~}~]~@[~%  格式：~a~]~@[~%  paredit：~a~]"
              (or (getf row :name) "?")
              (getf row :path)
              (getf row :modified)
              (or (getf row :major-mode) "（无）")
              (getf row :minor-modes)
              (getf row :format)
              (let ((paredit (getf row :paredit)))
                (when paredit
                  (format nil "~:[未启用~;启用~]~@[；上次报告：~a~]"
                          (getf paredit :active)
                          (getf (getf paredit :last-report) :message)))))))

(defun %platform-selection-text (row)
  (if (null row)
      "没有可用的编辑上下文。"
      (format nil "缓冲区：~a~%光标：(~a, ~a)~@[~%选区：~s~]~@[~%mark：~a~]"
              (or (getf row :buffer) "?")
              (or (first (getf row :point)) "?")
              (or (second (getf row :point)) "?")
              (getf row :selection)
              (getf row :mark))))

(defun %platform-node-text (row)
  (if (null row)
      "光标不在任何节点上（或没有 surface 会话）。"
      (format nil "节点 #~a  offset ~a~%  kind：~a~%  type：~a~@[~%  文本：~a~]~@[~%  公式路径：~s~]"
              (getf row :index) (getf row :offset)
              (getf row :kind) (getf row :type)
              (getf row :text) (getf row :formula-path))))

(defun %platform-document-text (row)
  (if (null row)
      "没有可摘要的文档。"
      (with-output-to-string (out)
        (format out "节点 ~a，对象 ~a~@[，已截断~]~%"
                (getf row :nodes) (getf row :objects) (getf row :truncated))
        (format out "按 kind：~{~a~^, ~}~%"
                (mapcar (lambda (pair) (format nil "~a=~a" (car pair) (cdr pair)))
                        (getf row :kinds)))
        (format out "未保存：~a~%" (getf row :modified))
        (when (getf row :full)
          (dolist (node (getf row :node-list))
            (format out "  #~a ~a~@[ (~a)~]~@[ — ~a~]~%"
                    (getf node :index) (getf node :kind) (getf node :type)
                    (getf node :text)))))))

(defun %editor-tool-name-p (tool)
  "TOOL 是编辑器工具族的名字吗（`editor' / `editor-act' / `editor-present' / `editor-*'）。

编辑器工具跑在编辑器自己的命令面上：改 buffer 有 revision / READ-ONLY 挡着，跑命令
按命令元数据判（见 %EDITOR-COMMAND-GATE）。它们不碰沙箱，也不该逐次问 —— 用户
2026-12-10：「editor 也免审批」。"
  (and (stringp tool)
       (or (member tool '("editor" "editor-act" "editor-present") :test #'string=)
           (and (> (length tool) 7)
                (string= tool "editor-" :end2 7)))))

(defparameter +read-only-live-tools+
  '("lisp-inspect"
    ;; lisp-inspect 的 op 覆盖的旧窄工具（多数已合并，保留兼容名）。
    "lisp-arglist" "lisp-callers" "lisp-macroexpand" "lisp-class"
    "lisp-who-binds" "lisp-who-sets" "lisp-generation" "eval-log"
    "lisp-disassemble"
    ;; 独立注册的只读镜像工具。
    "lisp-project" "lisp-system" "lisp-stale")
  "只读的 live-image 工具：读定义/状态/历史，不跑代码、不改 image。

它们和编辑器工具族同一个口径：边界是「只读」，不是沙箱。`lisp-inspect` 的
describe/apropos/…/checkpoint/source-form 全部只读；`lisp-project` / `lisp-system` /
`lisp-stale` 也只是查询。`lisp-build` 不在其中：它写编译产物。`run-test` / `run-audit`
也不在这里（它们不是只读），另有免审批口径，见 +NO-APPROVAL-AGENT-TOOLS+。")

(defparameter +no-approval-agent-tools+
  '("run-test" "run-audit" "lisp-build" "run-probe" "repair-verify" "bug")
  "正常部署里不需要逐次审批的 agent 工具。

五者都是例行验证/构建步骤，都**不是只读工具**：
  * `run-test` 跑测试套件；child 起子进程，image 模式还会把 `eikonal.test` 装进
    live image；
  * `run-audit` 在 child SBCL 里跑 `dev/checks/check-<name>.lisp`；
  * `run-probe` 在 child SBCL 里跑 `dev/probes/<name>.lisp`（离屏，用于红前/绿后证据）；
  * `lisp-build` 在一次性 SBCL 里 `asdf:compile-system`（只接 eikonal* 系统），
    只写 `_eikonal-fasl`，从不装进 live image；
  * `repair-verify` 把上面几项串成一次验收（HEAD 探针 + 父提交探针 + image 回归），
    自己不写源码/证据。

`bug`（BL1.2）是第六个，性质不同但要显式表态：它写的是**票文件**（
`<状态目录>/bugs/<id>.sexp`）和 CLOSE 时的 ledger 骨架（`documentation/tasks/bugs/`），
不碰源码、不碰 image、不起子进程。逐次问只是噪音：开票/推进状态本来就是这条
自开发环路的例行记账。

这是按用户要求给的显式例外，不是把它们归到只读类里（2026-12-10 依次：
「run-test 需要审批」「run-audit 为什么也需要审批」「lisp-build 也需要审批了」）。

免掉的只是「逐次问」：`run-test` image 模式自己的运行时写闸仍然生效
（`PLATFORM-RUN-TEST-IMAGE` → `PLATFORM-LISP-WRITE-ENABLED-P`，闸关着时直接拒绝），
审批免不免都不改变那道闸。guarded 部署仍然问（见 %EDITOR-COMMAND-GATE）。")

(defun %read-only-live-tool-p (tool)
  "TOOL 是只读 live-image 工具吗（不需要逐次审批）。"
  (and (stringp tool)
       (member tool +read-only-live-tools+ :test #'string=)
       t))

;;; ---------------------------------------------------------------------------
;;; S3: REPAIR 的 bash 巡检门（2026-12-11）
;;; ---------------------------------------------------------------------------
;;;
;;; S5 对照里 eikonal 103 次调用/100 步仍没修好，DSH 77 次/62 步修好；前 60 次调用
;;; 大量是 bash 的 `cat`/`sed`/`grep`/`ls` 巡检，而 eikonal 明明有 read/grep/editor。
;;; 这不是「拒绝 bash」：git、make、sbcl 探针/构建、进程控制仍要放行。只把**第一段
;;; 就是只读巡检命令**的命令拒掉，并告诉模型换 owner。
;;;
;;; 有意不做严：`bash -lc "cat …"` 这种包一层仍可绕过；这是路由提醒，不是沙箱。
;;; 多命令按 `;`/`&&`/`||`/换行切开逐段看；管道不切（`sbcl … | grep @@@` 的生产者
;;; 是 sbcl，是合法的）。

(defparameter +repair-bash-inspection-commands+
  '("cat" "ls" "sed" "head" "tail" "grep" "egrep" "fgrep" "rg" "ag"
    "find" "awk" "cut" "sort" "uniq" "wc" "file" "stat" "tree"
    "less" "more" "most" "nl" "od" "xxd" "strings" "diff" "cmp"
    "du" "df" "pwd" "which" "whereis" "readlink" "realpath" "basename" "dirname")
  "REPAIR 模式下，bash 第一段是这些只读巡检命令时拒绝，提示用 read/grep/editor。")

(defun %repair-command-first-word (segment)
  "一个 shell 段的实际命令词（跳过 VAR=…、env/timeout/nice/nohup 及其参数）。"
  (let ((tokens (remove "" (uiop:split-string segment
                                              :separator '(#\Space #\Tab #\Newline))
                        :test #'string=)))
    (loop while (and tokens
                     (or (find #\= (first tokens))
                         (member (string-downcase (first tokens))
                                 '("env" "timeout" "nice" "nohup") :test #'string=)))
          do (pop tokens)
             (when (and tokens (every #'digit-char-p (first tokens)))
               (pop tokens)))
    (values (and tokens (string-downcase (first tokens))) tokens)))

(defun %repair-bash-command-allowed-p (command)
  "COMMAND 在 REPAIR 模式下允许吗？返回 (VALUES ALLOWED REASON)。"
  (cond
    ((or (null command) (zerop (length command)))
     (values t nil))
    (t
     (let ((segments (uiop:split-string command :separator '(#\; #\Newline))))
       (setf segments
             (loop for segment in segments
                   append (uiop:split-string segment :separator '(#\&))))
       (dolist (segment segments)
         (let ((word (%repair-command-first-word segment)))
           (when (and word (member word +repair-bash-inspection-commands+
                                   :test #'string=))
             (return-from %repair-bash-command-allowed-p
               (values nil
                       (format nil "REPAIR_BASH_INSPECTION: `~a' is a read-only inspection command; use read/grep/editor (or lisp-inspect) instead. bash is for git, make, sbcl probes/builds and process control." word))))))
       (values t nil)))))

(defun repair-bash-gate-enabled-p ()
  "S3 的 bash 巡检门是否启用（默认关）。

S5/S3 对照实测：开门后 eikonal 从 103 calls/131k 变成 60 calls/314k，仍未修好——
read 全文比 bash 截断更贵。默认关，保留 opt-in 让后续实验能复现，不作为产品默认。"
  (let ((value (uiop:getenv "EIKONAL_REPAIR_BASH_GATE")))
    (and value
         (plusp (length value))
         (not (member (string-downcase value) '("0" "no" "false" "off") :test #'string=)))))

(defun %repair-bash-gate (exec next)
  "tools/pre-execute listener: 在 :repair 下拦掉只读巡检类的 bash。

其它模式、其它工具、非 bash 一律交给 NEXT。命令读不到时也放行：门是路由提醒，
不该因为参数形状变化把正常调用卡死。"
  (let* ((tool (or (eikonal.harness.api.values:execution-name exec) ""))
         (agent (eikonal.harness.api.values:execution-agent exec))
         (record (and agent
                      (bt:with-lock-held (*agent-action-spaces-lock*)
                        (gethash agent *agent-action-spaces*)))))
    (if (and (eq (getf record :mode) :repair) (string= tool "bash"))
        (let* ((arguments (eikonal.harness.api.values:execution-arguments exec))
               (command (nth-value 0
                                   (eikonal.harness.util.json:json-object-field
                                    arguments "command"))))
          (multiple-value-bind (allowed reason)
              (%repair-bash-command-allowed-p command)
            (if allowed
                (funcall next)
                (list :kind :deny :reason reason))))
        (funcall next))))

;;; ---------------------------------------------------------------------------
;;; S8: REPAIR 的源码读取窗口门（2026-12-12）
;;; ---------------------------------------------------------------------------
;;;
;;; 最终 EM3 对照里 eikonal 28 次 read 共 ~143k 字符，其中一次 400 行（26k 字符）、
;;; 一次整文件（16k）；DSH 只有 12 次 read，多数用截断的 bash 切片。token 差主要
;;; 来自整文件读。S8 只限制 :repair 下的 **源码文件（.lisp/.asd）**：必须给
;;; offset+limit 且 limit ≤ 200；没有窗口就拒绝并提示先 source-outline。非源码文件
;;; （日志/页面/图片）不受影响。

(defparameter +repair-read-window-limit+ 200
  "REPAIR 下读源码允许的最大行窗口。")

(defun repair-read-gate-enabled-p ()
  (let ((value (uiop:getenv "EIKONAL_REPAIR_READ_GATE")))
    (and value
         (plusp (length value))
         (not (member (string-downcase value) '("0" "no" "false" "off") :test #'string=)))))

(defun %repair-source-file-p (path)
  (and path
       (member (string-downcase (or (pathname-type (pathname path)) ""))
               '("lisp" "asd" "lsp") :test #'string=)))

(defun %repair-read-request-allowed-p (path offset-p offset limit-p limit)
  "源码文件必须带 offset+limit 且 limit ≤ +REPAIR-READ-WINDOW-LIMIT+。"
  (declare (ignore offset))
  (if (not (%repair-source-file-p path))
      (values t nil)
      (cond
        ((not (and offset-p limit-p))
         (values nil
                 (format nil "REPAIR_READ_WINDOW: read ~a in a bounded window: pass offset and limit (limit <= ~d), or use lisp-inspect {op:\"source-outline\"} first. A whole source file is too expensive here."
                         path +repair-read-window-limit+)))
        ((or (not (integerp limit)) (> limit +repair-read-window-limit+))
         (values nil
                 (format nil "REPAIR_READ_WINDOW: limit ~s is too large for ~a; use limit <= ~d (and offset), or source-outline."
                         limit path +repair-read-window-limit+)))
        (t (values t nil)))))

(defun %repair-read-gate (exec next)
  "tools/pre-execute listener: 在 :repair 下限制源码整文件读取。"
  (let* ((tool (or (eikonal.harness.api.values:execution-name exec) ""))
         (agent (eikonal.harness.api.values:execution-agent exec))
         (mode (agent-action-space-mode agent)))
    (if (and (eq mode :repair) (string= tool "read"))
        (let* ((arguments (eikonal.harness.api.values:execution-arguments exec))
               (path (nth-value 0 (eikonal.harness.util.json:json-object-field
                                   arguments "file_path"))))
          (multiple-value-bind (offset offset-p)
              (eikonal.harness.util.json:json-object-field arguments "offset")
            (multiple-value-bind (limit limit-p)
                (eikonal.harness.util.json:json-object-field arguments "limit")
              (multiple-value-bind (allowed reason)
                  (%repair-read-request-allowed-p path offset-p offset limit-p limit)
                (if allowed
                    (funcall next)
                    (list :kind :deny :reason reason))))))
        (funcall next))))

;;; ---------------------------------------------------------------------------
;;; SE1: boundary / capability gate (tool level)
;;; ---------------------------------------------------------------------------

(defun %selfmod-argument-path (arguments key)
  (multiple-value-bind (value present)
      (eikonal.harness.util.json:json-object-field arguments key)
    (and present (stringp value) (plusp (length value)) value)))

(defun %selfmod-protected-arg-p (arguments)
  "The first protected path named by one of the file arguments, or NIL."
  (loop for key in '("file_path" "path" "file" "target")
        for value = (%selfmod-argument-path arguments key)
        when (and value
                  ;; A protected-path recognition failure must fail closed:
                  ;; this gate cannot prove the path is safe, so let the
                  ;; condition reach the pre-execute boundary.
                  (eikonal.selfmod:selfmod-protected-path-p value))
          return value))

(defun %selfmod-command-protected-tokens (command)
  "Protected paths appearing as shell tokens in COMMAND (best effort)."
  (when (and (stringp command) (plusp (length command)))
    (loop for token in (uiop:split-string command
                                          :separator '(#\Space #\Tab #\Newline))
          for cleaned = (string-trim "'\"()" token)
          when (and (plusp (length cleaned))
                    (let ((parsed (handler-case
                                      (uiop:parse-native-namestring cleaned)
                                    (error () nil))))
                      ;; Unparseable tokens are treated as candidates too:
                      ;; failing to classify must not turn a protected command
                      ;; into an ordinary one.
                      (or (find #\/ cleaned)
                          (null parsed)
                          (member (string-downcase (or (pathname-type parsed) ""))
                                  '("lisp" "asd" "sh") :test #'string=))))
            when (eikonal.selfmod:selfmod-protected-path-p cleaned)
              return cleaned)))

(defun %selfmod-boundary-gate (exec next)
  "tools/pre-execute listener: refuse protected writes and unapproved tools.

This is the tool-level first line (SE1.1).  It does not replace the OS/TCB
boundary: an agent can still call LISP-EVAL to run arbitrary code, which is why
the same check is repeated at the load/compile/save entry points and the external
supervisor remains the target shape.
"
  (let* ((tool (or (eikonal.harness.api.values:execution-name exec) ""))
         (arguments (eikonal.harness.api.values:execution-arguments exec))
         (path (and (member (string-downcase tool) '("write" "edit" "create" "move" "copy")
                               :test #'string=)
                    (%selfmod-protected-arg-p arguments)))
         (command (multiple-value-bind (value present)
                      (eikonal.harness.util.json:json-object-field
                       arguments "command")
                    (and present (stringp value) value)))
         (protected-token
           (and (member (string-downcase tool) '("bash" "shell") :test #'string=)
                (%selfmod-command-protected-tokens command)))
         (declared-tools (eikonal.selfmod:selfmod-agent-tool-names)))
    (cond
      (path
       (eikonal.selfmod:selfmod-record-audit
        (list :kind :boundary-denial :initiator :agent :operation :tool-write
              :target path :entry :tool-gate :outcome :denied
              :tool tool))
       (list :kind :deny
             :reason (format nil "SELFMOD_BOUNDARY: ~a 是受保护的边界/TCB 文件；只能由 owner 在镜像外修改。" path)))
      (protected-token
       (eikonal.selfmod:selfmod-record-audit
        (list :kind :boundary-denial :initiator :agent :operation :shell
              :target protected-token :entry :tool-gate :outcome :denied
              :tool tool))
       (list :kind :deny
             :reason (format nil "SELFMOD_BOUNDARY: shell 命令提到受保护路径 ~a；边界/TCB 只能由 owner 在镜像外修改。" protected-token)))
      ((and (member tool declared-tools :test #'string-equal)
            (not (eikonal.selfmod:selfmod-agent-tool-authorized-p tool)))
       (eikonal.selfmod:selfmod-record-audit
        (list :kind :capability-denial :initiator :agent :operation :tool-call
              :target tool :entry :approval :outcome :denied
              :reason "owner approval missing"))
       (list :kind :deny
             :reason (format nil "CAPABILITY_UNAPPROVED: ~a 是新声明的 agent 工具，owner 尚未批准。" tool)))
      (t (funcall next)))))

(defun %editor-command-gate (exec next)
  "tools/pre-execute listener: ask before destructive editor/runtime actions.

编辑器工具族（`editor' / `editor-act' / `editor-present' / `editor-*'，含
`call-command' 与 `revert-buffer' 这类命令）整族放行，不逐次审批（2026-12-11 用户
「全免了吧」），不再读命令元数据。只读镜像工具（`lisp-inspect'、`lisp-project'、
`lisp-system'、`lisp-stale' 等，见 +READ-ONLY-LIVE-TOOLS+）也放行 —— 它们只读
定义/状态/历史，不跑代码、不改 image。例行测试/审计/构建工具（`run-test' /
`run-audit' / `lisp-build' / `run-probe' / `repair-verify' / `bug'`，见
+NO-APPROVAL-AGENT-TOOLS+）也放行：它们不是只读，但都是固定验证/构建步骤，逐次问
只是噪音；部署闸在工具内部，不靠审批。
trusted 部署下 live 写整族由 *auto-allow-live-eval-p* 直接放行并授会话 grant；
guarded 部署下 `lisp-eval` 路由到 child、`eval-batch` 被拒，live load/source 逐次问。
部署闸没开 → 直接拒绝（不弹无用的审批）；本会话已有 grant → 放行；否则问一次。
其余交给下一个 listener。
"
  (let* ((arguments (eikonal.harness.api.values:execution-arguments exec))
         (tool (or (eikonal.harness.api.values:execution-name exec) ""))
         (agent (eikonal.harness.api.values:execution-agent exec)))
    (multiple-value-bind (effective op) (%effective-live-tool tool arguments)
      (cond
        ;; U4: execution-time allow-set check.  This catches a tool registered
        ;; after the restrict call (deny lists are snapshots) and an agent whose
        ;; creation event was missed; platform tools with no record fail closed.
        ;; The allow set names the REGISTERED tool (`lisp-eval`), not the policy
        ;; tool a merged op maps to (`eval-batch`); check what the model called.
        ((and (%platform-tool-name-p tool)
              (not (action-space-tool-allowed-p agent tool)))
         (list :kind :deny
               :reason (format nil "ACTION_SPACE_DENIED: ~a 不在当前动作空间的允许集里"
                               tool)))
        ;; GUARDED: LISP-EVAL is routed to a child image by the platform layer,
        ;; so it needs no approval here.  Batch has no child equivalent and is
        ;; refused rather than silently evaluating in the live image.
        ((and (guarded-agent-trust-p) (string= effective "lisp-eval"))
         (funcall next))
        ((and (guarded-agent-trust-p) (string= effective "eval-batch"))
         (list :kind :deny
               :reason "GUARDED_EVAL_BATCH: guarded 模式不跑 live 批量 eval；一次一条 lisp-eval（走 child）"))
        ((and (guarded-agent-trust-p) (live-write-tool-p effective))
         (%note-merged-live-tool-policy
          (eikonal.harness.api.values:execution-call-id exec)
          tool effective op)
         (list :kind :ask
               :reason (format nil "guarded 模式：~a 会改 live image，逐次确认" effective)))
        ;; 例行测试工具在 guarded 部署里仍然问：child 会起子进程，image 会把
        ;; eikonal.test 装进 live image。
        ((and (guarded-agent-trust-p)
              (member tool +no-approval-agent-tools+ :test #'string=))
         (list :kind :ask
               :reason (format nil "guarded 模式：~a 会起子进程或装载测试系统，逐次确认"
                               tool)))
        ((and (live-write-tool-p effective)
              (not (live-write-gate-open-p)))
         (list :kind :deny
               :reason (format nil "~a 需要 EIKONAL_AGENT_RUNTIME_WRITE=1（当前未开启）"
                               effective)))
        ;; 例行测试工具（run-test）：固定验证步骤，不逐次问（用户 2026-12-10
        ;; 「run-test 需要审批，改一下」）。它不是只读：child 起子进程、image 装
        ;; 测试系统；免的是审批，image 模式的运行时写闸（工具内部）照样生效。
        ((member tool +no-approval-agent-tools+ :test #'string=)
         (list :kind :allow :source :routine))
        ;; 只读镜像工具：读定义/状态/历史不越出任何边界。用户 2026-12-10：
        ;; lisp-inspect 是只读的，不该逐次弹审批。
        ((and (%read-only-live-tool-p tool)
              (not (live-write-tool-p effective)))
         (list :kind :allow :source :read-only))
        ((live-write-tool-p effective)
         (let ((agent (eikonal.harness.api.values:execution-agent exec)))
           (cond
             ((live-write-granted-p agent)
              (list :kind :allow))
             (t
              ;; 审批请求只带执行名（lisp-load），回答者要靠这张表认出真正的写工具：
              ;; 免审名单与 grant 选项都按原工具名判（见 HARNESS-LIVE-GRANT）。
              (%note-merged-live-tool-policy
               (eikonal.harness.api.values:execution-call-id exec)
               tool effective op)
              (list :kind :ask
                    :reason (format nil "~a 会在宿主 image 里执行代码，继续吗？" effective))))))
        ;; 其余编辑器工具（读缓冲、编辑、present……）免审批：它们的边界是编辑器自己的
        ;; 文档面（revision / read-only / 路径策略），不是沙箱。
        ((%editor-tool-name-p tool)
         (list :kind :allow :source :editor))
        (t (funcall next))))))

(defun %runtime-describe-text (row)
  (if (null row)
      "没有找到这个符号。"
      (with-output-to-string (out)
        (format out "~a  [~a]  包：~a~%" (getf row :name) (getf row :kind)
                (getf row :package))
        (when (getf row :arglist) (format out "  arglist：~a~%" (getf row :arglist)))
        (when (getf row :value) (format out "  值：~a~%" (getf row :value)))
        (when (getf row :source)
          (format out "  定义：~a~@[:~a~]~%" (getf (getf row :source) :path)
                  (getf (getf row :source) :line)))
        (when (getf row :documentation)
          (format out "  文档：~a~%" (getf row :documentation))))))

(defun %runtime-callers-text (row)
  (if (null row)
      "没有调用方信息（不是函数，或没有调试信息）。"
      (with-output-to-string (out)
        (format out "~a：~a 个调用方~@[（只列前 50）~]~%"
                (getf row :name) (getf row :count) (getf row :truncated))
        (dolist (caller (getf row :callers))
          (format out "  ~a~@[  ~a~@[:~a~]~]~%"
                  (or (getf caller :name) "?")
                  (getf caller :path) (getf caller :line))))))

(defun %runtime-macroexpand-text (row)
  (if (null row)
      "读不出这个形式，或运行时不可用。"
      (format nil "~a~%→ ~a~%" (getf row :form) (getf row :expanded))))

(defun %runtime-class-text (row)
  (if (null row)
      "没有这个类。"
      (format nil "~a~%  父类：~{~a~^, ~}~%  槽：~{~a~^, ~}~@[~%  文档：~a~]"
              (getf row :name) (or (getf row :superclasses) '("无"))
              (or (getf row :slots) '("无")) (getf row :documentation))))

(defun %runtime-system-text (row)
  (if (null row)
      "运行时信息不可用。"
      (format nil "~a ~a~%  包：~a~%  已加载系统：~{~a~^, ~}"
              (getf row :implementation) (getf row :version)
              (getf row :packages) (getf row :systems))))
