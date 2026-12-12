;;; 注释命令：行注释前缀由模式声明（见 BASE:MODE-COMMENT-SYNTAX）。
;;;
;;; M-;   注释当前行（在缩进之后插入前缀）
;;; C-M-; 去掉当前行行首的前缀
;;;
;;; 只做单行：region 的 line-wise 操作协议还没有，硬做会把「区域里哪些行该动」这件事
;;; 藏进命令里。等区域协议成形再加。
(cl:in-package #:eikonal.editor.surface)

(define-buffer-command (com-comment-line global-table :name "Comment line") ()
  "用当前模式的 `:COMMENT-SYNTAX` 注释当前行。"
  (let ((cursor (current-cursor)))
    (when cursor
      (edit:comment cursor edit:line :forward
                    :comment-syntax (base:buffer-comment-syntax buffer)))))

(define-buffer-command (com-uncomment-line global-table :name "Uncomment line") ()
  "去掉当前行行首的 `:COMMENT-SYNTAX`。"
  (let ((cursor (current-cursor)))
    (when cursor
      (edit:uncomment cursor edit:line :forward
                      :comment-syntax (base:buffer-comment-syntax buffer)))))

(register-internal-command 'com-comment-line)
(register-internal-command 'com-uncomment-line)

(define-user-command (comment-line :name "Comment line" :command-table global-table
                     :safety :write :approval :never :undo-group t
                     :agent-callable :yes)
    (&key (buffer 'buffer :default (current-buffer)))
  "用户入口：用当前模式的注释前缀注释当前行。"
  (com-comment-line :buffer buffer))

(define-user-command (uncomment-line :name "Uncomment line" :command-table global-table
                     :safety :write :approval :never :undo-group t
                     :agent-callable :yes)
    (&key (buffer 'buffer :default (current-buffer)))
  "用户入口：去掉当前行行首的注释前缀。"
  (com-uncomment-line :buffer buffer))

(bind-key 'global-table '(#\; :meta) 'comment-line)
(bind-key 'global-table '(#\; :control :meta) 'uncomment-line)
