;;;; chat-list-fold.lisp --- `*Chats*` 的折叠（org 那样：TAB 展开/收起一条）。
;;;;
;;;; 用户 2026-11-16：清单该是**可折叠列表**，TAB 是展开/收起，不是换范围。原来的清单
;;;; 一条一行，看不见那条对话里到底说过什么；想看就得先打开它、再回来。折叠把「最近说
;;;; 了什么」摊在清单里，收起来又只是一行标题，扫一眼还是十几条。
;;;;
;;;; 状态记在缓冲区局部变量 `:CHATS-EXPANDED`（存**展开**的那些，缺省全收着 —— org 的
;;;; overview）：折叠是显示状态，不进会话、不进磁盘。键用会话的 `:ID`（落盘的那个），
;;;; 所以重画、换范围之后仍然对得上。

(cl:in-package #:eikonal.editor.base)

(defparameter +chats-fold-message-limit+ 8
  "展开一条对话时最多铺几行消息（取**最后**几条：最近说了什么才是要看的那部分）。")

(defparameter +chats-fold-line-width+ 68
  "展开出来的每条消息最多占多少列（超出用 `…` 截断，汉字算 2 列）。")

(defun chats-fold-key (session)
  "折叠状态用的键：会话落盘的 `:ID`；没有就退回对象本身（临时会话）。"
  (or (eikonal.chat:chat-session-id session) session))

(defun chats-expanded-keys (buffer)
  (base:buffer-local-value buffer :chats-expanded '()))

(defun chats-expanded-p (buffer session)
  "这条对话现在是展开的吗（缺省收着 —— 清单默认是 overview）。"
  (member (chats-fold-key session) (chats-expanded-keys buffer) :test #'equal))

(defun chats-set-expanded (buffer session expanded-p)
  "把一条对话设成展开/收起，返回是否真的变了。"
  (let ((key (chats-fold-key session))
        (keys (chats-expanded-keys buffer)))
    (cond
      (expanded-p
       (unless (member key keys :test #'equal)
         (setf (base:buffer-local-value buffer :chats-expanded)
               (cons key keys))
         t))
      ((member key keys :test #'equal)
       (setf (base:buffer-local-value buffer :chats-expanded)
             (remove key keys :test #'equal))
       t))))

(defun chats-flip-fold (buffer session)
  "TAB：这条收起 ↔ 展开。（名字避开 CHATS-TOGGLE-FOLD：那是给 M-x 的用户命令包装。）"
  (chats-set-expanded buffer session (not (chats-expanded-p buffer session))))

(defun chats-any-expanded-p (buffer)
  (and (chats-expanded-keys buffer) t))

(defun chats-elide (text width)
  "按显示列宽（汉字 2 列）把 TEXT 压到 WIDTH 列以内，超出的地方换成 `…`。"
  (let ((out (make-string-output-stream))
        (used 0)
        (clipped nil))
    (loop for char across text
          for cost = (if (> (char-code char) #x2E80) 2 1)
          do (if (> (+ used cost) (1- width))
                 (progn (setf clipped t) (return))
                 (progn (write-char char out) (incf used cost))))
    (let ((text (get-output-stream-string out)))
      (if clipped (concatenate 'string text "…") text))))

(defun chats-first-line (text)
  "多行文本的第一行（清单里一条消息只占一行）。"
  (let ((end (position #\Newline text)))
    (string-trim '(#\Space #\Tab #\Return)
                 (if end (subseq text 0 end) text))))

(defun chats-message-role-label (message)
  "消息是谁说的：`you` / `me` / `sys`；工具调用与结果带上角色名。"
  (case (eikonal.chat:chat-message-role message)
    (:user "you")
    (:assistant "me")
    (:system "sys")
    (t "·")))

(defun chats-message-preview-line (message)
  "一条消息在清单里的样子：`      you  <首行，截断>`。"
  (let* ((text (or (eikonal.chat:chat-message-text message) ""))
         (line (chats-first-line text)))
    (when (zerop (length line))
      (setf line
            (case (eikonal.chat:chat-message-kind message)
              (:tool-call "（调用工具）")
              (:tool-result "（工具结果）")
              (:reasoning "（思考）")
              (t "（空）"))))
    (format nil "      ~a  ~a"
            (chats-message-role-label message)
            (chats-elide line +chats-fold-line-width+))))

(defun chats-message-preview-lines (messages)
  "取最后 LIMIT 条消息做预览；前面还有剩的话先放一行说明。"
  (let* ((count (length messages))
         (tail (if (> count +chats-fold-message-limit+)
                   (last messages +chats-fold-message-limit+)
                   messages)))
    (when messages
      (append (when (> count (length tail))
                (list (format nil "      …（前面还有 ~d 条）"
                              (- count (length tail)))))
              (mapcar #'chats-message-preview-line tail)))))

(defun chats-child-lines (session)
  "展开一条对话时的子行：它最近说过的话（缩进 4 格，收在标题下面）。"
  (chats-message-preview-lines
   (eikonal.chat:chat-session-messages session)))

(defun chats-goto-line (pane line)
  "把光标放到第 LINE 行（0 起）：按版面把「行」换成文档位置，再走
`DOCUMENT-SURFACE-GOTO-POSITION`（它同时搬 view state 光标和 buffer 的 point）。

**不能只改 buffer 的 point**：清单的光标归窗格，方向键从窗格光标走，改了 point 光标不动
（用户 2026-11-16 报「按 ↓ 在一条对话里打转」时查到的同一个病根）。"
  (let* ((layout (document-surface-layout pane))
         (lines (and layout (eikonal.typesetting:layout-lines layout))))
    (when (and layout lines (>= line 0) (< line (length lines)))
      (let ((row (aref lines line)))
        (multiple-value-bind (index offset)
            (eikonal.typesetting:layout-position-at
             layout
             (eikonal.typesetting:box-x row)
             (+ (eikonal.typesetting:line-box-y row)
                (/ (eikonal.typesetting:box-height row) 2)))
          (when index
            (document-surface-goto-position
             pane (eikonal.document:make-document-position index offset))))))))

(defun chats-heading-line (buffer direction)
  "上一条 / 下一条**对话**的行号：跳过展开出来的子行（清单是用来选对话的，↓ 不该
钻到某一条的正文里）。没有就 NIL。"
  (let* ((line (or (current-line-number buffer) 0))
         (headings (base:buffer-local-value buffer :chats-heading-lines '())))
    (if (eq direction :down)
        (find-if (lambda (heading) (> heading line)) headings)
        (car (last (remove-if (lambda (heading) (>= heading line)) headings))))))

(defun chats-move-heading (&optional (direction :down))
  "↑/↓：在对话之间走，不走进展开出来的子行。"
  ;; 缓冲区**从编辑窗格取**：`CURRENT-BUFFER` 有时给的是焦点那一块（聊天输入框），
  ;; 拿它去查清单的行表当然查不到（命令于是「按了没反应」）。
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (and (typep frame 'eikonal) (editor-window frame)))
         (buffer (and pane (buffer-of-pane pane))))
    (when (and buffer pane (chats-buffer-p buffer))
      (let ((target (chats-heading-line buffer direction)))
        (when target
          (chats-goto-line pane target))))))

(defun chats-toggle-fold-current (&optional (buffer (current-buffer)))
  "TAB：展开/收起光标那条对话。"
  (let ((session (chats-current-session buffer)))
    (cond
      ((null session) (chats-message "这一行不是对话（表头或空清单提示）"))
      (t (chats-flip-fold buffer session)
         (chats-render buffer)
         (chats-message "~a：~a"
                        (if (chats-expanded-p buffer session) "展开" "收起")
                        (eikonal.chat:chat-session-display-title session))))))

(defun chats-fold-all-current (&optional (buffer (current-buffer)))
  "S-TAB：全收 ↔ 全展开（org 的 overview / all）。"
  (let ((sessions (chats-sessions buffer)))
    (if (chats-any-expanded-p buffer)
        (progn (setf (base:buffer-local-value buffer :chats-expanded) nil)
               (chats-render buffer)
               (chats-message "全部收起"))
        (progn (setf (base:buffer-local-value buffer :chats-expanded)
                     (mapcar #'chats-fold-key sessions))
               (chats-render buffer)
               (chats-message "全部展开（~d 条）" (length sessions))))))

(defun chats-repaint-pane (&optional (frame eikonal.clim:*application-frame*))
  "让显示清单的窗格整块重画一次。

折叠/换范围会改变行数，而 surfaces 的增量重画按「行」对齐：只重画变化区的话，旧行会
留在新行之间（用户 2026-11-16 报「换数据时中间出现了显示错误」）。清单是只读小列表，
整块重画最省心。"
  (let ((pane (and (typep frame 'eikonal) (editor-window frame))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (with-noted-errors ("chats-repaint-pane:31")
        (document-surface-invalidate-layout pane)
        (document-surface-refresh pane)))))
