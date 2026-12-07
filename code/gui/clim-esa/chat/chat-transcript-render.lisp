;;;; chat-transcript-render.lisp --- 聊天记录 buffer 化的第 1 步。
;;;;
;;;; 这个文件只做「消息 → 缓冲区 + 消息区间表」；面板仍由 CHAT.LISP 的自定义 pane
;;;; 负责。等这一步稳定后，面板才会改成显示这个缓冲区（见
;;;; documentation/chat.md）。
(cl:in-package #:eikonal.editor.chat)

(defvar *chat-transcript-intervals*
  (make-hash-table :test #'eq :weakness :key)
  "buffer → 消息区间列表；每项是 (:MESSAGE M :START (LINE COL) :END (LINE COL))。

区间是半开的 [START, END)；END 是下一条消息的起点，最后一条到缓冲区末尾。
")

(defvar *chat-transcript-interval-vectors*
  (make-hash-table :test #'eq :weakness :key)
  "buffer → 上面那张表的向量形式；CHAT-MESSAGE-AT-POSITION 用它二分。")

(defun %advance-text-position (line column string)
  "Where (LINE, COLUMN) ends after writing STRING."
  (loop for character across string
        do (if (char= character #\Newline)
               (progn (incf line) (setf column 0))
               (incf column)))
  (values line column))

(defun chat-transcript-intervals (header entries)
  "Compute message intervals for HEADER + ENTRIES ((MESSAGE . TEXT) ...).

Pure: it does not write a buffer, so the follow path can rebuild the table for an
incrementally updated buffer.
"
  (let ((line 0) (column 0) (intervals '()))
    (multiple-value-setq (line column)
      (%advance-text-position line column header))
    (dolist (entry entries)
      (let ((start-line line) (start-column column))
        (multiple-value-setq (line column)
          (%advance-text-position line column (cdr entry)))
        (push (list :message (car entry)
                    :start (list start-line start-column)
                    :end (list line column))
              intervals)))
    (nreverse intervals)))

(defun decorate-chat-transcript (buffer intervals)
  "Attach one :PRESENTATION message decoration per message interval.

The rendered buffer is a plain text mirror, but the presentation makes the
buffer-backed pane able to answer \"which message is under the cursor?\" without a
second side table.  A decoration may span lines: LINE-DECORATION-LIST and
DECORATION-COVERS-P already handle a multi-line span, and the transcript buffer
is read-only, so it never goes through the single-line edit adjustment.  Adding
one span per message (instead of one per line, and instead of looking up every
line with FIND-LINE) took decorating a 20k-line transcript from seconds to
milliseconds.
"
  (base:clear-decorations buffer)
  (dolist (interval intervals)
    (let* ((message (getf interval :message))
           (start (getf interval :start))
           (end (getf interval :end))
           (start-line (first start))
           (start-column (second start))
           (end-line (first end))
           (end-column (second end)))
      (unless (and (= start-line end-line) (= start-column end-column))
        (base:add-decoration buffer start-line start-column
                             end-line end-column
                             (list :presentation message)))))
  buffer)

(defun render-chat-transcript (buffer session)
  "Write SESSION into BUFFER and answer its message interval list.

The buffer is left read-only; the caller owns the buffer (the manual
`*chat-transcript*` snapshot).  Text and intervals are built in one pass, so the
two cannot disagree about where a message starts.
"
  (let ((header (eikonal.editor.chat:chat-transcript-header session))
        (entries (mapcar (lambda (message)
                           (cons message (eikonal.editor.chat:chat-message-transcript-text message)))
                         (eikonal.chat:chat-session-messages session))))
    (let ((text (with-output-to-string (out)
                  (write-string header out)
                  (loop for entry in entries
                        do (write-string (cdr entry) out))))
          (intervals (chat-transcript-intervals header entries)))
      (let ((base:*allow-read-only-edit* t))
        (eikonal.editor.chat:replace-buffer-text buffer text :record-undo-p nil))
      (setf (base:buffer-read-only-p buffer) t
            ;; 长 transcript 的 view 不要一上来就量完整块文本：只量可视行，
            ;; 否则 2 万行要十几秒（见 UPDATE-VIEW 的 lazy 分支）。
            (base:buffer-lazy-layout-p buffer) t)
      (decorate-chat-transcript buffer intervals)
      (setf (gethash buffer *chat-transcript-intervals*) intervals
            (gethash buffer *chat-transcript-interval-vectors*)
            (coerce intervals 'vector)
            ;; 这份快照让后续的 UPDATE-CHAT-TRANSCRIPT-BUFFER 只追加尾巴，
            ;; 而不是把整段再倒一遍。
            (gethash buffer eikonal.editor.chat:*chat-transcript-snapshots*)
            (cons header entries))
      intervals)))

(defun %transcript-position<= (a b)
  (or (< (first a) (first b))
      (and (= (first a) (first b)) (<= (second a) (second b)))))

(defun %transcript-position< (a b)
  (or (< (first a) (first b))
      (and (= (first a) (first b)) (< (second a) (second b)))))

(defun chat-message-at-position (buffer line column)
  "The message interval whose half-open span contains (LINE, COLUMN), or NIL.

The interval list is ordered by START, so this is a binary search: the pane
draws one row at a time and a linear scan over 4000 messages per row dominated
the first screen of a long transcript.
"
  (let* ((vector (gethash buffer *chat-transcript-interval-vectors*))
         (position (list line column)))
    (when (and vector (plusp (length vector)))
      (let ((low 0)
            (high (1- (length vector)))
            (best nil))
        (loop while (<= low high)
              for middle = (floor (+ low high) 2)
              for interval = (aref vector middle)
              if (%transcript-position<= (getf interval :start) position)
                do (setf best interval
                         low (1+ middle))
              else
                do (setf high (1- middle)))
        (when (and best
                   (%transcript-position< position (getf best :end)))
          best)))))

(defun chat-transcript-message-at-point (buffer)
  "The message interval at BUFFER's point, or NIL."
  (let* ((point (eikonal.text.editing:point buffer))
         (line (edit:cursor-line-number point))
         (column (edit:cursor-column point)))
    (chat-message-at-position buffer line column)))

(define-internal-command (com-chat-transcript-describe-message
                            :name "Describe the chat message at point"
                            :command-table global-table) ()
  "报当前 `*chat-transcript*` 光标处那条消息的 role/kind/字数/前 80 字。"
  (let* ((buffer (current-buffer))
         (interval (and buffer (chat-transcript-message-at-point buffer))))
    (if (null interval)
        (display-message "光标处没有消息区间。")
        (let* ((message (getf interval :message))
               (text (eikonal.chat:chat-message-text message))
               (preview (if (> (length text) 80)
                            (concatenate 'string (subseq text 0 80) "…")
                            text)))
          (display-message "~(~a~)/~(~a~) · ~d 字~@[ · ~a~]：~a"
                                (eikonal.chat:chat-message-role message)
                                (eikonal.chat:chat-message-kind message)
                                (length text)
                                (eikonal.chat:chat-message-tool-name message)
                                preview)))))


(define-user-command (chat-transcript-describe-message :from com-chat-transcript-describe-message
                      :name "Describe the chat message at point"
                      :command-table global-table) ()
  "用户入口：报告 *chat-transcript* 光标处那条消息的摘要。")
