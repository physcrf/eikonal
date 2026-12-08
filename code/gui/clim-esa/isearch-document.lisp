;;; isearch 的 document/历史搜索（GB1：从 ISEARCH.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; document surface
;;; ---------------------------------------------------------------------------

;;; EL1 P3：tree document 的 isearch 不再先把整篇拼成字符串。窗口按块取
;;; `TREE-DOCUMENT-TEXT-RANGE`，多留 QUERY 长度-1 个字符让跨窗口的匹配也能命中；
;;; 每个窗口仍然是同一个 `SEARCH` + smart-case 规则。

(defun %isearch-tree-find-in-range (document query from to test last-p)
  "在 [FROM,TO) 里找 QUERY 的第一个/最后一个匹配起点；返回绝对偏移或 NIL。"
  (let* ((query-length (length query))
         (chunk (max 65536 (* 4 (1+ query-length))))
         (overlap (max 0 (1- query-length)))
         (found nil)
         (start (max 0 from))
         (to (min to (base:tree-document-text-length document))))
    (when (and (plusp query-length) (< start to))
      (loop while (< start to)
            for end = (min to (+ start chunk))
            for text = (base:tree-document-text-range
                        document start (min to (+ end overlap)))
            do (if last-p
                   ;; 反向只看**完整落在 TO 之前**的匹配：与原实现
                   ;; `(SEARCH ... :END2 START)` 同语义。
                   (loop for position = (search query text :test test)
                         then (search query text :start2 (1+ position) :test test)
                         while (and position
                                    (< (+ start position) to)
                                    (<= (+ start position query-length) to))
                         do (setf found (+ start position)))
                   (let ((position (search query text :test test)))
                     (when (and position (< (+ start position) to))
                       (return-from %isearch-tree-find-in-range
                         (+ start position)))))
               (setf start end)))
    found))

(defun isearch-tree-search-forward (document query start)
  "tree document 里从 START 起找 QUERY，找不着就从 0 回绕。"
  (let ((total (base:tree-document-text-length document))
        (test (search-test-for query)))
    (or (%isearch-tree-find-in-range document query start total test nil)
        (and (plusp start)
             (%isearch-tree-find-in-range document query 0 start test nil)))))

(defun isearch-tree-search-backward (document query start)
  "tree document 里在 START 之前找 QUERY 最后出现的位置；找不着就从末尾回绕。"
  (let ((total (base:tree-document-text-length document))
        (test (search-test-for query)))
    (or (%isearch-tree-find-in-range document query 0 start test t)
        ;; 回绕与旧实现一致：在整个文档里找最后一个，而不是只看 START 之后。
        (%isearch-tree-find-in-range document query 0 total test t))))

(defun isearch-document-surface (frame direction)
  "在 FRAME 当前 document surface 里做增量搜索；命中用选区显示。"
  (let* ((pane (isearch-pane frame))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless document
      (eikonal.clim:beep)
      (return-from isearch-document-surface nil))
    (let* (;; tree document 走分块搜索，不在这里拼整篇串（EL1 P3）。
           (text (unless (typep document 'base:tree-document)
                   (doc:document-plain-text document)))
           (original-caret (base:view-state-caret
                            (base:session-view-state session)))
           (original-selection (base:view-state-selection
                                (base:session-view-state session)))
           (origin (eikonal.editor.surface:document-surface-flat-position document original-caret))
           (query "")
           (last-match nil))
      (labels ((show (offset)
                 (setf last-match offset)
                 (let* ((start (eikonal.editor.surface:document-surface-position-from-flat document offset))
                        (end (eikonal.editor.surface:document-surface-position-from-flat
                              document (+ offset (length query)))))
                   (eikonal.editor.surface:document-surface-set-caret pane start)
                   (eikonal.editor.surface:document-surface-set-selection
                    pane (doc:make-document-range start end))
                   (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
                   (eikonal.editor.surface:document-surface-refresh pane)))
               (clear ()
                 (setf last-match nil)
                 (eikonal.editor.surface:document-surface-set-caret pane original-caret)
                 (eikonal.editor.surface:document-surface-set-selection pane original-selection)
                 (eikonal.editor.surface:document-surface-refresh pane))
               (refresh (&optional done)
                 (display-message
                  "I-search~:[ forward~; backward~]: ~a~:[~; (done)~]~@[ [no match]~]"
                  (eq direction :backward) query done
                  (and (plusp (length query)) (null last-match))))
               (search-now (start)
                 (let ((offset (if (typep document 'base:tree-document)
                                   (if (eq direction :backward)
                                       (isearch-tree-search-backward
                                        document query start)
                                       (isearch-tree-search-forward
                                        document query start))
                                   (if (eq direction :backward)
                                       (isearch-search-backward text query start)
                                       (isearch-search-forward text query start)))))
                   (if offset (show offset) (clear))))
               (isearch-abort ()
                 (eikonal.editor.surface:document-surface-set-caret pane original-caret)
                 (eikonal.editor.surface:document-surface-set-selection pane original-selection)
                 (eikonal.editor.surface:document-surface-refresh pane)
                 (display-message "Quit")))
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
                       (display-message "")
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
              (eikonal.editor.surface:document-surface-set-caret pane original-caret)
              (eikonal.editor.surface:document-surface-set-selection pane original-selection)
              (eikonal.editor.surface:document-surface-refresh pane))))))))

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
         (session (and pane (eikonal.editor.surface:document-surface-session pane))))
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
  (let* ((document (base:session-document (eikonal.editor.surface:document-surface-session pane)))
         (node-index (%isearch-chat-message-node-index document index))
         (message-start (and node-index
                             (eikonal.editor.surface:document-surface-flat-position
                              document (doc:make-document-position
                                        node-index 0))))
         (text (doc:document-plain-text document))
         (match (and message-start
                     (search query text :start2 message-start
                                    :test (search-test-for query))))
         (start (or match message-start 0)))
    (setf (chat-transcript-surface-follow-p pane) nil)
    (let ((from (eikonal.editor.surface:document-surface-position-from-flat document start))
          (to (eikonal.editor.surface:document-surface-position-from-flat
               document (+ start (if match (length query) 0)))))
      (eikonal.editor.surface:document-surface-set-caret pane from)
      (if match
          (eikonal.editor.surface:document-surface-set-selection
           pane (doc:make-document-range from to))
          (eikonal.editor.surface:document-surface-set-selection pane nil))
      (eikonal.editor.surface:document-surface-ensure-caret-visible pane))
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
             (original-caret (eikonal.editor.surface:document-surface-caret pane))
             (original-selection (eikonal.editor.surface:document-surface-selection pane))
             (origin (or (multiple-value-bind (message role)
                             (eikonal.chat:chat-flat-message-at-position
                              document original-caret)
                           (declare (ignore role))
                           message)
                         (if (eq direction :backward) (1- count) 0)))
             (query "")
             (current-index nil))
        (flet ((isearch-abort ()
                 (eikonal.editor.surface:document-surface-set-caret pane original-caret)
                 (eikonal.editor.surface:document-surface-set-selection pane original-selection)
                 (when (eikonal.clim:sheet-grafted-p pane)
                   (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
                 (display-message "Quit")))
        (display-message "I-search~:[ forward~; backward~]: "
                              (eq direction :backward))
        (handler-case
            (loop
              (let ((raw (eikonal.clim:read-gesture :stream (isearch-pane frame))))
                (cond
                  ((or (isearch-gesture-char-p raw #\Return)
                       (isearch-gesture-char-p raw #\Newline)
                       (eq (gesture-char-or-key-name raw) :return))
                   (when current-index
                     (eikonal.editor.chat:chat-transcript-buffer-focus frame))
                   (display-message "")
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
                   (display-message "I-search~:[ forward~; backward~]: ~a"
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
                           (display-message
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
                   (display-message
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
