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
