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

(defparameter +help-key-name-strings+
  '((:return . "RET") (:newline . "RET") (:linefeed . "RET")
    (:escape . "ESC") (:tab . "TAB") (:backspace . "BS") (:delete . "DEL")
    (:rubout . "DEL") (:space . "SPC")
    (:left . "<left>") (:right . "<right>") (:up . "<up>") (:down . "<down>")
    (:home . "<home>") (:end . "<end>") (:prior . "<prior>") (:next . "<next>")
    (:page-up . "<prior>") (:page-down . "<next>")
    (:insert . "<insert>") (:menu . "<menu>") (:help . "<help>"))
  "键名到 Emacs 风格的写法；没列到的键名退化成 `<name>`。")

(defun help-character-string (char)
  "把字面字符写成 Emacs 风格的一小段（SPC / RET / TAB / 普通字符）。"
  (cond ((char= char #\Space) "SPC")
        ((char= char #\Tab) "TAB")
        ((or (char= char #\Return) (char= char #\Newline)) "RET")
        ((or (char= char #\Backspace) (char= char #\Rubout)) "DEL")
        ((char= char #\Escape) "ESC")
        ((graphic-char-p char) (string char))
        (t (or (char-name char) (string char)))))

(defun help-key-name-string (name)
  "把键名符号写成 Emacs 风格的一小段。"
  (let ((known (cdr (assoc name +help-key-name-strings+ :test #'eq))))
    (or known
        (cdr (assoc name +help-gesture-name-strings+ :test #'eq))
        (let ((symbol-name (string-upcase (symbol-name name))))
          (if (and (> (length symbol-name) 1)
                   (char= (char symbol-name 0) #\F)
                   (every #'digit-char-p (subseq symbol-name 1)))
              (format nil "<~a>" (string-downcase symbol-name))
              (format nil "<~a>" (string-downcase symbol-name)))))))

(defun help-modifier-prefix (modifiers)
  "修饰键表 → `C-` / `M-` / `S-` / `s-` / `H-` 拼起来的前缀。"
  (with-output-to-string (stream)
    (dolist (pair '((:control . "C-") (:meta . "M-") (:shift . "S-")
                    (:super . "s-") (:hyper . "H-")))
      (when (member (car pair) modifiers :test #'eq)
        (princ (cdr pair) stream)))))

(defun help-gesture-string (gesture)
  "一个手势的显示名：`(#\\x :control)` → `C-x`，`(:left)` → `<left>`。"
  (multiple-value-bind (key modifiers) (help-gesture-parts gesture)
    (concatenate 'string
                 (help-modifier-prefix modifiers)
                 (cond ((characterp key) (help-character-string key))
                       ((symbolp key) (help-key-name-string key))
                       (t (format nil "~a" key))))))

(defun help-sequence-string (sequence)
  "一串手势的显示名：`C-x C-f`。"
  (format nil "~{~a~^ ~}" (mapcar #'help-gesture-string sequence)))

(defun help-gesture-spec (gesture)
  "把真实的键盘事件规整成命令表里那种手势写法 `(键 :control ...)`。"
  (cond
    ((typep gesture 'eikonal.clim:keyboard-event)
     (let* ((char (eikonal.clim:keyboard-event-character gesture))
            (name (eikonal.clim:keyboard-event-key-name gesture))
            (modifiers (ignore-errors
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
  (let ((bindings (ignore-errors (help-command-bindings symbol))))
    (cond (bindings
           (help-out-text out "  按键：")
           (loop for binding in bindings
                 for firstp = t then nil
                 do (unless firstp (help-out-text out "、"))
                    (help-out-link out
                                   (help-sequence-string
                                    (help-binding-sequence binding))
                                   (list :key (help-binding-table binding)
                                         (help-binding-sequence binding))))
           (help-out-line out ""))
          ((help-command-symbol-p symbol)
           (help-out-field out "按键" "（没有绑定；可以用 M-x）"))
          (t nil)))
  out)

