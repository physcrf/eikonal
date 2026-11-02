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
  (vector (list :type :text :text (or (getf value "text") ""))))

(defun %editor-session (exec)
  "The chat session the tool call belongs to, or NIL for a direct caller."
  (let ((agent (getf exec :agent)))
    (and agent (eikonal.harness.core.agent:agent-session agent))))

(defun %editor-buffers-text (&optional filter session)
  "One line per open buffer; FILTER, when non-empty, keeps name/path substrings."
  (if (not (chat:editor-bridge-active-p))
      "当前窗口没有提供编辑器桥。"
      (let ((buffers (chat:editor-buffers session)))
        (setf buffers
              (if (and filter (plusp (length filter)))
                  (remove-if-not
                   (lambda (buffer)
                     (search filter
                             (format nil "~a ~a"
                                     (getf buffer :name)
                                     (or (getf buffer :path) ""))
                             :test #'char-equal))
                   buffers)
                  buffers))
        (if (null buffers)
            "没有匹配的缓冲区。"
            (with-output-to-string (out)
              (dolist (buffer buffers)
                (format out "~a~@[  (~a)~]~:[~;  [未保存]~]~:[~;  [当前]~]~%"
                        (getf buffer :name)
                        (getf buffer :path)
                        (getf buffer :modified)
                        (getf buffer :current))))))))

(defun %editor-read-text (designator &optional session)
  (if (not (chat:editor-bridge-active-p))
      (error "当前窗口没有提供编辑器桥，读不到未保存的缓冲区。")
      (let ((buffer (chat:editor-buffer designator session)))
        (unless buffer
          (error "没有打开的缓冲区叫 ~s（可用 editor-buffers 列出）。" designator))
        (getf buffer :text))))

(defun %editor-arg (args key)
  "Read KEY from the tool's JSON arguments, answering \"\" when it is absent."
  (multiple-value-bind (value present)
      (eikonal.harness.util.json:json-object-field args key)
    (if present value "")))

(defun %editor-tool (name description parameters execute)
  "One editor tool definition over the shared one-string output contract."
  (eikonal.harness.core.tools:define-tool
   (list :name name
         :description description
         :parameters parameters
         :output (list :schema (%editor-tool-output)
                       :render #'%editor-tool-render)
         :execute execute)))

