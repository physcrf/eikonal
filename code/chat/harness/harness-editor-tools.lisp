;;; 自 HARNESS.LISP 拆出：编辑器桥的三个工具。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 编辑器桥 → 模型可读的三个工具
;;; ---------------------------------------------------------------------------
;;;
;;; dsh 的 fs 工具读磁盘；模型因此看不见「改了还没保存」的缓冲区。聊天层提供一个
;;; editor bridge（见 EIKONAL.CHAT 的 EDITOR-BRIDGE），这里把它注册成三个工具：
;;;
;;;   editor-buffers   列出打开的缓冲区（名字、路径、改没改、是不是当前）
;;;   editor-read      按名字或路径读一块缓冲区，返回正文 / 文档形式
;;;   editor-edit      按 document 位置改（带 revision 校验与 ops），走编辑器的 undo 组
;;;
;;; 写也走编辑器自己的命令线程与 undo（见 EIKONAL.CHAT 的 EDITOR-REPLACE-TEXT），对象
;;; 缓冲区拒绝按字符串整块替换；盘上的文件仍用 fs 工具，编辑器在保存前会提示外部改动。

(defun %editor-tool-output ()
  "The one-string output contract shared by the editor tools."
  (list "type" "object" "additionalProperties" nil
        "properties" (list "text" (list "type" "string" "required" t))))

(defun %editor-tool-render (args value)
  (declare (ignore args))
  (vector (list :type :text
                :text (or (nth-value 0 (eikonal.harness.util.json:json-object-field
                                        value "text"))
                          ""))))

(defun %editor-session (exec)
  "The eikonal chat session the tool call belongs to, or NIL for a direct caller.

EXEC's agent carries the harness SESSION (the model-side log), not a chat
session; the backend keeps the reverse mapping from the agent it opened
(CHAT-SESSION-OF-AGENT).  Direct callers and agents that no backend opened
(subagents) answer NIL: the editor bridge then falls back to the last window and
the eval layer to its shared \"default\" session."
  (let ((agent (and exec
                    (eikonal.harness.api.values:execution-agent exec))))
    (and agent (chat-session-of-agent agent))))

(defun %editor-workspace (exec)
  "The chat session's workspace directory, or NIL for a direct caller.

EDITOR-READ-FILE and EDITOR-SNAPSHOT use it as one of their allowed roots, so a
headless/direct caller still gets the eikonal-checkout root from the platform."
  (let ((session (%editor-session exec)))
    ; swallow-ok: 编辑器 workspace 锚点探测回落
    (and session (ignore-errors (eikonal.chat:chat-session-anchor session)))))

(defun %editor-session-key (exec)
  "The eval-session key for EXEC's conversation, or NIL when there is none.

Chat agents use `chat:<id>`.  Subagents have no chat session; key them by their
own agent id so two subagents do not share the fallback \"default\" package and
history.  NIL (direct callers) keeps the shared default."
  (let ((session (%editor-session exec))
        (agent (eikonal.harness.api.values:execution-agent exec)))
    (cond
      (session
       (format nil "chat:~a" (eikonal.chat:chat-session-id session)))
      (agent
       (format nil "agent:~a" (eikonal.harness.api.values:agent-id agent)))
      (t nil))))

(defun %editor-read-text (designator &optional session)
  (if (not (chat:editor-bridge-active-p))
      (error "当前窗口没有提供编辑器桥，读不到未保存的缓冲区。")
      (let ((buffer (chat:editor-buffer designator session)))
        (unless buffer
          (error "没有打开的缓冲区叫 ~s；用 editor {op:\"buffers\"} 列出打开的缓冲区，源码读取用 lisp-inspect {op:\"source-form\"}。"
                 designator))
        (getf buffer :text))))

(defun %editor-arg (args key)
  "Read KEY from the tool's JSON arguments, answering \"\" when it is absent."
  (multiple-value-bind (value present)
      (eikonal.harness.util.json:json-object-field args key)
    (if present value "")))

(defun %editor-tool (name description parameters execute)
  "One editor tool definition over the shared one-string output contract."
  (eikonal.harness.api:define-tool
   (list :name name
         :description description
         :parameters parameters
         :output (list :schema (%editor-tool-output)
                       :render #'%editor-tool-render)
         ;; SE1: let the in-image save/source paths tell an agent tool call
         ;; from the owner's interactive command.
         :execute (lambda (args exec)
                    (let ((eikonal.selfmod:*selfmod-agent-operation* t)
                          (eikonal.selfmod:*selfmod-agent-session-id*
                            (%editor-session-key exec)))
                      (funcall execute args exec))))))
