;;; 缩进命令：缩进位置由模式决定（见 BASE:MODE-INDENT-LINE）。
;;;
;;; TAB 在 eikonal 里原本没有绑定（ascii-insert-table 只收可打印字符与 Return），所以
;;; 把它接到缩进不会盖掉既有行为。SDL2 那边 Tab 可能是字符 `#\Tab`，也可能是键名
;;; `:TAB`（同聊天面板的处理），两种都绑。
(cl:in-package #:eikonal.editor.base)

(define-buffer-command (com-indent-line global-table :name "Indent line") ()
  "把当前行缩进到模式认为的位置；没有模式时对齐上一非空行。"
  (base:mode-indent-line (base:buffer-mode buffer) buffer (edit:point buffer)))

(register-internal-command 'com-indent-line)

(define-user-command (indent-line :name "Indent line" :command-table global-table)
    (&key (buffer 'buffer :default (current-buffer)))
  "用户入口：把当前行缩进到模式认为的位置。"
  (com-indent-line buffer))

(bind-key 'global-table '(#\Tab) 'indent-line)
(bind-key 'global-table '(:tab) 'indent-line)
