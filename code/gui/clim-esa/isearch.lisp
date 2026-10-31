;;; isearch.lisp --- 字面量增量搜索（C-s / C-r），仿 Emacs。
;;;
;;; 两个入口：
;;;
;;;   * 普通文本窗格（编辑区、输入框里有字）：在当前缓冲区里做增量搜索，光标跟着匹配走；
;;;   * 聊天输入框为空（或焦点已经在对话面板上）：搜索**对话历史**的可见行，命中就把
;;;     对话面板的光标/页偏移挪到那一行。输入框里的字不动，查询只显示在迷你缓冲。
;;;
;;; 交互按 Emacs 的字面量 isearch：
;;;
;;;   字符        接到查询后面，立即重搜
;;;   Backspace   删掉查询最后一个字符，从搜索起点重搜
;;;   C-s / C-r   下一个 / 上一个匹配（方向按当前这次搜索）
;;;   Return      接受，光标留在匹配处
;;;   C-g / Esc   取消，光标/焦点/页偏移回到开始搜索前
;;;
;;; 只用 `READ-GESTURE` 在命令线程上读键：这与 READ-MINIBUFFER-LINE 是同一套约定，
;;; 不能另起线程（键是整个 frame 共享的那串事件）。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 公共小工具
;;; ---------------------------------------------------------------------------

(defun isearch-pane (frame)
  "这次搜索从哪个窗格读键：输入框 / 对话面板 / 当前编辑窗格。"
  (cond ((and (frame-chat-input-active frame)
              (frame-chat-input frame))
         (frame-chat-input frame))
        ((and (frame-chat-transcript-active frame)
              (frame-chat-transcript-surface-pane frame))
         (frame-chat-transcript-surface-pane frame))
        (t (frame:present-window frame))))

(defun isearch-control-key-p (raw char)
  "RAW 是不是带 Control 的 CHAR。

真键盘上 READ-GESTURE 交出来的是事件对象；合成按键有时是字符。字符手势没有修饰键
信息，所以只对事件对象判 Control。"
  (and (characterp (gesture-character raw))
       (char-equal (gesture-character raw) char)
       (typep raw 'eikonal.clim:keyboard-event)
       (logtest (eikonal.clim:event-modifier-state raw)
                (eikonal.clim:make-modifier-state :control))))

(defun isearch-printable-p (raw)
  "RAW 是不是可以接进查询的可打印字符。"
  (let ((char (gesture-character raw)))
    (and (characterp char)
         (graphic-char-p char)
         (not (isearch-control-key-p raw #\s))
         (not (isearch-control-key-p raw #\r)))))

(defun isearch-gesture-char-p (raw char)
  "RAW 的字符是不是 CHAR（不分大小写）。"
  (let ((actual (gesture-character raw)))
    (and (characterp actual) (char-equal actual char))))

(defun isearch-text-offset (text line column)
  "TEXT 里 (LINE, COLUMN) 的绝对字符偏移；行/列都夹在合法范围里。"
  (let ((line (max 0 line))
        (column (max 0 column)))
    (loop with current-line = 0
          with offset = 0
          for char across text
          do (cond ((= current-line line)
                    (return (+ offset column)))
                   ((char= char #\Newline)
                    (incf current-line)
                    (incf offset))
                   (t
                    (incf offset)))
          finally (return (min offset (+ (length text) column))))))

(defun isearch-offset-line-column (text offset)
  "TEXT 里绝对偏移 OFFSET 对应的 (LINE, COLUMN)。"
  (let ((line 0)
        (column 0))
    (loop for index below (min offset (length text))
          for char = (char text index)
          do (if (char= char #\Newline)
                 (progn (incf line) (setf column 0))
                 (incf column)))
    (values line column)))

(defun isearch-search-forward (text query start)
  "从 START 起找 QUERY，找不着就从 0 回绕；返回绝对偏移或 NIL。"
  (or (search query text :start2 start :test #'char-equal)
      (and (plusp start) (search query text :end2 start :test #'char-equal))))

(defun isearch-search-backward (text query start)
  "在 START 之前找 QUERY 最后出现的位置；找不着就从末尾回绕。"
  (let ((best nil))
    (loop for next = (search query text :start2 0 :end2 start :test #'char-equal)
          then (search query text :start2 (1+ next) :end2 start :test #'char-equal)
          while next
          do (setf best next))
    (or best
        (let ((best nil))
          (loop for next = (search query text :test #'char-equal)
                then (search query text :start2 (1+ next) :test #'char-equal)
                while next
                do (setf best next))
          best))))

;;; ---------------------------------------------------------------------------
;;; 普通缓冲区
;;; ---------------------------------------------------------------------------

(defun isearch-clear-highlight (buffer)
  (when buffer
    (base:remove-decorations-with-tag buffer :isearch)))

(defun isearch-highlight-match (buffer text offset length)
  "给当前匹配加一条 :FACE :ISEARCH 的装饰；没有匹配就清掉。"
  (isearch-clear-highlight buffer)
  (when (and buffer (plusp length))
    (multiple-value-bind (start-line start-column)
        (isearch-offset-line-column text offset)
      (multiple-value-bind (end-line end-column)
          (isearch-offset-line-column text (+ offset length))
        (base:add-decoration buffer start-line start-column end-line end-column
                             (list :face :isearch :tag :isearch))))))

(defun isearch-buffer (frame direction)
  "在 FRAME 当前文本窗格的缓冲区里做一次增量搜索。"
  (let* ((pane (isearch-pane frame))
         (buffer (and (typep pane 'document-surface-pane)
                      (buffer-of-pane pane))))
    (unless buffer
      (eikonal.clim:beep)
      (return-from isearch-buffer nil))
    (let* ((point (edit:point buffer))
           (text (base:buffer-text buffer))
           (original-line (eikonal.cluffer:line-number point))
           (original-column (eikonal.cluffer:cursor-position point))
           (origin (isearch-text-offset text original-line original-column))
           (query "")
           (last-match nil))
      (flet ((refresh (&optional (done nil))
               (mini:display-message
                "I-search~:[ forward~; backward~]: ~a~:[~; (done)~]~@[ [no match]~]"
                (eq direction :backward)
                query done (and (plusp (length query)) (null last-match))))
             (search-now (start)
               (let ((offset (if (eq direction :backward)
                                 (isearch-search-backward text query start)
                                 (isearch-search-forward text query start))))
                 (if offset
                     (progn
                       (setf last-match offset)
                       (multiple-value-bind (line column)
                           (isearch-offset-line-column text offset)
                         (edit:move-cursor-to-line point line column))
                       (isearch-highlight-match buffer text offset (length query))
                       ;; T8d-3：视图层已删；surface 自己按选区/光标重画。
                       nil)
                     (progn
                       (setf last-match nil)
                       (isearch-clear-highlight buffer)))))
             (isearch-abort ()
               (isearch-clear-highlight buffer)
               (edit:move-cursor-to-line point original-line original-column)
               (eikonal.clim:redisplay-frame-panes frame :force-p t)
               (mini:display-message "Quit")))
        (refresh)
        (handler-case
            (loop
              (let ((raw (eikonal.clim:read-gesture :stream (isearch-pane frame))))
                (cond
                  ((or (isearch-gesture-char-p raw #\Return)
                       (isearch-gesture-char-p raw #\Newline)
                       (eq (gesture-char-or-key-name raw) :return))
                   (when last-match
                     (multiple-value-bind (line column)
                         (isearch-offset-line-column text last-match)
                       (edit:move-cursor-to-line point line column)))
                   (isearch-clear-highlight buffer)
                   (eikonal.clim:redisplay-frame-panes frame :force-p t)
                   (mini:display-message "")
                   (return t))
                  ((or (isearch-gesture-char-p raw #\Escape)
                       (eq (gesture-char-or-key-name raw) :escape))
                   (isearch-abort)
                   (return nil))
                  ((or (isearch-control-key-p raw #\s)
                       (isearch-control-key-p raw #\r))
                   (setf direction (if (isearch-control-key-p raw #\s) :forward :backward))
                   (when (plusp (length query))
                     (let ((start (if last-match
                                      (if (eq direction :backward)
                                          last-match
                                          (1+ last-match))
                                      origin)))
                       (search-now start)))
                   (refresh))
                  ((or (isearch-gesture-char-p raw #\Backspace)
                       (isearch-gesture-char-p raw #\Rubout)
                       (eq (gesture-char-or-key-name raw) :backspace))
                   (when (plusp (length query))
                     (setf query (subseq query 0 (1- (length query)))
                           last-match nil)
                     (when (plusp (length query))
                       (search-now origin))
                     (refresh)))
                  ((isearch-printable-p raw)
                   (setf query (concatenate 'string query (string (gesture-character raw))))
                   (search-now origin)
                   (refresh))
                  (t
                   (eikonal.clim:beep)))))
          (eikonal.clim:abort-gesture ()
            (isearch-abort)
            nil))))))

;;; ---------------------------------------------------------------------------
;;; document surface
;;; ---------------------------------------------------------------------------

(defun isearch-document-position (document offset)
  "DOCUMENT 的纯文本偏移 OFFSET → document 位置（文本节点内保留列）。"
  (let ((index 0)
        (consumed 0))
    (dolist (node (eikonal.document:document-nodes document))
      (let ((kind (eikonal.document:node-kind node)))
        (case kind
          (:text
           (let ((length (length (eikonal.document:node-text node))))
             (when (<= offset (+ consumed length))
               (return-from isearch-document-position
                 (eikonal.document:make-document-position
                  index (- offset consumed))))
             (incf consumed length)))
          (:line-break
           (when (= offset consumed)
             (return-from isearch-document-position
               (eikonal.document:make-document-position index 0)))
           (incf consumed 1))
          (otherwise
           (incf consumed (length (eikonal.document:node-plain-text node))))))
      (incf index))
    (eikonal.document:make-document-position (max 0 (1- index)) 0)))

(defun isearch-document-surface (frame direction)
  "在 FRAME 当前 document surface 里做增量搜索；命中用选区显示。"
  (let* ((pane (isearch-pane frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless document
      (eikonal.clim:beep)
      (return-from isearch-document-surface nil))
    (let* ((text (eikonal.document:document-plain-text document))
           (original-caret (base:view-state-caret
                            (base:session-view-state session)))
           (original-selection (base:view-state-selection
                                (base:session-view-state session)))
           (origin (isearch-text-offset
                    text
                    (eikonal.document:document-position-index original-caret)
                    (eikonal.document:document-position-offset original-caret)))
           (query "")
           (last-match nil))
      (labels ((show (offset)
                 (setf last-match offset)
                 (let* ((start (isearch-document-position document offset))
                        (end (isearch-document-position
                              document (+ offset (length query)))))
                   (document-surface-set-caret pane start)
                   (document-surface-set-selection
                    pane (eikonal.document:make-document-range start end))
                   (document-surface-ensure-caret-visible pane)
                   (document-surface-refresh frame)))
               (clear ()
                 (setf last-match nil)
                 (document-surface-set-caret pane original-caret)
                 (document-surface-set-selection pane original-selection)
                 (document-surface-refresh frame))
               (refresh (&optional done)
                 (mini:display-message
                  "I-search~:[ forward~; backward~]: ~a~:[~; (done)~]~@[ [no match]~]"
                  (eq direction :backward) query done
                  (and (plusp (length query)) (null last-match))))
               (search-now (start)
                 (let ((offset (if (eq direction :backward)
                                   (isearch-search-backward text query start)
                                   (isearch-search-forward text query start))))
                   (if offset (show offset) (clear))))
               (isearch-abort ()
                 (document-surface-set-caret pane original-caret)
                 (document-surface-set-selection pane original-selection)
                 (document-surface-refresh frame)
                 (mini:display-message "Quit")))
        (refresh)
        (let ((finished nil))
          (unwind-protect
               (handler-case
                   (prog1
                       (loop
                  (let ((raw (eikonal.clim:read-gesture :stream pane)))
                    (cond
                      ((or (isearch-gesture-char-p raw #\Return)
                           (isearch-gesture-char-p raw #\Newline)
                           (eq (gesture-char-or-key-name raw) :return))
                       (mini:display-message "")
                       (return t))
                      ((or (isearch-gesture-char-p raw #\Escape)
                           (eq (gesture-char-or-key-name raw) :escape))
                       (isearch-abort)
                       (return nil))
                      ((or (isearch-control-key-p raw #\s)
                           (isearch-control-key-p raw #\r))
                       (setf direction (if (isearch-control-key-p raw #\s)
                                           :forward :backward))
                       (when (plusp (length query))
                         (let ((start (if last-match
                                          (if (eq direction :backward)
                                              last-match
                                              (1+ last-match))
                                          origin)))
                           (search-now start)))
                       (refresh))
                      ((or (isearch-gesture-char-p raw #\Backspace)
                           (isearch-gesture-char-p raw #\Rubout)
                           (eq (gesture-char-or-key-name raw) :backspace))
                       (when (plusp (length query))
                         (setf query (subseq query 0 (1- (length query)))
                               last-match nil)
                         (when (plusp (length query))
                           (search-now origin))
                         (refresh)))
                      ((isearch-printable-p raw)
                       (setf query (concatenate 'string query
                                                (string (gesture-character raw))))
                       (search-now origin)
                       (refresh))
                      (t
                       (eikonal.clim:beep)))))
                     (setf finished t))
                 (eikonal.clim:abort-gesture ()
                   (isearch-abort)
                   nil))
            ;; 错误 / throw 也要把 caret、选区、画面恢复回搜索前；正常 RET 保留命中。
            (unless finished
              (document-surface-set-caret pane original-caret)
              (document-surface-set-selection pane original-selection)
              (document-surface-refresh frame))))))))

;;; ---------------------------------------------------------------------------
;;; 对话历史
;;; ---------------------------------------------------------------------------

(defun isearch-history-document-find (messages query origin direction)
  "Find the next message whose text contains QUERY, wrapping around."
  (let* ((count (length messages))
         (step (if (eq direction :backward) -1 1)))
    (when (plusp count)
      (loop for offset from 0 below count
            for index = (mod (+ origin (* step offset)) count)
            for text = (eikonal.chat:chat-message-text (nth index messages))
            when (search query text :test #'char-equal)
              do (return index)))))

(defun %isearch-chat-document (frame)
  "聊天 surface 的 (values pane document)；没有 surface/session 给 NIL。"
  (let* ((pane (and (typep frame 'eikonal)
                    (frame-chat-transcript-surface-pane frame)))
         (session (and pane (document-surface-session pane))))
    (when session
      (values pane (eikonal.base:session-document session)))))

(defun %isearch-chat-message-node-index (document message-index)
  "摊平投影里 MESSAGE-INDEX 那条消息的第一个节点下标。"
  (loop for index below (eikonal.document:document-node-count document)
        when (eql (eikonal.chat:chat-flat-node-message
                   (eikonal.document:document-node-at document index))
                  message-index)
          return index))

(defun isearch-history-document-show (frame pane index query)
  "把光标放到消息 INDEX 里 QUERY 的第一处并选中；找不到就定位到消息开头。

surface 上是字符级位置：消息起点由节点下标换算成整篇纯文本偏移，命中直接落成
光标 + 选区（不再像旧窗格那样去查输出记录的盒子）。"
  (let* ((document (eikonal.base:session-document (document-surface-session pane)))
         (node-index (%isearch-chat-message-node-index document index))
         (message-start (and node-index
                             (document-surface-flat-position
                              document (eikonal.document:make-document-position
                                        node-index 0))))
         (text (eikonal.document:document-plain-text document))
         (match (and message-start
                     (search query text :start2 message-start
                                    :test #'char-equal)))
         (start (or match message-start 0)))
    (setf (chat-transcript-surface-follow-p pane) nil)
    (let ((from (document-surface-position-from-flat document start))
          (to (document-surface-position-from-flat
               document (+ start (if match (length query) 0)))))
      (document-surface-set-caret pane from)
      (if match
          (document-surface-set-selection
           pane (eikonal.document:make-document-range from to))
          (document-surface-set-selection pane nil))
      (document-surface-ensure-caret-visible pane))
    (when (eikonal.clim:sheet-grafted-p pane)
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
    index))

(defun isearch-history-document (frame direction)
  "Incremental search over message texts; selection/scroll show the hit."
  (multiple-value-bind (pane document) (%isearch-chat-document frame)
    (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
           (messages (and session (eikonal.chat:chat-session-messages session))))
      (unless (and pane document messages (plusp (length messages)))
        (eikonal.clim:beep)
        (return-from isearch-history-document nil))
      (let* ((count (length messages))
             (original-caret (document-surface-caret pane))
             (original-selection (document-surface-selection pane))
             (origin (or (multiple-value-bind (message role)
                             (eikonal.chat:chat-flat-message-at-position
                              document original-caret)
                           (declare (ignore role))
                           message)
                         (if (eq direction :backward) (1- count) 0)))
             (query "")
             (current-index nil))
        (flet ((isearch-abort ()
                 (document-surface-set-caret pane original-caret)
                 (document-surface-set-selection pane original-selection)
                 (when (eikonal.clim:sheet-grafted-p pane)
                   (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
                 (mini:display-message "Quit")))
        (mini:display-message "I-search~:[ forward~; backward~]: "
                              (eq direction :backward))
        (handler-case
            (loop
              (let ((raw (eikonal.clim:read-gesture :stream (isearch-pane frame))))
                (cond
                  ((or (isearch-gesture-char-p raw #\Return)
                       (isearch-gesture-char-p raw #\Newline)
                       (eq (gesture-char-or-key-name raw) :return))
                   (when current-index
                     (chat-transcript-buffer-focus frame))
                   (mini:display-message "")
                   (return t))
                  ((or (isearch-gesture-char-p raw #\Escape)
                       (eq (gesture-char-or-key-name raw) :escape))
                   (isearch-abort)
                   (return nil))
                  ((or (isearch-control-key-p raw #\s)
                       (isearch-control-key-p raw #\r))
                   (setf direction (if (isearch-control-key-p raw #\s)
                                       :forward :backward))
                   (when (plusp (length query))
                     (let ((start (if current-index
                                      (mod (+ current-index
                                              (if (eq direction :backward) -1 1))
                                           count)
                                      origin)))
                       (setf current-index
                             (isearch-history-document-find messages query start
                                                            direction))
                       (when current-index
                         (isearch-history-document-show frame pane current-index query))))
                   (mini:display-message "I-search~:[ forward~; backward~]: ~a"
                                        (eq direction :backward) query))
                  ((or (isearch-gesture-char-p raw #\Backspace)
                       (isearch-gesture-char-p raw #\Rubout)
                       (eq (gesture-char-or-key-name raw) :backspace))
                   (when (plusp (length query))
                     (setf query (subseq query 0 (1- (length query))))
                     (if (plusp (length query))
                         (let ((index (isearch-history-document-find
                                       messages query origin direction)))
                           (setf current-index index)
                           (when index
                             (isearch-history-document-show frame pane index query)))
                         (progn
                           (setf current-index nil)
                           (mini:display-message
                            "I-search~:[ forward~; backward~]: "
                            (eq direction :backward))))))
                  ((isearch-printable-p raw)
                   (setf query (concatenate 'string query
                                            (string (gesture-character raw))))
                   (setf current-index
                         (isearch-history-document-find messages query origin
                                                       direction))
                   (when current-index
                     (isearch-history-document-show frame pane current-index query))
                   (mini:display-message
                    "I-search~:[ forward~; backward~]: ~a~@[ [no match]~]"
                    (eq direction :backward) query (null current-index)))
                  (t
                   (eikonal.clim:beep)))))
          (eikonal.clim:abort-gesture ()
            (isearch-abort)
            nil)))))))

(defun isearch-history (frame direction)
  "在 FRAME 的对话历史里做一次增量搜索（document 视图）。"
  (isearch-history-document frame direction))

;;; ---------------------------------------------------------------------------
;;; 入口：C-s / C-r
;;; ---------------------------------------------------------------------------

(defun isearch-start (frame direction)
  "按当前焦点分派：空聊天输入框/对话面板搜历史，其余搜当前缓冲区。"
  (let* ((pane (isearch-pane frame))
         (input (and (typep frame 'eikonal) (frame-chat-input frame))))
    (cond
      ((and (typep frame 'eikonal)
            (or (frame-chat-transcript-active frame)
                (and (eq pane input)
                     (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                 (base:buffer-text (buffer-of-pane input))))))))
       (isearch-history frame direction))
      ((typep pane 'document-surface-pane)
       (isearch-document-surface frame direction))
      (t
       (isearch-buffer frame direction)))))

(eikonal.editor.base:define-internal-command (com-isearch-forward
                              :name "Incremental search forward"
                              :command-table global-table) ()
  "C-s：字面量增量搜索；聊天输入框为空时搜索对话历史。"
  (isearch-start eikonal.clim:*application-frame* :forward))

(eikonal.editor.base:define-internal-command (com-isearch-backward
                              :name "Incremental search backward"
                              :command-table global-table) ()
  "C-r：反向字面量增量搜索；聊天输入框为空时搜索对话历史。"
  (isearch-start eikonal.clim:*application-frame* :backward))

(eikonal.editor.base:define-user-command (isearch-forward
                                            :name "Incremental search forward"
                                            :command-table eikonal.editor.base::global-table) ()
  "用户入口：字面量增量搜索（C-s）。"
  (com-isearch-forward))

(eikonal.editor.base:define-user-command (isearch-backward
                                            :name "Incremental search backward"
                                            :command-table eikonal.editor.base::global-table) ()
  "用户入口：反向字面量增量搜索（C-r）。"
  (com-isearch-backward))

(bind-key 'global-table '(#\s :control) 'isearch-forward)
(bind-key 'global-table '(#\r :control) 'isearch-backward)

;;; ---------------------------------------------------------------------------
;;; 交互式查询替换（M-r）
;;; ---------------------------------------------------------------------------
;;;
;;; 从光标处开始逐处询问 y/n/!/q；替换走 DOCUMENT-REPLACE，命令外层已经包了
;;; document 事务，所以一次 M-r 是一次可撤销的编辑。测试用
;;; QUERY-REPLACE-BUFFER 直接给答案函数，不经过迷你缓冲。

(defun buffer-text-offset (buffer)
  "BUFFER 光标处的绝对字符偏移。"
  (let ((line-number (eikonal.cluffer:line-number (edit:point buffer)))
        (column (eikonal.cluffer:cursor-position (edit:point buffer))))
    (loop for number below line-number
          sum (1+ (length (or (base:completion-line-string buffer number) "")))
          into offset
          finally (return (+ offset column)))))

(defun text-offset-location (text offset)
  "TEXT 的字符偏移 OFFSET 对应 (VALUES LINE COLUMN)。"
  (let ((line 0)
        (line-start 0))
    (loop for index below (min offset (length text))
          when (char= (char text index) #\Newline)
            do (incf line)
               (setf line-start (1+ index)))
    (values line (- offset line-start))))

(defun replace-buffer-range (buffer start end replacement)
  "把 BUFFER 的 [START,END) 字符区间替换成 REPLACEMENT。"
  (multiple-value-bind (start-line start-column) (text-offset-location (base:buffer-text buffer) start)
    (multiple-value-bind (end-line end-column) (text-offset-location (base:buffer-text buffer) end)
      (eikonal.document:document-replace
       buffer
       (eikonal.document:make-document-range
        (base:buffer-document-position buffer start-line start-column)
        (base:buffer-document-position buffer end-line end-column))
       (eikonal.document:document-nodes
        (eikonal.document:make-text-document replacement))))))

(defun query-replace-buffer (buffer from to answer &key (start 0))
  "Replace FROM with TO in BUFFER from START; ANSWER gets the match text and
returns :YES, :NO, :ALL or :QUIT.  Returns the number of replacements."
  (let ((offset start)
        (count 0)
        (done nil))
    (loop while (and (not done) (<= offset (length (base:buffer-text buffer))))
          do (let ((match (search from (base:buffer-text buffer)
                                  :start2 offset :test #'char-equal)))
               (if (null match)
                   (setf done t)
                   (let ((decision (funcall answer
                                            (subseq (base:buffer-text buffer)
                                                    match (+ match (length from))))))
                     (case decision
                       (:yes
                        (replace-buffer-range buffer match (+ match (length from)) to)
                        (incf count)
                        (setf offset (+ match (length to))))
                       (:all
                        (replace-buffer-range buffer match (+ match (length from)) to)
                        (incf count)
                        (setf offset (+ match (length to)))
                        (loop for next = (search from (base:buffer-text buffer)
                                                 :start2 offset :test #'char-equal)
                              while next
                              do (replace-buffer-range buffer next
                                                       (+ next (length from)) to)
                                 (incf count)
                                 (setf offset (+ next (length to))))
                        (setf done t))
                       (:quit (setf done t))
                       (t (setf offset (+ match (length from)))))))))
    (when (plusp count)
      (multiple-value-bind (line column) (text-offset-location (base:buffer-text buffer) offset)
        (edit:move-cursor-to-line (edit:point buffer) line column)))
    count))

(defun query-replace-answer (frame match)
  (declare (ignore frame))
  (let ((answer (read-minibuffer-line
                 (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                 (format nil "Replace ~s? (y/n/!/q) " match))))
    (cond ((null answer) :quit)
          ((string-equal answer "!") :all)
          ((string-equal answer "q") :quit)
          ((string-equal answer "y") :yes)
          (t :no))))

;;; ---------------------------------------------------------------------------
;;; surface 上的查询替换（K6）
;;; ---------------------------------------------------------------------------
;;;
;;; BUFFER 版那两个循环读写 (BASE:BUFFER-TEXT BUFFER) 与 cluffer 的区间；document
;;; surface 上没有 buffer 可用（当前缓冲区是 NIL），这里对 session 的 document 纯文本
;;; 搜索、用 SESSION-EDIT :REPLACE-TEXT 落改动 —— 和 R 键命令走同一套事务/撤销。

(defun %query-replace-session-range (session start end replacement)
  "把 SESSION 文档里 [START, END) 这一段换成 REPLACEMENT（字符偏移）。"
  (let* ((document (eikonal.base:session-document session))
         (from (document-surface-position-from-flat document start))
         (to (document-surface-position-from-flat document end)))
    (eikonal.base:session-edit
     session :replace-text
     :range (eikonal.document:make-document-range from to)
     :nodes replacement)))

(defun query-replace-session (session from to answer &key (start 0))
  "在 SESSION 的 document 上查询替换 FROM→TO；ANSWER 收到匹配文本，回答照 buffer 版。
返回替换次数。"
  (let ((count 0)
        (offset start)
        (done nil))
    (loop while (not done)
          do (let* ((text (eikonal.document:document-plain-text
                           (eikonal.base:session-document session)))
                    (match (and (<= offset (length text))
                                (search from text :start2 offset :test #'char-equal))))
               (if (null match)
                   (setf done t)
                   (let ((decision (funcall answer
                                            (subseq text match (+ match (length from))))))
                     (case decision
                       (:yes
                        (%query-replace-session-range session match
                                                      (+ match (length from)) to)
                        (incf count)
                        (setf offset (+ match (length to))))
                       (:all
                        (loop for hit = (search from (eikonal.document:document-plain-text
                                                       (eikonal.base:session-document session))
                                                :start2 match :test #'char-equal)
                              while hit
                              do (%query-replace-session-range session hit
                                                               (+ hit (length from)) to)
                                 (incf count)
                                 (setf match (+ hit (length to)))))
                       (t (setf done t)))))))
    count))

(define-internal-command (com-query-replace :name "Query replace" :command-table global-table) ()
  (let ((session (ignore-errors (current-document-session)))
        (buffer (frame:current-buffer))
        (input (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)))
    (when (or session buffer)
      (let ((from (read-minibuffer-line input "Query replace: ")))
        (when (and from (plusp (length from)))
          (let ((to (read-minibuffer-line input (format nil "Replace ~s with: " from))))
            (when to
              (let ((count (if session
                               (query-replace-session
                                session from to
                                (lambda (match) (query-replace-answer nil match)))
                               (query-replace-buffer
                                buffer from to
                                (lambda (match) (query-replace-answer nil match))
                                :start (buffer-text-offset buffer)))))
                (when session
                  (ignore-errors (document-surface-refresh eikonal.clim:*application-frame*)))
                (mini:display-message "替换了 ~d 处" count)))))))))

(eikonal.editor.base:define-user-command (query-replace
                                            :name "Query replace"
                                            :command-table eikonal.editor.base::global-table) ()
  "用户入口：字面量查询替换（M-r）。"
  (com-query-replace))

(eikonal.editor.base:define-user-command (query-replace-regexp
                                            :name "Query replace regexp"
                                            :command-table eikonal.editor.base::global-table) ()
  "用户入口：正则查询替换（M-q）。"
  (com-query-replace-regexp))

(tbl:set-key 'query-replace 'global-table '((#\r :meta)))

(defun regexp-replacement (pattern replacement match-text)
  (nth-value 0 (cl-ppcre:regex-replace pattern match-text replacement)))

(defun regexp-query-replace-buffer (buffer pattern replacement answer &key (start 0))
  "Regexp version of QUERY-REPLACE-BUFFER; ANSWER gets the matched text."
  (let ((offset start)
        (count 0)
        (done nil))
    (loop while (and (not done) (<= offset (length (base:buffer-text buffer))))
          do (multiple-value-bind (match-start match-end)
                 (cl-ppcre:scan pattern (base:buffer-text buffer) :start offset)
               (if (null match-start)
                   (setf done t)
                   (let* ((match-text (subseq (base:buffer-text buffer)
                                              match-start match-end))
                          (decision (funcall answer match-text)))
                     (case decision
                       (:yes
                        (replace-buffer-range
                         buffer match-start match-end
                         (regexp-replacement pattern replacement match-text))
                        (incf count)
                        (setf offset (+ match-start
                                        (length (regexp-replacement
                                                 pattern replacement match-text)))))
                       (:all
                        (replace-buffer-range
                         buffer match-start match-end
                         (regexp-replacement pattern replacement match-text))
                        (incf count)
                        (setf offset (+ match-start
                                        (length (regexp-replacement
                                                 pattern replacement match-text))))
                        (loop for next-start = (nth-value
                                                0 (cl-ppcre:scan
                                                   pattern (base:buffer-text buffer)
                                                   :start offset))
                              while next-start
                              do (multiple-value-bind (next-start-again next-end)
                                     (cl-ppcre:scan pattern
                                                     (base:buffer-text buffer)
                                                     :start offset)
                                   (declare (ignore next-start-again))
                                   (let* ((text (subseq (base:buffer-text buffer)
                                                        next-start next-end))
                                          (replacement-text
                                            (regexp-replacement pattern replacement text)))
                                     (replace-buffer-range buffer next-start next-end
                                                           replacement-text)
                                     (incf count)
                                     (setf offset (+ next-start
                                                     (length replacement-text))))))
                        (setf done t))
                       (:quit (setf done t))
                       (t (setf offset match-end)))))))
    (when (plusp count)
      (multiple-value-bind (line column)
          (text-offset-location (base:buffer-text buffer) offset)
        (edit:move-cursor-to-line (edit:point buffer) line column)))
    count))

(define-internal-command (com-query-replace-regexp
                 :name "Query replace regexp" :command-table global-table) ()
  (let ((buffer (frame:current-buffer)))
    (when buffer
      (let ((pattern (read-minibuffer-line
                      (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                      "Regexp query replace: ")))
        (when (and pattern (plusp (length pattern)))
          (let ((to (read-minibuffer-line
                     (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                     (format nil "Replace ~s with: " pattern))))
            (when to
              (let ((count (regexp-query-replace-buffer
                            buffer pattern to
                            (lambda (match)
                              (let ((answer (read-minibuffer-line
                                             (eikonal.clim:frame-standard-input
                                              eikonal.clim:*application-frame*)
                                             (format nil "Replace ~s? (y/n/!/q) " match))))
                                (cond ((null answer) :quit)
                                      ((string-equal answer "!") :all)
                                      ((string-equal answer "q") :quit)
                                      ((string-equal answer "y") :yes)
                                      (t :no))))
                            :start (buffer-text-offset buffer))))
                (mini:display-message "替换了 ~d 处" count)))))))))

(tbl:set-key 'query-replace-regexp 'global-table '((#\q :meta)))
