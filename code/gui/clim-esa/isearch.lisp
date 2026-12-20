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
  "这次搜索从哪个窗格读键：输入框 / 对话面板 / 当前编辑窗格。

焦点规则只有一份（见 DOCUMENT-SURFACE-FOCUS-PANE）：谁收字就是谁。
"
  ;; FM1.6：只从焦点派生，不再用 PRESENT-WINDOW 二次推导；没有焦点就不搜。
  (eikonal.editor.surface:document-surface-focus-pane frame))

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
  (or (search query text :start2 start :test (search-test-for query))
      (and (plusp start) (search query text :end2 start :test (search-test-for query)))))

(defun isearch-search-backward (text query start)
  "在 START 之前找 QUERY 最后出现的位置；找不着就从末尾回绕。"
  (let ((best nil))
    (loop for next = (search query text :start2 0 :end2 start :test (search-test-for query))
          then (search query text :start2 (1+ next) :end2 start :test (search-test-for query))
          while next
          do (setf best next))
    (or best
        (let ((best nil))
          (loop for next = (search query text :test (search-test-for query))
                then (search query text :start2 (1+ next) :test (search-test-for query))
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
  "给当前匹配加一条 :FACE :ISEARCH 的装饰；没有匹配就清掉。
:face 由 CLIM-STYLE-CONTEXT 展开成背景色（V1），命中可见。"
  (isearch-clear-highlight buffer)
  (when (and buffer (plusp length))
    (multiple-value-bind (start-line start-column)
        (isearch-offset-line-column text offset)
      (multiple-value-bind (end-line end-column)
          (isearch-offset-line-column text (+ offset length))
        (base:add-decoration buffer start-line start-column end-line end-column
                             (list :face :isearch :tag :isearch))))))

;;; ---------------------------------------------------------------------------
;;; FM1.4：I-search 的 modal binding + preview cursor
;;; ---------------------------------------------------------------------------
;;;
;;; 搜索仍用 read-gesture 循环；binding 负责 port focus，text-cursor 的
;;; begin/preview/commit/rollback 表示“预览命中 -> 接受/取消”。

(defclass isearch-focus-frame (eikonal.focus:focus-frame)
  ((port :initarg :port :reader isearch-focus-frame-port)
   (restore-target :initarg :restore-target :initform nil
                   :accessor isearch-focus-frame-restore-target)
   ;; FM1.4：查询串归 binding 所有；搜索循环仍用它自己的局部变量。
   (query :initform "" :accessor isearch-focus-query)
   (last-match :initform nil :accessor isearch-focus-last-match)))

(defmethod eikonal.focus::%frame-port-focus-apply ((frame isearch-focus-frame) target)
  (let* ((port (isearch-focus-frame-port frame))
         ; swallow-ok: isearch 光标焦点/高亮探测回落；搜索数据不受影响
         (before (and port (ignore-errors
                             (eikonal.clim:port-keyboard-input-focus port))))
         (target (or target (isearch-focus-frame-restore-target frame))))
    (when (and port target)
      (eikonal.clim:activate-sheet-input-focus target))
    (lambda ()
      (when (and port before)
        ; swallow-ok: isearch 光标焦点/高亮探测回落；搜索数据不受影响
        (ignore-errors
          (eikonal.clim:activate-sheet-input-focus before))))))

(defvar *isearch-focuses* (make-hash-table :test #'eq)
  "frame -> I-search modal binding 宿主。")

(defun isearch-focus-open (frame pane cursor)
  (let ((focus (or (gethash frame *isearch-focuses*)
                   (setf (gethash frame *isearch-focuses*)
                         (make-instance 'isearch-focus-frame
                                        :port (eikonal.clim:port frame)
                                        :restore-target
                                        ; swallow-ok: isearch 光标焦点/高亮探测回落；搜索数据不受影响
                                        (ignore-errors
                                          (eikonal.clim:port-keyboard-input-focus
                                           (eikonal.clim:port frame))))))))
    (eikonal.focus:activate-binding focus cursor
                                    :kind :isearch
                                    :pane pane
                                    :event-target pane
                                    :reason :modal-push)
    (eikonal.editor.base::frame-focus-modal-enter
     frame focus :kind :modal :owner :isearch
     :cursor cursor :event-target pane)
    (setf (isearch-focus-query focus) ""
          (isearch-focus-last-match focus) nil)
    focus))

(defun isearch-focus-close (frame)
  (let ((focus (gethash frame *isearch-focuses*)))
    (when focus
      (eikonal.focus::deactivate-binding focus :reason :modal-pop)
      ;; UC2：isearch 借用 session cursor（commit 后 caret 留在命中处）。manager 的
      ;; pane 快照是打开时拍的；关层前先把 live cursor 的新状态写回 pane context，
      ;; 否则 focus-leave 会把 accept 的 caret 恢复成搜索起点。
      (eikonal.editor.surface:frame-focus-refresh-panes frame)
      (eikonal.editor.base::frame-focus-modal-leave frame focus)
      (remhash frame *isearch-focuses*))
    focus))

(defun isearch-buffer (frame direction)
  "在 FRAME 当前文本窗格的缓冲区里做一次增量搜索。"
  (let* ((pane (isearch-pane frame))
         (buffer (and (typep pane 'eikonal.editor.surface:document-surface-pane)
                      (buffer-of-pane pane))))
    (unless buffer
      (eikonal.clim:beep)
      (return-from isearch-buffer nil))
    (let* ((session (eikonal.editor.surface:document-surface-session pane))
           (document (and session (base:session-document session)))
           ;; UC1.3：isearch 的起点就是 session 的 live cursor；没有 cursor 就没有
           ;; GUI caret，不再退到 buffer point。
           (cursor (and session (base:session-focus-cursor session))))
      (unless cursor
        (eikonal.clim:beep)
        (return-from isearch-buffer nil))
      (let* ((text (base:buffer-text buffer))
             (location (eikonal.focus:cursor-location cursor))
             (position (eikonal.focus:location-position location))
             (original-line (nth-value 0
                             (eikonal.base:document-position-line-column
                              document position)))
             (original-column (nth-value 1
                               (eikonal.base:document-position-line-column
                                document position)))
             (origin (isearch-text-offset text original-line original-column))
             (origin-position (eikonal.buffer:document-line-column-position
                               buffer original-line original-column)))
      (when cursor (eikonal.focus:cursor-begin-transaction cursor))
      (let ((focus (isearch-focus-open frame pane cursor)))
        (symbol-macrolet ((query (isearch-focus-query focus))
                          (last-match (isearch-focus-last-match focus)))
      (unwind-protect
           (labels ((goto-match (line column)
               ;; UC1.3：位置真相是 session cursor；isearch 打开时已保证 cursor 存在。
               (let ((position (eikonal.buffer:document-line-column-position buffer line column)))
                 (eikonal.focus:cursor-preview
                  cursor
                  (eikonal.focus:make-location
                   :navigable document :position position
                   :revision (doc:document-revision document)))
                 (eikonal.base:session-set-caret session position)))
             (refresh (&optional (done nil))
               (display-message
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
                         (goto-match line column))
                       (isearch-highlight-match buffer text offset (length query))
                       ;; T8d-3：视图层已删；surface 自己按选区/光标重画。
                       nil)
                     (progn
                       (setf last-match nil)
                       (isearch-clear-highlight buffer)))))
             (isearch-abort ()
               (when cursor (eikonal.focus:cursor-rollback cursor))
               (isearch-clear-highlight buffer)
               (goto-match original-line original-column)
               (eikonal.clim:redisplay-frame-panes frame :force-p t)
               (display-message "Quit")))
        (refresh)
        (handler-case
            (loop
              (let ((raw (read-focus-gesture focus)))
                (cond
                  ((or (isearch-gesture-char-p raw #\Return)
                       (isearch-gesture-char-p raw #\Newline)
                       (eq (gesture-char-or-key-name raw) :return))
                   (when last-match
                     (multiple-value-bind (line column)
                         (isearch-offset-line-column text last-match)
                       (goto-match line column)))
                   (isearch-clear-highlight buffer)
                   (when cursor (eikonal.focus:cursor-commit cursor))
                   (eikonal.clim:redisplay-frame-panes frame :force-p t)
                   (display-message "")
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
            nil)))
        (isearch-focus-close frame))))))))

;;; ---------------------------------------------------------------------------
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
