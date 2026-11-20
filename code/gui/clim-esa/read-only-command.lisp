;;;; read-only-command.lisp --- 交互式开关只读。
(cl:in-package #:eikonal.editor.base)

(defun toggle-session-read-only (session)
  "翻转 SESSION 这一页的只读状态；返回新的只读值。

`.md` / `.eikon` 的只读在 session + tree document 上，不在缓冲区上；普通缓冲区仍在
`READ-ONLY-MODE` 上。两边都要更新：`SESSION-EDIT` 先看 session 的快照，只改 buffer
的 minor mode 会让「打开时只读、C-x C-q 解除」之后仍写不进去。
"
  (let* ((document (base:session-document session))
         ;; session 与 document 上的标志可能不同步（会话先建、buffer 后来才设只读；
         ;; 或 tree document 的 header 与 session 分开设过）。任一说「只读」就按只读
         ;; 算，翻转后两边一起写，下一次 SESSION-EDIT 看到的才是真状态。
         (current (or (base:session-read-only-p session)
                      (cond
                        ((typep document 'base:tree-document)
                         (base:tree-document-read-only-p document))
                        ((typep document 'base:buffer)
                         (base:buffer-read-only-p document)))))
         (read-only (not current)))
    (cond
      ((typep document 'base:tree-document)
       (setf (base:tree-document-read-only-p document) read-only))
      ((typep document 'base:buffer)
       (unless (eq read-only (base:buffer-read-only-p document))
         (base:toggle-minor-mode document base:read-only-mode))
       (setf (base:buffer-read-only-p document) read-only))
      (t
       (error "这一页没有可翻转的只读状态：~a" (type-of document))))
    (setf (base:session-read-only-p session) read-only)
    read-only))

(define-internal-command (com-toggle-read-only
                 :name "Toggle read-only"
                 :command-table global-table) ()
  "在当前页面/缓冲区上开/关只读。打开 .eikon 时带的只读标志可以这样解除。"
  (let* ((session (and (fboundp 'current-document-session)
                       (current-document-session)))
         (document (and session (base:session-document session)))
         (buffer (or (and (typep document 'base:buffer) document)
                     (current-buffer))))
    (cond
      ((and session (or (typep document 'base:tree-document)
                        (typep document 'base:buffer)))
       (let ((read-only (toggle-session-read-only session)))
         (mini:display-message "~a：~:[可写~;只读~]"
                               (or (and (typep document 'base:tree-document)
                                        (base:document-pathname document))
                                   (and buffer
                                        (handler-case (utils:name buffer)
                                          (error () nil)))
                                   "文档")
                               read-only)))
      (buffer
       (base:toggle-minor-mode buffer base:read-only-mode)
       (mini:display-message "~a：~:[可写~;只读~]"
                             (or (ignore-errors (utils:name buffer)) "缓冲区")
                             (base:buffer-read-only-p buffer)))
      (t
       (mini:display-message "没有当前页面。")))))

(define-user-command (toggle-read-only :from com-toggle-read-only :name "Toggle read-only"
                 :command-table global-table
                 :safety :write :approval :never :undo-group nil
                 :agent-callable :yes) ()
  "用户入口：在当前页面（session 的缓冲区或 tree document）上开/关只读。")

(tbl:set-key 'toggle-read-only 'global-table '((#\x :control) (#\q :control)))
