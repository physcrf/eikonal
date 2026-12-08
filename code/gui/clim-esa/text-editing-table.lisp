;;; 共享文本编辑表：编辑区与聊天输入框都从它继承。
;;;
;;; 以前输入框是一套 `com-chat-input-*`，编辑区是 `com-document-editor-*`，同一手势
;;; 在两边解析到不同命令（C-d / C-w / M-d / M-BS / Delete 在输入框里干脆没有）。
;;; 键绑在这张表上（见 TEXT-EDITING-COMMANDS.LISP），命令作用于**焦点 session**
;;; （`eikonal.editor.surface:%document-editor-session-and-pane` 先问 `DOCUMENT-SURFACE-CURRENT-PANE`），
;;; 两个面只是继承它、只覆盖真正不同的键（输入框的 Return / Escape / C-上/C-下 历史）。
(cl:in-package #:eikonal.editor.surface)

(eikonal.clim:define-command-table text-editing-table
  :inherit-from (document-surface-table))
