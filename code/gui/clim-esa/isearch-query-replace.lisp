;;; isearch 的查询替换（GB1：从 ISEARCH.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; 入口：C-s / C-r
;;; ---------------------------------------------------------------------------

(defun %query-replace-goto-offset (buffer offset)
  "把 BUFFER 的点挪到 OFFSET；若它显示在 document surface 上，写 session 的 caret。

query-replace 可能从 line view/纯 buffer 调用，所以保留 point 回退；surface 上下文
里位置真相是 `VIEW-STATE-CARET`，只挪 point 会让替换后的光标与行号分叉（CM2.1）。
"
  (multiple-value-bind (line column)
      (text-offset-location (base:buffer-text buffer) offset)
    (let* ((pane (with-noted-errors ()
                   (eikonal.editor.surface:document-surface-current-pane)))
           (session (and pane
                         (eikonal.editor.surface:document-surface-session pane))))
      (when (and session (eq (buffer-of-pane pane) buffer))
        (eikonal.base:session-set-caret
         session (eikonal.buffer:document-line-column-position buffer line column))))))


(defun isearch-start (frame direction)
  "按当前焦点分派：空聊天输入框/对话面板搜历史，其余搜当前缓冲区。"
  (let* ((pane (isearch-pane frame))
         (input (and (typep frame 'eikonal) (frame-chat-input frame))))
    (cond
      ((and (typep frame 'eikonal)
            (or (eq (frame-chat-focus frame) :transcript)
                (and (eq pane input)
                     (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                 (base:buffer-text (buffer-of-pane input))))))))
       (isearch-history frame direction))
      ((typep pane 'eikonal.editor.surface:document-surface-pane)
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

(eikonal.editor.base:define-user-command (isearch-forward :from com-isearch-forward
                                            :name "Incremental search forward"
                                            :command-table global-table) ()
  "用户入口：字面量增量搜索（C-s）。")

(eikonal.editor.base:define-user-command (isearch-backward :from com-isearch-backward
                                            :name "Incremental search backward"
                                            :command-table global-table) ()
  "用户入口：反向字面量增量搜索（C-r）。")

(bind-key 'global-table '(#\s :control) 'isearch-forward)
(bind-key 'global-table '(#\r :control) 'isearch-backward)

;;; ---------------------------------------------------------------------------
;;; 交互式查询替换（M-r）
;;; ---------------------------------------------------------------------------
;;;
;;; 从光标处开始逐处询问 y/n/!/q；替换走 DOCUMENT-REPLACE，命令外层已经包了
;;; document 事务，所以一次 M-r 是一次可撤销的编辑。测试用
;;; QUERY-REPLACE-BUFFER 直接给答案函数，不经过迷你缓冲。

(defun buffer-text-offset (buffer &optional (cursor (current-buffer-cursor buffer)))
  "BUFFER 当前 cursor 处的绝对字符偏移；没有 cursor（headless）返回 0。"
  (let ((line-number (and cursor (edit:cursor-line-number cursor)))
        (column (and cursor (edit:cursor-column cursor))))
    (unless cursor
      (return-from buffer-text-offset 0))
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
      (doc:document-replace
       buffer
       (doc:make-document-range
        (eikonal.buffer:document-line-column-position buffer start-line start-column)
        (eikonal.buffer:document-line-column-position buffer end-line end-column))
       (doc:document-nodes
        (doc:make-text-document replacement))))))

(defun query-replace-buffer (buffer from to answer &key (start 0))
  "Replace FROM with TO in BUFFER from START; ANSWER gets the match text and
returns :YES, :NO, :ALL or :QUIT.  Returns the number of replacements."
  (let ((offset start)
        (count 0)
        (done nil))
    (loop while (and (not done) (<= offset (length (base:buffer-text buffer))))
          do (let ((match (search from (base:buffer-text buffer)
                                  :start2 offset :test (search-test-for from))))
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
                                                 :start2 offset :test (search-test-for from))
                              while next
                              do (replace-buffer-range buffer next
                                                       (+ next (length from)) to)
                                 (incf count)
                                 (setf offset (+ next (length to))))
                        (setf done t))
                       (:quit (setf done t))
                       (t (setf offset (+ match (length from)))))))))
    (when (plusp count)
      (%query-replace-goto-offset buffer offset))
    count))

(defun query-replace-answer (frame match)
  (declare (ignore frame))
  (let ((answer (eikonal.editor.chat:read-minibuffer-line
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
;;; BUFFER 版那两个循环读写 (BASE:BUFFER-TEXT BUFFER) 与按行/列的区间；document
;;; surface 上没有 buffer 可用（当前缓冲区是 NIL），这里对 session 的 document 纯文本
;;; 搜索、用 SESSION-EDIT :REPLACE-TEXT 落改动 —— 和 R 键命令走同一套事务/撤销。

(defun %query-replace-session-range (session start end replacement)
  "把 SESSION 文档里 [START, END) 这一段换成 REPLACEMENT（字符偏移）。"
  (let* ((document (base:session-document session))
         (from (eikonal.editor.surface:document-surface-position-from-flat document start))
         (to (eikonal.editor.surface:document-surface-position-from-flat document end)))
    (base:session-edit
     session :replace-text
     :range (doc:make-document-range from to)
     :nodes replacement)))

(defun %query-replace-tree-session (session from to answer start)
  "tree document 的查询替换：搜索按窗口走（不拼整篇纯文本），命中文本只取匹配段。

与整篇版同语义：`:yes` 一次一处、`:all` 连做、其他回答停止；不回绕。
"
  (let* ((document (base:session-document session))
         (total (base:tree-document-text-length document))
         (test (search-test-for from))
         (count 0)
         (offset start)
         (done nil))
    (loop while (not done)
          do (let ((match (and (<= offset total)
                               (%isearch-tree-find-in-range
                                document from offset total test nil))))
               (if (null match)
                   (setf done t)
                   (let ((decision
                           (funcall answer
                                    (base:tree-document-text-range
                                     document match (+ match (length from))))))
                     (case decision
                       (:yes
                        (%query-replace-session-range session match
                                                      (+ match (length from)) to)
                        (incf count)
                        (setf offset (+ match (length to))))
                       (:all
                        (let ((hit match))
                          (loop while hit
                                do (%query-replace-session-range
                                    session hit (+ hit (length from)) to)
                                   (incf count)
                                   (setf offset (+ hit (length to)))
                                   (setf hit (%isearch-tree-find-in-range
                                              document from offset total test nil))))
                        (setf done t))
                       (t (setf done t)))))))
    count))

(defun query-replace-session (session from to answer &key (start 0))
  "在 SESSION 的 document 上查询替换 FROM→TO；ANSWER 收到匹配文本，回答照 buffer 版。
返回替换次数。tree document 走窗口搜索；buffer/document 其它后端走整篇纯文本。"
  (when (typep (base:session-document session) 'base:tree-document)
    (return-from query-replace-session
      (%query-replace-tree-session session from to answer start)))
  (let ((count 0)
        (offset start)
        (done nil))
    (loop while (not done)
          do (let* ((text (doc:document-plain-text
                           (base:session-document session)))
                    (match (and (<= offset (length text))
                                (search from text :start2 offset :test (search-test-for from)))))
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
                        (loop for hit = (search from (doc:document-plain-text
                                                       (base:session-document session))
                                                :start2 match :test (search-test-for from))
                              while hit
                              do (%query-replace-session-range session hit
                                                               (+ hit (length from)) to)
                                 (incf count)
                                 (setf match (+ hit (length to)))))
                       (t (setf done t)))))))
    count))

(define-internal-command (com-query-replace :name "Query replace" :command-table global-table) ()
  (let ((session (with-noted-errors () (eikonal.editor.surface:current-document-session)))
        (buffer (eikonal.clim.esa.frame:current-buffer))
        (input (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)))
    (when (or session buffer)
      (let ((from (eikonal.editor.chat:read-minibuffer-line input "Query replace: ")))
        (when (and from (plusp (length from)))
          (let ((to (eikonal.editor.chat:read-minibuffer-line input (format nil "Replace ~s with: " from))))
            (when to
              (let ((count (if session
                               (query-replace-session
                                session from to
                                (lambda (match) (query-replace-answer nil match))
                                :start (%query-replace-session-start session))
                               (query-replace-buffer
                                buffer from to
                                (lambda (match) (query-replace-answer nil match))
                                :start (buffer-text-offset buffer)))))
                (when session
                  (eikonal.editor.surface:document-surface-refresh eikonal.clim:*application-frame*))
                (display-message "替换了 ~d 处" count)))))))))

(eikonal.editor.base:define-user-command (query-replace :from com-query-replace
                                            :name "Query replace"
                                            :command-table global-table) ()
  "用户入口：字面量查询替换（M-r）。")

(eikonal.editor.base:define-user-command (query-replace-regexp :from com-query-replace-regexp
                                            :name "Query replace regexp"
                                            :command-table global-table) ()
  "用户入口：正则查询替换（M-q）。")

(set-key 'query-replace 'global-table '((#\r :meta)))

(defun regexp-replacement (pattern replacement match-text)
  (nth-value 0 (cl-ppcre:regex-replace
                (cl-ppcre:create-scanner
                 pattern :case-insensitive-mode (search-case-fold-p pattern))
                match-text replacement)))

(defun regexp-query-replace-buffer (buffer pattern replacement answer &key (start 0))
  "Regexp version of QUERY-REPLACE-BUFFER; ANSWER gets the matched text."
  (let ((offset start)
        (count 0)
        (done nil))
    (loop while (and (not done) (<= offset (length (base:buffer-text buffer))))
          do (multiple-value-bind (match-start match-end)
                 (scan-smart pattern (base:buffer-text buffer) :start offset)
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
                                                0 (scan-smart
                                                   pattern (base:buffer-text buffer)
                                                   :start offset))
                              while next-start
                              do (multiple-value-bind (next-start-again next-end)
                                     (scan-smart pattern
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
      (%query-replace-goto-offset buffer offset))
    count))

(set-key 'query-replace-regexp 'global-table '((#\q :meta)))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
