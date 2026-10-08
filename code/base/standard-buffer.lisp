;;; STANDARD-BUFFER：把 Cluffer 标准缓冲区与编辑、搜索、装饰、模式的 mixin 组合起来的
;;; 具体缓冲区类。另定义 MAKE-EMPTY-STANDARD-BUFFER 和从字符流填充的
;;; FILL-BUFFER-FROM-STREAM 方法。
(cl:in-package #:eikonal.base)

;;; A STANDARD-BUFFER is a buffer that is restricted to contain a
;;; Cluffer buffer.

(defclass standard-buffer (edit.search:search-state-mixin
                           edit:multiple-site-mixin
                           edit:site-mixin
                           eikonal.cluffer.standard.buffer:buffer
                           decorated-buffer-mixin
                           ;; 撤销/重做历史跟着缓冲区走（见 UNDO.LISP）。
                           undoable-buffer-mixin
                           ;; 缓冲区自己记着处于哪个模式（见 MODE.LISP）。
                           mode-mixin
                           buffer)
  ())

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Function MAKE-EMPTY-STANDARD-BUFFER.

(defun make-empty-standard-buffer ()
  (let* ((line (make-instance 'eikonal.cluffer.standard.line::closed-line :first-line-p t :last-line-p t))
         (buffer (make-instance 'standard-buffer :initial-line line)))
    buffer))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on FILL-BUFFER-FROM-STREAM.

(defmethod fill-buffer-from-stream ((cursor eikonal.cluffer:cursor) stream)
  (loop for char = (read-char stream nil nil)
        until (null char)
        do (edit::insert-item cursor char)))
