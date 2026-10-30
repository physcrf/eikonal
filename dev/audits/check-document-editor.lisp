;;; 审计：可编辑 document 视图的文本编辑原语。
;;;
;;; 这里不打开窗口，只验窗口命令下面的那层：光标是 (节点下标, run 内偏移)，
;;; 一次按键替换整个 text-run 节点，写回缓冲区（缓冲区实现 document 协议）；
;;; 退格/Delete 跨节点合并、行间插入、undo/redo 都走 document 事务。
;;;
;;;   sbcl --non-interactive --load check-document-editor.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun node-kinds (buffer)
  (mapcar #'eikonal.document:node-kind
          (eikonal.document:document-nodes buffer)))

(defun insert! (buffer index offset character)
  (multiple-value-bind (new-index new-offset)
      (eikonal.editor.base:document-editor-insert-character
       buffer index offset character)
    (values new-index new-offset (text-of buffer))))

(defun backspace! (buffer index offset)
  (multiple-value-bind (new-index new-offset)
      (eikonal.editor.base:document-editor-backspace buffer index offset)
    (values new-index new-offset (text-of buffer))))

(defun delete! (buffer index offset)
  (multiple-value-bind (new-index new-offset)
      (eikonal.editor.base:document-editor-delete buffer index offset)
    (values new-index new-offset (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 1. 基本插入/退格/Delete
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (kinds (node-kinds buffer)))
  (check "缓冲区投影成 text-run"
         (equal kinds '(:text))
         (format nil "~s" kinds))
  (multiple-value-bind (index offset text)
      (insert! buffer 0 1 #\X)
    (check "在 run 中间插入字符写回缓冲区"
           (and (string= text "aXbc") (eql index 0) (eql offset 2))
           (format nil "~s ~a/~a" text index offset)))
  (multiple-value-bind (index offset text)
      (insert! buffer 0 2 #\Y)
    (check "连续插入并推进光标"
           (and (string= text "aXYbc") (eql index 0) (eql offset 3))
           (format nil "~s ~a/~a" text index offset)))
  (multiple-value-bind (index offset text)
      (backspace! buffer 0 3)
    (check "退格删掉光标前的字符"
           (and (string= text "aXbc") (eql index 0) (eql offset 2))
           (format nil "~s ~a/~a" text index offset)))
  (multiple-value-bind (index offset text)
      (delete! buffer 0 1)
    (check "Delete 删掉光标后的字符"
           (and (string= text "abc") (eql index 0) (eql offset 1))
           (format nil "~s ~a/~a" text index offset))))

;;; ---------------------------------------------------------------------------
;;; 2. 行尾插入、行间插入、撤销/重做
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "ab"))
       (count (eikonal.document:document-node-count buffer)))
  (multiple-value-bind (index offset text)
      (insert! buffer 0 2 #\Z)
    (check "在 run 末尾插入字符"
           (and (string= text "abZ") (eql index 0) (eql offset 3))
           (format nil "~s ~a/~a" text index offset)))
  (check "插入后节点数不变" (= (eikonal.document:document-node-count buffer)
                                count))
  (eikonal.document:document-undo buffer)
  (check "document-undo 还原插入" (string= (text-of buffer) "ab")
         (format nil "~s" (text-of buffer)))
  (eikonal.document:document-redo buffer)
  (check "document-redo 重放插入" (string= (text-of buffer) "abZ")
         (format nil "~s" (text-of buffer))))

(let* ((buffer (make-buffer (format nil "ab~%cd")))
       (kinds (node-kinds buffer)))
  (check "两行缓冲区投影成 text/line-break/text"
         (equal kinds '(:text :line-break :text))
         (format nil "~s" kinds))
  (multiple-value-bind (index offset text)
      (insert! buffer 1 0 #\X)
    (check "在 line-break 前插入字符接回前一个 text-run"
           (and (string= text (format nil "abX~%cd"))
                (eql index 0) (eql offset 3))
           (format nil "~s ~a/~a" text index offset)))
  (multiple-value-bind (index offset text)
      (backspace! buffer 0 3)
    (check "跨 line-break 退格删回原文本"
           (and (string= text (format nil "ab~%cd"))
                (eql index 0) (eql offset 2))
           (format nil "~s ~a/~a" text index offset))))

;;; ---------------------------------------------------------------------------
;;; 3. 光标左右移动
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer (format nil "ab~%cd"))))
  (multiple-value-bind (index offset text)
      (delete! buffer 0 2)
    (check "行尾 Delete 合并两行"
           (and (string= text "abcd") (eql index 0) (eql offset 2))
           (format nil "~s ~a/~a" text index offset)))
  (setf buffer (make-buffer (format nil "ab~%cd")))
  (multiple-value-bind (index offset text)
      (backspace! buffer 2 0)
    (check "行首 Backspace 合并两行"
           (and (string= text "abcd") (eql index 0) (eql offset 2))
           (format nil "~s ~a/~a" text index offset)))
  (setf buffer (make-buffer (format nil "ab~%cd")))
  (multiple-value-bind (index offset)
      (eikonal.editor.base:document-editor-move-right buffer 0 2)
    (check "右移越过 run 末尾到下一节点"
           (and (eql index 1) (eql offset 0))
           (format nil "~a/~a" index offset)))
  (multiple-value-bind (index offset)
      (eikonal.editor.base:document-editor-move-left buffer 1 0)
    (check "左移越过节点边界回到上一 run 末尾"
           (and (eql index 0) (eql offset 2))
           (format nil "~a/~a" index offset))))

(report-audit :label "检查")
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
