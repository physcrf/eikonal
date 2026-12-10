;;; 共享文本编辑命令与键位：编辑区、聊天输入框、帮助页共用。
;;;
;;; 命令体在 DOCUMENT-EDITOR.LISP；这里只放「作用于焦点 session」的 M-d / M-BS 与
;;; 整张 TEXT-EDITING-TABLE 的绑定。拆出来是因为 DOCUMENT-EDITOR.LISP 已顶到文件
;;; 大小 ratchet；命令定义仍留在那边，避免循环依赖。
(cl:in-package #:eikonal.editor.surface)

(defun %document-editor-word-range (pane session direction)
  "光标到下一个/上一个词边的范围（DIRECTION 是 :FORWARD / :BACKWARD）。

范围来自 `DOCUMENT-WORD-RANGE` —— 和 C-左/右 同一条边界、同一个 kind，
移动与删词不会各算一套。"
  (let* ((document (base:session-document session))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (text (doc:document-plain-text document))
         (flat (eikonal.editor.surface:document-surface-flat-position document caret))
         (mode (base:session-mode session))
         (kind (document-word-boundary-kind mode document caret text flat))
         (subword (and (eq kind :code) (mode-word-boundary-subword-p mode))))
    (eikonal.editor.surface:document-word-range document caret direction :kind kind :subword subword)))

(define-internal-command (com-document-editor-kill-word
                          :name "Kill word forward"
                          :command-table text-editing-table)
    ()
  "M-d：杀掉光标后面的一个词。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (eikonal.editor.surface:document-surface-edit-at-caret-p pane))
      (let ((range (%document-editor-word-range pane session :forward)))
        (when range (%document-editor-kill-range pane session range))))))

(define-internal-command (com-document-editor-erase-word
                          :name "Erase word backward"
                          :command-table text-editing-table)
    ()
  "M-Backspace：杀掉光标前面的一个词。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (eikonal.editor.surface:document-surface-edit-at-caret-p pane))
      (let ((range (%document-editor-word-range pane session :backward)))
        (when range (%document-editor-kill-range pane session range))))))

;; 共享文本编辑键：编辑区与输入框都从 TEXT-EDITING-TABLE 继承。输入框只在
;; CHAT-INPUT-TABLE 里覆盖 Return / Escape / C-上/C-下 历史（见 CHAT-COMMANDS）。
(bind-key 'text-editing-table '(#\Return) 'com-document-editor-newline)
(bind-key 'text-editing-table '(#\Newline) 'com-document-editor-newline)
(bind-key 'text-editing-table '(#\k :control) 'eikonal.editor.surface:com-document-editor-kill-line)
(bind-key 'text-editing-table '(#\w :control) 'com-document-editor-kill-region)
(bind-key 'text-editing-table '(#\y :control) 'com-document-editor-yank)
(bind-key 'text-editing-table '(#\d :control) 'eikonal.editor.surface:com-document-editor-delete)
(bind-key 'text-editing-table '(#\d :meta) 'com-document-editor-kill-word)
(bind-key 'text-editing-table '(#\Backspace :meta) 'com-document-editor-erase-word)
;; C-Backspace 与 M-Backspace 一样删前一个词；两种 Shift 组合都删整条源码行。
(bind-key 'text-editing-table '(#\Backspace :control) 'com-document-editor-erase-word)
(bind-key 'text-editing-table '(#\Backspace :control :shift)
          'eikonal.editor.surface:com-document-editor-kill-whole-line)
(bind-key 'text-editing-table '(#\Backspace :meta :shift)
          'eikonal.editor.surface:com-document-editor-kill-whole-line)
(set-key 'eikonal.editor.surface:com-document-editor-undo 'text-editing-table
             '((#\x :control) (#\u :control)))

(bind-key 'text-editing-table '(:left) 'com-document-editor-left)
(bind-key 'text-editing-table '(:right) 'com-document-editor-right)
(bind-key 'text-editing-table '(#\Backspace) 'eikonal.editor.surface:com-document-editor-backspace)
;; Shift 不改变 Backspace 产生的字符，但它是独立手势（Shift-C-BS 删整行）；
;; 单独按 Shift-BS 仍然退格。
(bind-key 'text-editing-table '(#\Backspace :shift) 'eikonal.editor.surface:com-document-editor-backspace)
(bind-key 'text-editing-table '(:delete) 'eikonal.editor.surface:com-document-editor-delete)
(bind-key 'text-editing-table '(#\_ :control) 'eikonal.editor.surface:com-document-editor-undo)
(bind-key 'text-editing-table '(#\? :control) 'eikonal.editor.surface:com-document-editor-redo)

;; Home/End 在编辑区和输入框里都回到行首/行尾；surface 的滚动留给 C-v / M-v。
(bind-key 'text-editing-table '(:home) 'eikonal.editor.surface:com-document-surface-line-start)
(bind-key 'text-editing-table '(:end) 'eikonal.editor.surface:com-document-surface-line-end)

;; 可打印字符：在 TEXT-EDITING-TABLE 里覆盖只读表的 Space/Backspace/n/p 等。
(loop for i from 32 to 126
      for character = (code-char i)
      do (bind-key 'text-editing-table `(,character)
                   'eikonal.editor.surface:com-document-editor-insert character))

