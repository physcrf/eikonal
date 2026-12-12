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

;;; ---------------------------------------------------------------------------
;;; CM3 T5: rendered-text search
;;; ---------------------------------------------------------------------------
;;;
;;; Plain text skips formulas/images (content model); the reader sees `$…$` and
;;; alt text.  Search matches the **rendered** text on tree documents small
;;; enough to map cheaply, and a match inside an object becomes a whole-object
;;; selection (every character of an object maps to its start/after gaps).
;;; Larger documents keep the chunked plain-text scan (EL1 P3) until an
;;; incremental rendered index exists.

(defparameter +isearch-rendered-max-chars+ (* 256 1024)
  "Above this rendered length isearch stays on the chunked plain-text scan.")

(defvar *isearch-rendered-cache* (make-hash-table :test #'eq :weakness :key)
  "DOCUMENT -> (REVISION STRING STARTS ENDS).")

(defun %isearch-rendered-data (document)
  "Rendered string plus per-character start/end positions, or NIL if too big."
  (when (typep document 'base:tree-document)
    (let* ((revision (doc:document-revision document))
           (cached (gethash document *isearch-rendered-cache*)))
      (if (and cached (= revision (first cached)))
          (when (<= (length (second cached)) +isearch-rendered-max-chars+)
            cached)
          (let ((out (make-string-output-stream))
                (starts '())
                (ends '()))
            (labels ((walk (nodes path)
                       (loop for index below (length nodes)
                             for node = (nth index nodes)
                             for node-path = (concatenate 'vector path (vector index))
                             do (case (doc:node-kind node)
                                  (:text
                                   (let ((text (doc:node-text node)))
                                     (loop for offset below (length text)
                                           do (write-char (char text offset) out)
                                              (push (doc:make-document-position-path
                                                     node-path offset)
                                                    starts)
                                              (push (doc:make-document-position-path
                                                     node-path (1+ offset))
                                                    ends))))
                                  (:line-break
                                   (let ((position (doc:make-document-position-path
                                                    node-path 0)))
                                     (write-char #\Newline out)
                                     (push position starts)
                                     (push (or (doc:document-gap-next document position)
                                               position)
                                           ends)))
                                  (:inline-object
                                   (let* ((before (doc:make-document-position-path
                                                   node-path 0))
                                          (after (or (doc:document-gap-next
                                                      document before)
                                                     before))
                                          (text (eikonal.document:node-rendered-text node)))
                                     (loop for character across text
                                           do (write-char character out)
                                              (push before starts)
                                              (push after ends))))
                                  (:block
                                   (walk (doc:node-children node) node-path))))))
              (walk (loop for index below (doc:document-node-count document)
                          collect (doc:document-node-at document index))
                    #())
              (let ((string (get-output-stream-string out)))
                (if (> (length string) +isearch-rendered-max-chars+)
                    (progn (remhash document *isearch-rendered-cache*) nil)
                    (let ((data (list revision string
                                      (coerce (nreverse starts) 'vector)
                                      (coerce (nreverse ends) 'vector))))
                      (setf (gethash document *isearch-rendered-cache*) data)
                      data)))))))))

(defun %isearch-rendered-offset-for-position (data position)
  "Boundary offset in rendered DATA for document POSITION (or NIL)."
  (let ((starts (third data))
        (ends (fourth data)))
    (or (position position starts :test #'eikonal.document:position=)
        (let ((index (position position ends :test #'eikonal.document:position=)))
          (and index (1+ index))))))

(defun isearch-rendered-search-forward (data query start)
  "First rendered offset >= START whose match is at or after START, wrapping."
  (let* ((text (second data))
         (test (search-test-for query))
         (length (length query)))
    (or (search query text :start2 (min start (length text)) :test test)
        (and (plusp start)
             (search query text :end2 (min start (length text)) :test test)))))

(defun isearch-rendered-search-backward (data query start)
  "Last rendered offset before START, wrapping."
  (let* ((text (second data))
         (test (search-test-for query))
         (length (length query))
         (end (min (length text) start))
         (found nil))
    (loop for position = (search query text :end2 end :test test)
            then (search query text :start2 (1+ position) :end2 end :test test)
          while position
          do (setf found position))
    (or found
        (loop for position = (search query text :test test)
                then (search query text :start2 (1+ position) :test test)
              while position
              do (setf found position))
        found)))

(defun isearch-document-surface (frame direction)
  "在 FRAME 当前 document surface 里做增量搜索；命中用选区显示。"
  (let* ((pane (isearch-pane frame))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless document
      (eikonal.clim:beep)
      (return-from isearch-document-surface nil))
    (let* (;; tree document 走分块搜索，不在这里拼整篇串（EL1 P3）。
           (rendered (if (typep document 'base:tree-document)
                         (%isearch-rendered-data document)
                         nil))
           (text (unless (typep document 'base:tree-document)
                   (doc:document-plain-text document)))
           (original-caret (base:view-state-caret
                            (base:session-view-state session)))
           (original-selection (base:view-state-selection
                                (base:session-view-state session)))
           ;; FM1.5：不另造 cursor；预览事务落在 session 的同一个 text-cursor 上，
           ;; binding 与编辑器 caret 是同一身份。
           (cursor (and session (base:session-focus-cursor session)))
           (preview (lambda (position)
                      (when cursor
                        (eikonal.focus:cursor-preview
                         cursor
                         (eikonal.focus:make-location
                          :navigable document :position position
                          :revision (doc:document-revision document))))))
           (origin (if rendered
                       (or (%isearch-rendered-offset-for-position
                            rendered original-caret)
                           0)
                       (eikonal.editor.surface:document-surface-flat-position
                        document original-caret)))
           )
      (when cursor (eikonal.focus:cursor-begin-transaction cursor))
      (let ((focus (isearch-focus-open frame pane cursor)))
        (symbol-macrolet ((query (isearch-focus-query focus))
                              (last-match (isearch-focus-last-match focus)))
      (labels ((show (offset)
                 (setf last-match offset)
                 (let* ((start (eikonal.editor.surface:document-surface-position-from-flat document offset))
                        (end (eikonal.editor.surface:document-surface-position-from-flat
                              document (+ offset (length query)))))
                   (funcall preview start)
                   (eikonal.editor.surface:document-surface-set-caret pane start)
                   (eikonal.editor.surface:document-surface-set-selection
                    pane (doc:make-document-range start end))
                   (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
                   (eikonal.editor.surface:document-surface-refresh pane)))
               (clear ()
                 (setf last-match nil)
                 (funcall preview original-caret)
                 (eikonal.editor.surface:document-surface-set-caret pane original-caret)
                 (eikonal.editor.surface:document-surface-set-selection pane original-selection)
                 (eikonal.editor.surface:document-surface-refresh pane))
               (refresh (&optional done)
                 (display-message
                  "I-search~:[ forward~; backward~]: ~a~:[~; (done)~]~@[ [no match]~]"
                  (eq direction :backward) query done
                  (and (plusp (length query)) (null last-match))))
               (search-now (start)
                 (let ((offset (cond
                                 (rendered
                                  (if (eq direction :backward)
                                      (isearch-rendered-search-backward
                                       rendered query start)
                                      (isearch-rendered-search-forward
                                       rendered query start)))
                                 ((typep document 'base:tree-document)
                                   (if (eq direction :backward)
                                       (isearch-tree-search-backward
                                        document query start)
                                       (isearch-tree-search-forward
                                        document query start)))
                                 (t
                                  (if (eq direction :backward)
                                      (isearch-search-backward text query start)
                                      (isearch-search-forward text query start))))))
                   (if offset (show offset) (clear))))
               (isearch-abort ()
                 (when cursor (eikonal.focus:cursor-rollback cursor))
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
                  (let ((raw (read-focus-gesture focus)))
                    (cond
                      ((or (isearch-gesture-char-p raw #\Return)
                           (isearch-gesture-char-p raw #\Newline)
                           (eq (gesture-char-or-key-name raw) :return))
                       (when cursor (eikonal.focus:cursor-commit cursor))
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
              (when cursor (eikonal.focus:cursor-rollback cursor))
              (eikonal.editor.surface:document-surface-set-caret pane original-caret)
              (eikonal.editor.surface:document-surface-set-selection pane original-selection)
              (eikonal.editor.surface:document-surface-refresh pane))
            (isearch-focus-close frame)))))))))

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
               (current-index nil)
               (rows (coerce (loop for index below count
                                   collect (eikonal.focus:make-list-row
                                            :label (format nil "message ~d" index)
                                            :id index :source-index index))
                             'vector))
               (navigable (eikonal.focus:make-list-navigable
                           :rows rows :wrap-p t))
               (cursor (make-instance 'eikonal.focus:list-cursor
                                      :location (eikonal.focus:make-location
                                                 :navigable navigable
                                                 :position origin :revision 0)))
               (focus (isearch-focus-open frame pane cursor)))
        (flet ((isearch-abort ()
                 (eikonal.editor.surface:document-surface-set-caret pane original-caret)
                 (eikonal.editor.surface:document-surface-set-selection pane original-selection)
                 (when (eikonal.clim:sheet-grafted-p pane)
                   (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
                 (display-message "Quit")))
        (display-message "I-search~:[ forward~; backward~]: "
                              (eq direction :backward))
        (unwind-protect
        (handler-case
            (loop
              (let ((raw (read-focus-gesture focus)))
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
                       (setf (eikonal.focus:cursor-location cursor)
                             (eikonal.focus:make-location
                              :navigable navigable
                              :position (or current-index -1) :revision 0))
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
                           (setf (eikonal.focus:cursor-location cursor)
                                 (eikonal.focus:make-location
                                  :navigable navigable
                                  :position (or index -1) :revision 0))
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
                   (setf (eikonal.focus:cursor-location cursor)
                         (eikonal.focus:make-location
                          :navigable navigable
                          :position (or current-index -1) :revision 0))
                   (when current-index
                     (isearch-history-document-show frame pane current-index query))
                   (display-message
                    "I-search~:[ forward~; backward~]: ~a~@[ [no match]~]"
                    (eq direction :backward) query (null current-index)))
                  (t
                   (eikonal.clim:beep)))))
          (eikonal.clim:abort-gesture ()
            (isearch-abort)
            nil))
          (when focus (isearch-focus-close frame))))))))

(defun isearch-history (frame direction)
  "在 FRAME 的对话历史里做一次增量搜索（document 视图）。"
  (isearch-history-document frame direction))

;;; ---------------------------------------------------------------------------
