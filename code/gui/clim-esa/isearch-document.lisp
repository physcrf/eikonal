;;; isearch 的 document/历史搜索（GB1：从 ISEARCH.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; document surface
;;; ---------------------------------------------------------------------------

(defun isearch-document-surface (frame direction)
  "在 FRAME 当前 document surface 里做增量搜索；命中用选区显示。"
  (let* ((pane (isearch-pane frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless document
      (eikonal.clim:beep)
      (return-from isearch-document-surface nil))
    (let* ((text (doc:document-plain-text document))
           (original-caret (base:view-state-caret
                            (base:session-view-state session)))
           (original-selection (base:view-state-selection
                                (base:session-view-state session)))
           (origin (document-surface-flat-position document original-caret))
           (query "")
           (last-match nil))
      (labels ((show (offset)
                 (setf last-match offset)
                 (let* ((start (document-surface-position-from-flat document offset))
                        (end (document-surface-position-from-flat
                              document (+ offset (length query)))))
                   (document-surface-set-caret pane start)
                   (document-surface-set-selection
                    pane (doc:make-document-range start end))
                   (document-surface-ensure-caret-visible pane)
                   (document-surface-refresh pane)))
               (clear ()
                 (setf last-match nil)
                 (document-surface-set-caret pane original-caret)
                 (document-surface-set-selection pane original-selection)
                 (document-surface-refresh pane))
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
                 (document-surface-refresh pane)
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
              (document-surface-refresh pane))))))))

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
            when (search query text :test (search-test-for query))
              do (return index)))))

(defun %isearch-chat-document (frame)
  "聊天 surface 的 (values pane document)；没有 surface/session 给 NIL。"
  (let* ((pane (and (typep frame 'eikonal)
                    (frame-chat-transcript-surface-pane frame)))
         (session (and pane (document-surface-session pane))))
    (when session
      (values pane (base:session-document session)))))

(defun %isearch-chat-message-node-index (document message-index)
  "摊平投影里 MESSAGE-INDEX 那条消息的第一个节点下标。"
  (loop for index below (doc:document-node-count document)
        when (eql (eikonal.chat:chat-flat-node-message
                   (doc:document-node-at document index))
                  message-index)
          return index))

(defun isearch-history-document-show (frame pane index query)
  "把光标放到消息 INDEX 里 QUERY 的第一处并选中；找不到就定位到消息开头。

surface 上是字符级位置：消息起点由节点下标换算成整篇纯文本偏移，命中直接落成
光标 + 选区（不再像旧窗格那样去查输出记录的盒子）。"
  (let* ((document (base:session-document (document-surface-session pane)))
         (node-index (%isearch-chat-message-node-index document index))
         (message-start (and node-index
                             (document-surface-flat-position
                              document (doc:make-document-position
                                        node-index 0))))
         (text (doc:document-plain-text document))
         (match (and message-start
                     (search query text :start2 message-start
                                    :test (search-test-for query))))
         (start (or match message-start 0)))
    (setf (chat-transcript-surface-follow-p pane) nil)
    (let ((from (document-surface-position-from-flat document start))
          (to (document-surface-position-from-flat
               document (+ start (if match (length query) 0)))))
      (document-surface-set-caret pane from)
      (if match
          (document-surface-set-selection
           pane (doc:make-document-range from to))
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
