;;; 2026-11-02 LF1：本文件保留帮助的按键序列读取；C-h 命令族见
;;; HELP-DESCRIBE-COMMANDS.LISP，帮助缓冲区导航/lossage/按键见
;;; HELP-BUFFER-COMMANDS.LISP。
;;; 帮助的交互命令：读按键序列、C-h 一族命令、apropos/describe 命令与帮助模式键。
;;;
;;; 从 HELP.LISP 的 `;;; 读一个按键序列` 分节拆出；前面的帮助缓冲区、主题渲染、
;;; 链接/历史都在 HELP.LISP 里，本文件加载在它之后。除帮助命令本身外没有外部调用者。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 读一个按键序列
;;; ---------------------------------------------------------------------------

(defun help-abort-gesture-p (gesture)
  "C-g / Escape：取消这次按键读取。"
  (or (and (characterp gesture)
           (or (char= gesture #\Escape)
               (char= gesture #\Bell)))
      (and (typep gesture 'eikonal.clim:keyboard-event)
           (let ((char (eikonal.clim:keyboard-event-character gesture))
                 (name (eikonal.clim:keyboard-event-key-name gesture))
                 (modifiers (with-noted-errors ()
                              (eikonal.clim:event-modifier-state gesture))))
             (or (eq name :escape)
                 (and (characterp char) (char= char #\Escape))
                 (and (characterp char)
                      (char-equal char #\g)
                      modifiers
                      (logtest modifiers
                               (eikonal.clim:make-modifier-state :control))))))))

(defun help-keyboard-gesture-p (gesture)
  "是不是键盘手势（帮助的按键读取要忽略鼠标事件）。"
  (or (typep gesture 'eikonal.clim:keyboard-event)
      (characterp gesture)
      (symbolp gesture)))

(defun help-read-key-sequence (&key (prompt "按键："))
  "在当前窗格上读一串按键，返回 (VALUES 序列 绑定 表)。

读到命令绑定就返回；读到不可能是任何绑定的前缀就返回 NIL 绑定；C-g / Esc 取消。"
  (let* ((frame eikonal.clim:*application-frame*)
         (table (or (with-noted-errors () (eikonal.esclados.frame:find-applicable-command-table frame))
                    (with-noted-errors () (effective-command-table (current-buffer)))
                    (with-noted-errors () (eikonal.clim:find-command-table
                                    'global-table :errorp nil))))
         (bindings (and table (help-table-bindings table)))
         (pane (or (with-noted-errors () (eikonal.esclados.frame:present-window frame))
                   (with-noted-errors () (eikonal.clim:frame-standard-input frame))))
         (sequence '()))
    (loop
      (mini:display-message "~a~:[~;（C-g 取消）~]~a"
                            prompt t
                            (help-sequence-string (reverse sequence)))
      (let ((gesture (eikonal.clim:read-gesture :stream pane)))
        (cond
          ((help-abort-gesture-p gesture)
           (mini:display-message "取消。")
           (return (values nil nil table)))
          ((not (help-keyboard-gesture-p gesture))
           nil)
          (t
           (let ((spec (help-gesture-spec gesture)))
             (when spec
               (push spec sequence))
             (let* ((read-so-far (reverse sequence))
                    (exact (and bindings (help-find-binding read-so-far bindings)))
                    (prefixp (and bindings
                                  (some (lambda (binding)
                                          (help-sequence-prefix-p
                                           read-so-far
                                           (help-binding-sequence binding)))
                                        bindings))))
               (cond (exact
                      (mini:display-message "")
                      (return (values read-so-far exact table)))
                     (prefixp
                      nil)
                     (t
                      (mini:display-message "~a 没有绑定。"
                                            (help-sequence-string read-so-far))
                      (return (values read-so-far nil table))))))))))))

(defun help-read-key-for-command (&key (prompt "按键："))
  "读一串键，返回 (VALUES 序列 绑定 表)；取消时序列是 NIL。"
  (help-read-key-sequence :prompt prompt))

