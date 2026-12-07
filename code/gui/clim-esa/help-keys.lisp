;;; 命令表的按键扫描与手势格式。
;;; 输出原语见 HELP-RENDER.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令表的按键扫描与手势格式
;;; ---------------------------------------------------------------------------

(defparameter +help-gesture-name-strings+
  '((:select . "<mouse-1>")
    (:describe-chat-message . "S-<mouse-1>")
    (:add-cursor . "C-S-<mouse-1>")
    (:increase-font-size . "C-<wheel-up>")
    (:decrease-font-size . "C-<wheel-down>"))
  "CLIM gesture name 到 Emacs 风格写法的映射（鼠标/滚轮）。")

(defun help-gesture-string (gesture)
  "一个手势的显示名：`(#\\x :control)` → `C-x`，`(:left)` → `<left>`。

KN1 K1 起键名/修饰键/字符的写法只有 `EIKONAL.CLIM:SINGLE-KEY-DESCRIPTION`
一处；这里只额外保留**鼠标手势**的 app 映射（它描述的是 CLIM 手势名，不是按键）。"
  (or (and (symbolp gesture)
           (cdr (assoc gesture +help-gesture-name-strings+ :test #'eq)))
      (eikonal.clim:single-key-description gesture)))

(defun help-sequence-string (sequence)
  "一串手势的显示名：`C-x C-f`（KN1 K1：与 M-x / 未绑定消息同一描述器）。"
  (eikonal.clim:key-description sequence))

(defun help-gesture-spec (gesture)
  "把真实的键盘事件规整成命令表里那种手势写法 `(键 :control ...)`。"
  (cond
    ((typep gesture 'eikonal.clim:keyboard-event)
     (let* ((char (eikonal.clim:keyboard-event-character gesture))
            (name (eikonal.clim:keyboard-event-key-name gesture))
            (modifiers (with-noted-errors ()
                         (eikonal.clim:event-modifier-state gesture)))
            (key (cond ((and char (graphic-char-p char)) char)
                       (name name)
                       (t char))))
       (append (list key)
               (loop for modifier in '(:control :meta :shift :super :hyper)
                     when (and modifiers
                               (logtest modifiers
                                        (eikonal.clim:make-modifier-state
                                         modifier)))
                       collect modifier))))
    ((or (characterp gesture) (symbolp gesture))
     (list gesture))
    (t nil)))

(defun help-find-binding (sequence bindings)
  "BINDINGS 里序列正好是 SEQUENCE 的那条；没有给 NIL。"
  (find-if (lambda (binding)
             (help-sequence-equal sequence (help-binding-sequence binding)))
           bindings))

(defun help-out-command-keys (out symbol)
  "给命令 SYMBOL 写一行按键；每条键都可以点进 describe-key。"
  (let ((bindings (with-noted-errors () (help-command-bindings symbol)))
        (seen '()))
    (cond (bindings
           (help-out-text out "  按键：")
           (dolist (binding bindings)
             ;; :PRIOR 和 :PAGE-UP 是同一把键的两个名字，显示串相同；只列一次，
             ;; 否则「按键：<page-up>、<page-up>」。
             (let ((string (help-sequence-string
                            (help-binding-sequence binding))))
               (unless (member string seen :test #'string=)
                 (when seen (help-out-text out "、"))
                 (push string seen)
                 (help-out-link out string
                                (list :key (help-binding-table binding)
                                      (help-binding-sequence binding))))))
           (help-out-line out ""))
          ((help-command-symbol-p symbol)
           (help-out-field out "按键" "（没有绑定；可以用 M-x）"))
          (t nil)))
  out)

