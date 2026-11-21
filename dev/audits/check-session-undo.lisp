;;; 审计：document session 的撤销归属与连续打字合并。
;;;
;;; 验的是三件容易在"每 session 一个本地栈"的实现里坏掉的事：
;;;
;;;   * **一条命令里多次 SESSION-EDIT**：整条命令只产生一个撤销条目，撤完之后还能
;;;     继续撤更早的命令（旧实现会把同一条事务在本地栈里压多次，第二条 C-_ 就卡住）；
;;;   * **连续打字合并**：三个打字命令（line view / document surface / 聊天输入框）
;;;     都算合并命令，一条 C-_ 撤掉整个词，而不是一个字；
;;;   * **跨 session 保护**：同一个 buffer 上另一个 session 的最新编辑，本 session
;;;     不能越过它撤销（撤销归属记在 document 事务上）。
;;;
;;;   sbcl --non-interactive --load check-session-undo.lisp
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
    (eikonal.text.editing:move-cursor-to-line
     point (1- (eikonal.text.editing:buffer-line-count buffer)) :end)
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun text-of (buffer) (eikonal.base:buffer-text buffer))

(defun edit (session text)
  "在当前 session 光标处插入 TEXT（走 SESSION-EDIT，和命令层同一条路）。"
  (eikonal.base:session-edit
   session :insert-text
   :range (let ((caret (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state session))))
            (eikonal.document:make-document-range caret caret))
   :nodes text))

(defun run-command (buffer thunk &key amalgamate)
  "模拟 GUI 的 EXECUTE-FRAME-COMMAND：命令级 document 事务 + 打字合并开关。"
  (eikonal.document:call-with-document-command-transaction
   buffer thunk :amalgamate amalgamate))

(defun undo-depth (buffer)
  "撤销条目数；所有存储都是 document（DS1 P4 起没有第二套后端）。"
  (length (eikonal.document::%simple-undo-stack buffer)))

;;; ---------------------------------------------------------------------------
;;; 1. 一条命令里两次编辑：一个条目，撤完还能继续撤
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer ""))
       (session (eikonal.base:make-buffer-document-session buffer :mode nil)))
  (run-command buffer (lambda () (edit session "a")))
  (run-command buffer (lambda () (edit session "b") (edit session "c")))
  (check "一条命令两次编辑只产生一个撤销条目"
         (= 2 (undo-depth buffer))
         (format nil "~d" (undo-depth buffer)))
  (check "第一次撤销回到第一条命令之后"
         (and (eikonal.base:session-undo session)
              (string= "a" (text-of buffer)))
         (text-of buffer))
  (check "第二次撤销继续撤更早的命令（不被残留条目卡住）"
         (and (eikonal.base:session-undo session)
              (string= "" (text-of buffer)))
         (text-of buffer))
  (check "撤到底之后再撤给 NIL"
         (null (eikonal.base:session-undo session))))

;;; ---------------------------------------------------------------------------
;;; 2. 连续打字合并：两个打字命令都要认
;;; ---------------------------------------------------------------------------

(dolist (command '((eikonal.editor.base::com-insert-item #\a)
                   (eikonal.editor.base::com-document-editor-insert #\a)))
  (check (format nil "~a 是合并命令" (first command))
         (eikonal.editor.base::undo-amalgamating-command-p command)))

(check "换行不是合并命令"
       (not (eikonal.editor.base::undo-amalgamating-command-p
             '(eikonal.editor.base::com-document-editor-insert #\Newline))))

(let* ((buffer (make-buffer ""))
       (session (eikonal.base:make-buffer-document-session buffer :mode nil)))
  (dolist (character '("h" "e" "l" "l" "o"))
    (run-command buffer (lambda () (edit session character)) :amalgamate t))
  (check "连续打字合并成一条撤销历史"
         (= 1 (undo-depth buffer))
         (format nil "~d" (undo-depth buffer)))
  (check "一次撤销撤掉整个词"
         (and (eikonal.base:session-undo session)
              (string= "" (text-of buffer)))
         (text-of buffer)))

;;; ---------------------------------------------------------------------------
;;; 3. 跨 session 保护：只撤自己的栈顶
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer ""))
       (s1 (eikonal.base:make-buffer-document-session buffer :mode nil))
       (s2 (eikonal.base:make-buffer-document-session buffer :mode nil)))
  (run-command buffer (lambda () (edit s1 "one")))
  (run-command buffer (lambda () (edit s2 "two")))
  (check "别的 session 最新编辑在上面时，本 session 不能撤"
         (null (eikonal.base:session-undo s1)))
  (check "栈顶属于本 session 时可以撤"
         (eikonal.base:session-undo s2))
  (check "撤掉 s2 之后 s1 可以撤自己那条"
         (and (eikonal.base:session-undo s1)
              (string= "" (text-of buffer)))
         (text-of buffer))
  (check "重做仍然只认自己的事务"
         (and (eikonal.base:session-redo s1)
              (string= "one" (text-of buffer)))
         (text-of buffer)))

;;; ---------------------------------------------------------------------------
;;; 4. 命令层写路径（agent 的 EDITOR-EDIT）也要记成 session 的
;;;
;;; 2026-11-21：EDITOR-APPLY-EDIT 用 CALL-WITH-DOCUMENT-COMMAND-TRANSACTION
;;; 开事务却没给 owner，条目进了 document 栈但 SESSION-UNDO 拒撤 —— C-_ 对
;;; agent 的改动像没反应，还会挡住更早的条目。
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session buffer :mode nil)))
  (eikonal.document:call-with-document-command-transaction
   buffer
   (lambda ()
     (eikonal.document:document-insert
      buffer (eikonal.document:make-document-position 0 0)
      (list (eikonal.document:make-text-run "X"))))
   :commit-on-error nil
   :owner session)
  (check "命令事务带 owner 时 session-undo 能撤（EDITOR-EDIT 路径）"
         (and (eikonal.base:session-undo session)
              (string= "abc" (text-of buffer)))
         (text-of buffer)))

;; 没有 owner 的命令事务仍然不被 session 撤销：这是「别的窗格/脚本改的，
;; 本 session 不越过它」的保护，不是漏。
(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session buffer :mode nil)))
  (run-command buffer
               (lambda ()
                 (eikonal.document:document-insert
                  buffer (eikonal.document:make-document-position 0 0)
                  (list (eikonal.document:make-text-run "Y")))))
  (check "没有 owner 的命令事务不被 session 撤销"
         (null (eikonal.base:session-undo session))
         (text-of buffer)))

;; :TOOL 事务：agent 改的是「打开着但当前没显示」的 buffer，没有活 session 可归属。
;; 它仍要能被同一 document 的 session 撤销，否则会卡在栈顶挡住更早的历史。
(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session buffer :mode nil)))
  (eikonal.document:call-with-document-command-transaction
   buffer
   (lambda ()
     (eikonal.document:document-insert
      buffer (eikonal.document:make-document-position 0 0)
      (list (eikonal.document:make-text-run "Z"))))
   :commit-on-error nil
   :owner :tool)
  (check ":tool 事务由同一 document 的 session 撤销（agent 改非当前页）"
         (and (eikonal.base:session-undo session)
              (string= "abc" (text-of buffer)))
         (text-of buffer)))

;; agent edit 的事务同时要记下**编辑后**的 caret：SESSION-REDO 用它恢复光标。
;; 2026-11-21 之前这里读的是 view-state 里的旧值，undo+redo 会把光标放回编辑前。
(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session buffer :mode nil))
       (state (eikonal.base:session-view-state session)))
  (setf (eikonal.base:view-state-caret state)
        (eikonal.document:make-document-position 0 1))
  (eikonal.editor.base::editor-apply-edit
   buffer (eikonal.document:document-revision buffer)
   (list (list :op :insert :at (cons 0 0) :text "XY"))
   :session session)
  (let* ((transaction
           (eikonal.document:document-top-undo-transaction buffer))
         (after (and transaction
                     (eikonal.document:document-transaction-caret-after
                      transaction)))
         (caret (eikonal.base:view-state-caret state)))
    ;; 文本缓冲区把 "XY" 插进同一行：caret 从 (0 1) 移到 (0 3)，不是回到 (0 1)。
    (check "agent edit 的 caret-after 是编辑后位置"
           (and after caret
                (= (eikonal.document:document-position-index after)
                   (eikonal.document:document-position-index caret))
                (= (eikonal.document:document-position-offset after)
                   (eikonal.document:document-position-offset caret))
                (= 3 (eikonal.document:document-position-offset after)))
           (format nil "after=~s caret=~s" after caret))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(unless (report-audit :label "session 撤销检查")
  (uiop:quit 1))
(format t "~&@@@ SESSION-UNDO-OK~%")
(finish-output)
(uiop:quit 0)
