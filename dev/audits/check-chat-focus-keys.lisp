;;; 审计：聊天输入框的 M-方向键应先做窗口焦点导航。
;;;
;;; 用户 2026-11-24：光标在输入框里按 M-up，提示「光标不在块里」而不是进对话区。
;;; 原因是 CHAT-INPUT-TABLE 继承 TEXT-EDITING-TABLE -> DOCUMENT-SURFACE-TABLE，
;;; 后者把 M-方向键绑成了块结构命令，盖住了 global-table 的窗口焦点命令。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-chat-focus-keys.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun meta-key-event (name)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet nil
                 :modifier-state eikonal.clim:+meta-key+
                 :key-name name))

(defun resolved-command (table key-name)
  "The command a real Meta+KEY-NAME event resolves to in TABLE, or NIL."
  (let ((command (eikonal.clim:lookup-keystroke-command-item
                  (meta-key-event key-name)
                  (eikonal.clim:find-command-table table))))
    (if (consp command) (first command) command)))

(dolist (entry '((:up . eikonal.editor.base::com-window-focus-up)
                 (:down . eikonal.editor.base::com-window-focus-down)
                 (:left . eikonal.editor.base::com-window-focus-left)
                 (:right . eikonal.editor.base::com-window-focus-right)))
  (check (format nil "输入框 M-~(~a~) 解析到窗口焦点命令" (car entry))
         (eq (resolved-command 'eikonal.editor.base::chat-input-table
                               (car entry))
             (cdr entry))
         (format nil "~s"
                 (resolved-command 'eikonal.editor.base::chat-input-table
                                   (car entry)))))

(dolist (entry '((:down . eikonal.editor.base::com-window-focus-down)
                 (:left . eikonal.editor.base::com-window-focus-left)
                 (:right . eikonal.editor.base::com-window-focus-right)))
  (check (format nil "对话区 M-~(~a~) 解析到窗口焦点命令" (car entry))
         (eq (resolved-command 'eikonal.editor.base::chat-surface-table
                               (car entry))
             (cdr entry))
         (format nil "~s"
                 (resolved-command 'eikonal.editor.base::chat-surface-table
                                   (car entry)))))

;;; 文档页面自己的块结构键不能被顺手删掉。
(check "document-surface-table 的 M-up 仍是块移动"
       (eq (resolved-command 'eikonal.editor.base::document-surface-table :up)
           'eikonal.editor.base::com-structure-move-up)
       (format nil "~s"
               (resolved-command 'eikonal.editor.base::document-surface-table
                                 :up)))

;;; 编辑区实际用的是 MAIN-DOCUMENT-SURFACE-TABLE；M-left 必须直接落到焦点命令，
;;; 不能被继承链里的前缀项吃掉（用户 2026-11-24）。
(check "编辑区 M-left 解析到窗口焦点命令"
       (eq (resolved-command
            'eikonal.editor.base::main-document-surface-table :left)
           'eikonal.editor.base::com-window-focus-left)
       (format nil "~s"
               (resolved-command
                'eikonal.editor.base::main-document-surface-table :left)))

;;; 对话区光标离开文档末尾就停跟底。否则下一片流式刷新把视图拉回底部，光标留在
;;; 旧行上看不见（用户 2026-11-24：“光标在对话框用方向键移动就消失了”）。
(defun make-transcript-pane-with-caret (index offset)
  (let* ((page (eikonal.base:document "abc" :line "def"))
         (document (eikonal.base:document-from-page page))
         (session (eikonal.editor.base::make-read-only-session document))
         (pane (make-instance
                'eikonal.editor.base::chat-transcript-surface-pane)))
    (setf (eikonal.editor.base::document-surface-session pane) session
          (eikonal.base:view-state-caret
           (eikonal.base:session-view-state session))
          (eikonal.document:make-document-position index offset)
          (eikonal.editor.base::chat-transcript-surface-follow-p pane) t)
    pane))

(let ((pane (make-transcript-pane-with-caret 0 1)))
  (eikonal.editor.base::document-surface-caret-moved pane :left)
  (check "光标离开末尾后停跟底"
         (null (eikonal.editor.base::chat-transcript-surface-follow-p pane))
         (format nil "~s"
                 (eikonal.editor.base::chat-transcript-surface-follow-p pane))))

(let ((pane (make-transcript-pane-with-caret 3 0)))
  (eikonal.editor.base::document-surface-caret-moved pane :right)
  (check "光标仍在末尾时继续跟底"
         (eikonal.editor.base::chat-transcript-surface-follow-p pane)
         (format nil "~s"
                 (eikonal.editor.base::chat-transcript-surface-follow-p pane))))

;;; 空行/装饰行的 LAYOUT-POSITION-AT 可能给 (0,0)；向下移动不能接受这种往回跳的
;;; 落点，否则会在文首一小段里循环（用户 2026-11-24）。
(let ((down (eikonal.editor.base::%document-surface-display-row-target-p
             :down
             (eikonal.document:make-document-position 1 0)
             (eikonal.document:make-document-position 0 0)))
      (up (eikonal.editor.base::%document-surface-display-row-target-p
           :up
           (eikonal.document:make-document-position 0 0)
           (eikonal.document:make-document-position 1 0))))
  (check "向下移动拒绝往回跳的落点" (null down) (format nil "~s" down))
  (check "向上移动拒绝往回跳的落点" (null up) (format nil "~s" up)))

;;; 长会话一次整段重排可能 300ms；刷新间隔必须自适应，编辑区焦点还保底 1 秒。
(check "编辑区焦点下流式刷新至少 1 秒"
       (= 1.0 (eikonal.editor.base::chat-live-refresh-interval-for-focus
               :editor t 0.321))
       (format nil "~s"
               (eikonal.editor.base::chat-live-refresh-interval-for-focus
                :editor t 0.321)))
(check "慢刷新按耗时自适应到 2 倍"
       (= 0.642 (eikonal.editor.base::chat-live-refresh-interval-for-focus
                 :chat nil 0.321))
       (format nil "~s"
               (eikonal.editor.base::chat-live-refresh-interval-for-focus
                :chat nil 0.321)))

;;; 光标基本移动：行尾不要多一按、空行要能走到（用户 2026-11-29）。
;;;
;;; 文字节点末尾与其后的换行节点是同一个**视觉**位置；以前左右各停在两种拼法上，
;;; 每个行尾都有一按不动。空行（w=0 的行）LAYOUT-POSITION-AT 给 NIL，上下移动
;;; 会整行跳过。这里只测纯位置函数与文档模型，版面那一半由探针/真窗验。
(let* ((page (eikonal.base:document "ab" :line :line "cd"))
       (document (eikonal.base:document-from-page page)))
  (flet ((right (index offset)
           (multiple-value-list
            (eikonal.editor.base::%document-surface-move-right
             document index offset)))
         (left (index offset)
           (multiple-value-list
            (eikonal.editor.base::%document-surface-move-left
             document index offset))))
    (check "行尾右移直接到下一行开头，不停在换行节点"
           (equal '(2 0) (right 0 2))
           (format nil "~s" (right 0 2)))
    (check "空行右移进入下一行"
           (equal '(3 0) (right 2 0))
           (format nil "~s" (right 2 0)))
    (check "空行左移回到上一行行尾"
           (equal '(1 0) (left 2 0))
           (format nil "~s" (left 2 0)))
    (check "换行节点上左移走进上一行（不要一按不动）"
           (equal '(0 1) (left 1 0))
           (format nil "~s" (left 1 0)))
    (check "文档末尾右移停在末尾"
           (equal '(4 0) (right 3 2))
           (format nil "~s" (right 3 2)))
    (check "文档开头左移不动"
           (equal '(0 0) (left 0 0))
           (format nil "~s" (left 0 0)))))

;;; 目标列（goal column）：只在光标还停在上一次上下移动留下的位置时有效。
;;; 左/右、打字、点击把光标挪走之后自然失效，不需要每一处显式清它。
(let ((pane (make-instance 'eikonal.editor.base::chat-input-pane))
      (at (eikonal.document:make-document-position 0 5)))
  (setf (eikonal.editor.base::document-surface-caret-goal pane) (cons at 45.0))
  (check "目标列在同一位置有效"
         (= 45.0 (eikonal.editor.base::document-surface-goal-x pane at))
         (format nil "~s" (eikonal.editor.base::document-surface-goal-x pane at)))
  (check "光标换位置后目标列失效"
         (null (eikonal.editor.base::document-surface-goal-x
                pane (eikonal.document:make-document-position 0 4)))
         (format nil "~s"
                 (eikonal.editor.base::document-surface-goal-x
                  pane (eikonal.document:make-document-position 0 4)))))

(report-audit :label "聊天输入框 M-方向键与对话区跟底")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
