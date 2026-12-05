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

(defun %platform-query (op args exec)
  (chat:editor-query op
                     (if (member op +editor-session-ops+ :test #'eq)
                         (append args (list :session-id (%editor-session-key exec)))
                         args)
                     (%editor-session exec)))

(defun %platform-command-line (row)
  (format nil "~a~@[  ~a~]~@[  [~{~a~^, ~}]~]~@[  (~a~@[:~a~])~]"
          (or (getf row :name) "?")
          (getf row :display)
          (getf row :keys)
          (let ((source (getf row :source)))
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
      (format nil "~a~@[  (~a)~]~:[~;  [未保存]~]~%  模式：~a~@[ + ~{~a~^, ~}~]~@[~%  格式：~a~]"
              (or (getf row :name) "?")
              (getf row :path)
              (getf row :modified)
              (or (getf row :major-mode) "（无）")
              (getf row :minor-modes)
              (getf row :format))))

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

(defun %effective-live-tool (tool arguments)
  "The original live-write tool name a merged tool+op stands for.

Merged entries (`lisp-eval', `lisp-load', `lisp-source') carry the policy of
the tool they replace; anything else answers TOOL unchanged."
  (let ((op (ignore-errors (%editor-arg arguments "op"))))
    (cond
      ((string= tool "lisp-eval")
       (if (string= op "batch") "eval-batch" "lisp-eval"))
      ((string= tool "lisp-load")
       (cond ((string= op "compile") "lisp-compile")
             ((string= op "compile-file") "lisp-compile-file")
             ((string= op "load-file") "lisp-load-file")
             ((string= op "load-system") "lisp-load-system")
             (t tool)))
      ((string= tool "lisp-source")
       (cond ((string= op "replace-form") "lisp-source-replace-form")
             ((string= op "session-reset") "lisp-session-reset")
             ((string= op "session-replay") "lisp-session-replay")
             (t tool)))
      (t tool))))

(defun %editor-command-gate (exec next)
  "tools/pre-execute listener: ask before destructive editor/runtime actions.

editor-call-command 按命令元数据决定。live 写工具（含 EVAL-BATCH）按 LV1 的顺序判：
部署闸没开 → 直接拒绝（不弹无用的审批）；本会话已有 grant → 放行；否则问一次。
其余交给下一个 listener。

**按会话找窗口**：多窗口时 *EDITOR-BRIDGE* 只是「最后一个」，不问会话会读到别的窗口的
命令策略。**元数据读不到时问、不放行**：唯一带 :ask 的命令（revert-buffer）会丢未保存
改动，瞬时的查询失败不该被当成「不需要确认」。
"
  (let* ((arguments (eikonal.harness.native.tools:execution-arguments exec))
         (tool (or (eikonal.harness.native.tools:execution-name exec) ""))
         (effective (%effective-live-tool tool arguments)))
    (cond
      ((or (string= tool "editor-call-command")
           (and (string= tool "editor-act")
                (string= (%editor-arg arguments "op") "call-command")))
       (let* ((name (ignore-errors
                      (nth-value 0 (eikonal.harness.util.json:json-object-field
                                    arguments "name"))))
              (row (and name
                        (ignore-errors
                          (chat:editor-query :command (list :name name)
                                             (%editor-session exec))))))
         (cond
           ((and row (eq (getf row :approval) :ask))
            (list :kind :ask
                  :reason (format nil "命令 ~a 会丢弃未保存改动，执行吗？" name)))
           (row (funcall next))
           (t
            (list :kind :ask
                  :reason (format nil "读不到命令 ~a 的执行策略，确认执行吗？" name))))))
      ((live-write-tool-p effective)
       (let ((agent (eikonal.harness.native.tools:execution-agent exec)))
         (cond
           ((not (live-write-gate-open-p))
            (list :kind :deny
                  :reason (format nil "~a 需要 EIKONAL_AGENT_RUNTIME_WRITE=1（当前未开启）"
                                  effective)))
           ((live-write-granted-p agent)
            (list :kind :allow))
           (t
            (list :kind :ask
                  :reason (format nil "~a 会在宿主 image 里执行代码，继续吗？" effective))))))
      (t (funcall next)))))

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

