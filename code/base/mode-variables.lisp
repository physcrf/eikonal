;;; 编辑器变量的查找/设置与缩进扩展点。
;;; 模式对象见 MODE.LISP，活动 minor 见 MODE-ACTIVE.LISP。
(cl:in-package #:eikonal.base)

;;; 编辑器变量
;;; ==========
;;;
;;; 一个变量按五级找值：缓冲区自己的 → major mode（再沿模式祖先往上）→ 局部 minor
;;; mode（组内按 PRIORITY/定义序，不看开启顺序）→ global minor mode → 全局表 →
;;; 调用方给的默认值。
;;;
;;; 「缓冲区自己的」这一级是给用户的：模式给的是默认值，用户改了之后那个值只影响
;;; 这一个缓冲区，切换模式也不会把它冲掉。

(defvar *global-editor-variables* (make-hash-table)
  "变量名（符号）→ 值；所有缓冲区的兜底。")

(defun mode-variable (mode name)
  "MODE 给编辑器变量 NAME 的值，以及它到底给没给（第二个值）。

沿 MODE-PARENT 往上找，所以继承自别的模式的模式看到的是父模式的变量当默认值。"
  (loop for current = mode then (mode-parent current)
        while current
        for pair = (assoc name (mode-variables current))
        when pair
          do (return (values (cdr pair) t))
        finally (return (values nil nil))))

(defun %mode-variable-in-list (modes name)
  (dolist (mode modes)
    (multiple-value-bind (value found) (mode-variable mode name)
      (when found
        (return-from %mode-variable-in-list (values value t)))))
  (values nil nil))

(defun editor-variable (buffer name &optional default)
  "缓冲区 BUFFER 的编辑器变量 NAME 的值（见文件头的查找顺序）。"
  (let ((pair (assoc name (buffer-editor-variables buffer))))
    (when pair
      (return-from editor-variable (cdr pair))))
  (let ((mode (buffer-mode buffer)))
    (when mode
      (multiple-value-bind (value found) (mode-variable mode name)
        (when found
          (return-from editor-variable value)))))
  (multiple-value-bind (value found)
      (%mode-variable-in-list (active-minor-modes buffer) name)
    (when found
      (return-from editor-variable value)))
  (multiple-value-bind (value found) (gethash name *global-editor-variables*)
    (if found value default)))

(defun (setf editor-variable) (value buffer name)
  "把 NAME 的值设成只对 BUFFER 有效。缓冲区自己的值压过模式的默认值。"
  (let ((pair (assoc name (buffer-editor-variables buffer))))
    (if pair
        (setf (cdr pair) value)
        (push (cons name value) (buffer-editor-variables buffer))))
  value)

(defun global-editor-variable (name &optional default)
  "NAME 的全局值，没有就 DEFAULT。"
  (multiple-value-bind (value found) (gethash name *global-editor-variables*)
    (if found value default)))

(defun (setf global-editor-variable) (value name)
  (setf (gethash name *global-editor-variables*) value))

;;; 缩进
;;; ====
;;;
;;; D1=A 后 line view 是只读源码视图，T7 删除了 TAB 直写缩进。MODE-INDENT-LINE
;;; 保留为扩展点（语言模式可自己实现），核心不再提供存储层直写默认实现。

(defgeneric mode-indent-line (mode buffer cursor)
  (:documentation "把 CURSOR 所在的行缩进到 MODE 认为的位置，返回缩进后的列数。"))

