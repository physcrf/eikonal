;;; 审计 13：撤销/重做（目标 A：document 事务是唯一历史）。
;;;
;;; 验证：
;;;   * 一条命令里的多次编辑 = 一个 document 撤销条目；
;;;   * 连续打字（:AMALGAMATE T）合并成一条，非打字命令另起一条；
;;;   * 一次命令里的拆行/合行能被撤销/重做；
;;;   * 装饰（annotation）跟着事务快照一起回退；
;;;   * 撤销回到落盘那份时，BUFFER-MODIFIED-P 又变回「没改」；
;;;   * 撤销之后的新编辑让重做历史作废；
;;;   * 命令之外的原始编辑没有 document 事务，因此没有第二套 Cluffer 历史；
;;;   * 历史条数上限；两块缓冲区互不影响；
;;;   * COM-UNDO / COM-REDO 的按键与「哪些命令算打字」。
;;;
;;;   sbcl --non-interactive --load check-undo.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-buffer (&optional (text ""))
  (let* ((buffer (eikonal.base:make-text-buffer-from-string text))
         (point (eikonal.text.editing:point buffer)))
    ;; 与 fill-buffer-from-stream 的读入语义一致：点落在正文末尾。
    (eikonal.text.editing:move-cursor-to-line
     point (1- (eikonal.text.editing:buffer-line-count buffer)) :end)
    ;; 读进来的不是编辑；清掉，免得测试之间互相影响。
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun spans (buffer)
  (mapcar (lambda (decoration)
            (list (eikonal.base:decoration-start-line decoration)
                  (eikonal.base:decoration-start-column decoration)
                  (eikonal.base:decoration-end-line decoration)
                  (eikonal.base:decoration-end-column decoration)))
          (eikonal.base:buffer-decorations buffer)))

(defun undo-depth (buffer)
  (if (typep buffer 'eikonal.document:document)
      (length (eikonal.document::%simple-undo-stack buffer))
      (length (eikonal.base::buffer-document-undo-stack buffer))))

(defun redo-depth (buffer)
  (if (typep buffer 'eikonal.document:document)
      (length (eikonal.document::%simple-redo-stack buffer))
      (length (eikonal.base::buffer-document-redo-stack buffer))))

(defun end-pos (buffer)
  (eikonal.document:document-end-position buffer))

(defun insert-text (buffer text &optional position)
  (eikonal.document:document-insert
   buffer (or position (end-pos buffer))
   (list (eikonal.document:make-text-run text))))

(defun insert-break (buffer &optional position)
  (eikonal.document:document-insert
   buffer (or position (end-pos buffer))
   (list (eikonal.document:make-line-break))))

(defun run-command (buffer thunk &key amalgamate)
  "模拟 GUI.LISP 的 EXECUTE-FRAME-COMMAND：命令边界 = document 事务边界。"
  (eikonal.document:call-with-document-command-transaction
   buffer thunk :amalgamate amalgamate))

;;; ---------------------------------------------------------------------------
;;; 1. 一条命令里的多次编辑 = 一个撤销条目
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "")))
  (run-command buffer (lambda () (insert-text buffer "a") (insert-text buffer "b")))
  (check "一条命令两次编辑：一个撤销条目" (= (undo-depth buffer) 1)
         (format nil "~a" (undo-depth buffer)))
  (check "撤销撤掉整条命令" (and (eikonal.document:document-undo buffer)
                                (string= (text-of buffer) ""))
         (format nil "~s" (text-of buffer)))
  (check "重做恢复整条命令" (and (eikonal.document:document-redo buffer)
                                (string= (text-of buffer) "ab"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 2. 两条命令：撤销/重做按命令逐步走
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "")))
  (run-command buffer (lambda () (insert-text buffer "a")))
  (run-command buffer (lambda () (insert-text buffer "b")))
  (check "两条命令两个条目" (= (undo-depth buffer) 2))
  (eikonal.document:document-undo buffer)
  (check "撤一次只剩 a" (string= (text-of buffer) "a") (text-of buffer))
  (eikonal.document:document-undo buffer)
  (check "撤两次清空" (string= (text-of buffer) "") (text-of buffer))
  (eikonal.document:document-redo buffer)
  (check "重做一次回到 a" (string= (text-of buffer) "a") (text-of buffer))
  (eikonal.document:document-redo buffer)
  (check "重做两次回到 ab" (string= (text-of buffer) "ab") (text-of buffer))
  (check "重做到头给 NIL" (null (eikonal.document:document-redo buffer))))

;;; ---------------------------------------------------------------------------
;;; 3. 连续打字合并；非打字命令另起一条
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "")))
  (run-command buffer (lambda () (insert-text buffer "a")) :amalgamate t)
  (run-command buffer (lambda () (insert-text buffer "b")) :amalgamate t)
  (check "连续打字合并成一个条目" (= (undo-depth buffer) 1)
         (format nil "~a" (undo-depth buffer)))
  (eikonal.document:document-undo buffer)
  (check "一次撤销撤掉整个词" (string= (text-of buffer) "") (text-of buffer)))

(let ((buffer (make-buffer "")))
  (run-command buffer (lambda () (insert-text buffer "a")) :amalgamate t)
  (run-command buffer (lambda () (insert-break buffer)))
  (check "换行另起一个条目" (= (undo-depth buffer) 2)
         (format nil "~a" (undo-depth buffer)))
  (eikonal.document:document-undo buffer)
  (check "先撤换行" (string= (text-of buffer) "a") (text-of buffer))
  (eikonal.document:document-undo buffer)
  (check "再撤打字" (string= (text-of buffer) "") (text-of buffer)))

;;; ---------------------------------------------------------------------------
;;; 4. 拆行/合行在一条命令里也能回退
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "")))
  (run-command buffer
               (lambda ()
                 (insert-text buffer "ab")
                 (insert-break buffer)
                 (insert-text buffer "cd")))
  (check "命令里拆了行" (string= (text-of buffer) (format nil "ab~%cd"))
         (format nil "~s" (text-of buffer)))
  (eikonal.document:document-undo buffer)
  (check "撤销拆行回到空" (string= (text-of buffer) "") (text-of buffer))
  (eikonal.document:document-redo buffer)
  (check "重做拆行" (string= (text-of buffer) (format nil "ab~%cd"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 5. 装饰跟着事务快照一起回退
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (check "起点没有装饰" (null (spans buffer)))
  (run-command buffer
               (lambda ()
                 (eikonal.base:add-decoration buffer 0 0 0 2 '(:ink :red))))
  (check "命令后有装饰" (equal (spans buffer) '((0 0 0 2)))
         (format nil "~s" (spans buffer)))
  (eikonal.document:document-undo buffer)
  (check "撤销清掉装饰" (null (spans buffer)) (format nil "~s" (spans buffer)))
  (eikonal.document:document-redo buffer)
  (check "重做恢复装饰" (equal (spans buffer) '((0 0 0 2)))
         (format nil "~s" (spans buffer))))

;;; ---------------------------------------------------------------------------
;;; 6. 改没改是比出来的
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (eikonal.base:note-buffer-saved buffer)
  (check "刚记完盘上那份 -> 没改"
         (not (eikonal.base:buffer-modified-p buffer)))
  (run-command buffer (lambda () (insert-text buffer "d")))
  (check "改一下 -> 改了" (eikonal.base:buffer-modified-p buffer))
  (eikonal.document:document-undo buffer)
  (check "撤销回去 -> 又算没改"
         (not (eikonal.base:buffer-modified-p buffer)))
  (check "文本也回来了" (string= (text-of buffer) "abc")))

;;; ---------------------------------------------------------------------------
;;; 7. 撤销之后的新编辑让重做历史作废
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (run-command buffer (lambda () (insert-text buffer "d")))
  (eikonal.document:document-undo buffer)
  (check "撤销后有得重做" (= (redo-depth buffer) 1)
         (format nil "~a" (redo-depth buffer)))
  (run-command buffer (lambda () (insert-text buffer "Z")))
  (check "新编辑让重做历史作废"
         (null (eikonal.document:document-redo buffer)))
  (check "重做栈空了" (zerop (redo-depth buffer))
         (format nil "~a" (redo-depth buffer)))
  (check "文本是 abcZ" (string= (text-of buffer) "abcZ") (text-of buffer)))

;;; ---------------------------------------------------------------------------
;;; 8. 命令之外的直接编辑是一个 document 事务（一条撤销）
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) #\Z)
  (check "原始编辑确实改了文本" (string= (text-of buffer) "abcZ"))
  (check "原始编辑留下一条 document 撤销" (= (undo-depth buffer) 1)
         (format nil "~d" (undo-depth buffer)))
  (check "撤销原始编辑回到 abc"
         (progn (eikonal.document:document-undo buffer)
                (string= (text-of buffer) "abc"))
         (text-of buffer)))

;;; ---------------------------------------------------------------------------
;;; 9. 历史条数上限
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer ""))
      (eikonal.document:+document-undo-limit+ 2))
  (dolist (text '("a" "b" "c"))
    (run-command buffer (lambda () (insert-text buffer text))))
  (check "三次命令、上限 2：只留 2 条" (= (undo-depth buffer) 2)
         (format nil "~a" (undo-depth buffer)))
  (eikonal.document:document-undo buffer)
  (eikonal.document:document-undo buffer)
  (check "撤两条回到 a" (string= (text-of buffer) "a") (text-of buffer))
  (check "丢掉的旧历史撤不回来" (null (eikonal.document:document-undo buffer))))

;;; ---------------------------------------------------------------------------
;;; 10. 历史跟着缓冲区走
;;; ---------------------------------------------------------------------------

(let ((one (make-buffer "one"))
      (two (make-buffer "two")))
  (run-command one (lambda () (insert-text one "1")))
  (run-command two (lambda () (insert-text two "2")))
  (eikonal.document:document-undo one)
  (check "撤一块不动另一块"
         (and (string= (text-of one) "one")
              (string= (text-of two) "two2"))
         (format nil "~s / ~s" (text-of one) (text-of two)))
  (eikonal.document:document-undo two)
  (check "另一块自己也撤得掉" (string= (text-of two) "two"))
  (check "撤光了给 NIL" (null (eikonal.document:document-undo two))))

;;; ---------------------------------------------------------------------------
;;; 11. 命令层：按键绑定与「哪些命令算打字」
;;; ---------------------------------------------------------------------------

(defun find-gesture-item (table char &rest modifiers)
  (block nil
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (name gesture item)
       (declare (ignore name))
       (when (and (eql (car gesture) char)
                  (eql (apply #'eikonal.clim:make-modifier-state (cdr gesture))
                       (apply #'eikonal.clim:make-modifier-state modifiers)))
         (return item)))
     table)))

(defun bound-command (table char &rest modifiers)
  (let ((item (apply #'find-gesture-item table char modifiers)))
    (when item
      (case (eikonal.clim:command-menu-item-type item)
        (:menu (eikonal.clim:find-command-table
                (eikonal.clim:command-menu-item-value item)))
        (:command (eikonal.clim:command-menu-item-value item))
        (otherwise nil)))))

(let* ((table (eikonal.clim:find-command-table 'eikonal.editor.base::global-table))
       (fundamental (eikonal.clim:find-command-table
                     'eikonal.editor.base:fundamental-table))
       (prefix (bound-command table #\x :control))
       (undo (list 'eikonal.editor.base::undo))
       (redo (list 'eikonal.editor.base::redo)))
  (check "编辑区那张表继承 global-table"
         (member table (eikonal.clim:command-table-inherit-from fundamental))
         (format nil "~s" (eikonal.clim:command-table-inherit-from fundamental)))
  (check "C-_ 绑到 undo" (equal (bound-command table #\_ :control) undo)
         (format nil "~s" (bound-command table #\_ :control)))
  (check "C-/ 绑到 undo" (equal (bound-command table #\/ :control) undo)
         (format nil "~s" (bound-command table #\/ :control)))
  (check "C-x 是前缀命令表" (typep prefix 'eikonal.clim:command-table)
         (format nil "~s" prefix))
  (check "C-x u 绑到 undo" (equal (and prefix (bound-command prefix #\u)) undo)
         (format nil "~s" (and prefix (bound-command prefix #\u))))
  (check "C-? 绑到 redo" (equal (bound-command table #\? :control) redo)
         (format nil "~s" (bound-command table #\? :control))))

(check "打字的命令算合并（普通字符）"
       (eikonal.editor.base::undo-amalgamating-command-p
        (list 'eikonal.editor.base::com-insert-item #\a)))
(check "换行的 command 不算合并"
       (not (eikonal.editor.base::undo-amalgamating-command-p
             (list 'eikonal.editor.base::com-insert-item #\Newline))))
(check "删除命令不算合并"
       (not (eikonal.editor.base::undo-amalgamating-command-p
             '(eikonal.editor.base::com-delete-item))))

(unless (report-audit :label "撤销/重做检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ UNDO-OK~%")
(finish-output)
