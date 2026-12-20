;;; G5 第一片：把光标/命令参数指向的块“呈现”到聊天里，点链接回到那个块。
;;;
;;; harness 侧已有显式的 `editor-present` 工具；这一片同时给键盘同一条命令：
;;; M-x present-block（agent 走 eikonal.editor.platform:platform-call-command 的 `block` 参数路径解析）。
;;; 聊天消息是一个普通 Markdown 链接 eikonal-block:<id>，点开执行登记的选择闭包。
(cl:in-package #:eikonal.editor.chat)

(defun present-block-label (block)
  "呈现链接的标签：块纯文本前 50 字，空块用 block-kind。"
  (let* ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                            ; swallow-ok: 聊天展示标签/路径回落；消息主体不受影响
                            (or (ignore-errors (doc:node-plain-text block)) "")))
         (text (if (plusp (length text)) text
                   (format nil "~(~a~) 块" (doc:node-block-kind block)))))
    (if (> (length text) 50)
        (concatenate 'string (subseq text 0 49) "…")
        text)))

(define-user-command (present-block
                      :name "Present block"
                      :command-table global-table
                      :safety :write :approval :never
                      :agent-callable :yes)
    ((block 'block :prompt "单击一个块"))
  "把一个块呈现到聊天里；点聊天里的链接选中该块（agent 也可按路径调用）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and frame (frame-main-surface-session frame)))
         (document (and session (session-document session)))
         (index (and document (eikonal.editor.surface:top-level-block-index document block))))
    (unless (and session document index)
      (error "这个块不在当前顶层文档里，没法呈现。"))
    (let* ((start (doc:make-document-position index 0))
           (end (doc:make-document-position (1+ index) 0))
           (range (doc:make-document-range start end))
           (pane (frame-main-surface-pane frame))
           (id (register-presented-block
                (lambda ()
                  (eikonal.base:session-set-caret session start)
                  (setf (view-state-selection (session-view-state session)) range)
                  (eikonal.editor.surface:refresh-after-structure-edit pane))))
           (chat (and (typep frame 'eikonal) (frame-chat-session frame)))
           (label (present-block-label block))
           ;; 有文件路径就用可跨进程的 URL；未保存的页面退回进程内 handle。
           ; swallow-ok: 聊天展示标签/路径回落；消息主体不受影响
           (pathname (ignore-errors (session-pathname session)))
           (url (if pathname
                    (presented-block-url pathname index)
                    (format nil "eikonal-block:local:~d" id)))
           (markdown (format nil "[~a](~a)" label url)))
      (if chat
          (progn
            (eikonal.chat:chat-append-message chat :assistant markdown :kind :text)
            (display-message "已呈现到聊天：~a" label))
          (progn
            (base:kill-ring-push markdown)
            (display-message "没有聊天会话，链接已复制：~a" markdown)))
      id)))
