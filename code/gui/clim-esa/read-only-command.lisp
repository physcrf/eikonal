;;;; read-only-command.lisp --- 交互式开关只读。
(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-toggle-read-only
                 :name "Toggle read-only"
                 :command-table global-table) ()
  "在当前缓冲区上开/关 READ-ONLY-MODE。打开 .eikon 时带的只读标志可以这样解除。"
  (let ((buffer (current-buffer)))
    (if buffer
        (progn
          (base:toggle-minor-mode buffer base:read-only-mode)
          (mini:display-message "~a：~:[可写~;只读~]"
                                (or (ignore-errors (utils:name buffer)) "缓冲区")
                                (base:buffer-read-only-p buffer)))
        (mini:display-message "没有当前缓冲区。"))))

(define-user-command (toggle-read-only :from com-toggle-read-only :name "Toggle read-only"
                 :command-table global-table
                 :safety :write :approval :never :undo-group nil
                 :agent-callable :yes) ()
  "用户入口：在当前缓冲区上开/关只读。")

(tbl:set-key 'toggle-read-only 'global-table '((#\x :control) (#\q :control)))
