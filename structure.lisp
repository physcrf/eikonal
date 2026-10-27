;;; markdown 结构编辑：源码 span 是 truth，命令只改被碰到的那一段。
;;;
;;; Markdown 的正文在缓冲区里；解析出的块带 `:SOURCE-START` / `:SOURCE-END`。行级命令
;;; 替换当前块的源文本，行内命令替换选区；替换走 `SESSION-EDIT`（buffer backend），
;;; 未碰到的字符一个都不动。编辑后由 markdown 的 change listener 重解析、重算装饰。
(cl:in-package #:eikonal.markdown)

(defun markdown-trim-line (line)
  (string-trim '(#\Space #\Tab #\Return) line))

;;; ---------------------------------------------------------------------------
;;; 源文本位置
;;; ---------------------------------------------------------------------------

(defun markdown-line-start-offset (text line)
  (loop with start = 0
        repeat line
        do (let ((newline (position #\Newline text :start start)))
             (if newline
                 (setf start (1+ newline))
                 (return start)))
        finally (return start)))

(defun markdown-line-end-offset (text line)
  (let* ((start (markdown-line-start-offset text line))
         (newline (position #\Newline text :start start)))
    (or newline (length text))))

(defun markdown-offset-line-column (text offset)
  (let ((line 0)
        (line-start 0))
    (loop for index below (min offset (length text))
          when (char= (char text index) #\Newline)
            do (incf line)
               (setf line-start (1+ index)))
    (values line (- offset line-start))))

(defun markdown-position-for-offset (buffer offset)
  (multiple-value-bind (line column)
      (markdown-offset-line-column (buffer-text buffer) offset)
    (buffer-document-position buffer line column)))

(defun markdown-replace-offsets (buffer start end new-text)
  "把 BUFFER 的 [START,END) 字符替换成 NEW-TEXT，走 session-edit。"
  (let* ((session (make-buffer-document-session buffer :mode markdown-mode))
         (range (make-document-range
                 (markdown-position-for-offset buffer start)
                 (markdown-position-for-offset buffer end)))
         (nodes (document-nodes (make-text-document new-text))))
    (session-edit session :replace-text :range range :nodes nodes)
    new-text))

(defun markdown-offset-for-line-column (buffer line column)
  (markdown-line-start-offset (buffer-text buffer) line)
  (let ((start (markdown-line-start-offset (buffer-text buffer) line)))
    (+ start column)))

(defun markdown-current-offset (buffer)
  (markdown-offset-for-line-column buffer
                                   (current-line-number buffer)
                                   (current-column buffer)))

(defun markdown-mark-offset (buffer)
  (let ((site (site buffer)))
    (when (mark-active-p site)
      (let ((mark (mark site)))
        (when mark
          (markdown-offset-for-line-column
           buffer (cursor-line-number mark) (cursor-column mark)))))))

(defun markdown-region-offsets (buffer)
  "选区的 (values start end)；没有活动 mark 时退到当前行。"
  (let ((point (markdown-current-offset buffer))
        (mark (markdown-mark-offset buffer)))
    (if mark
        (if (< mark point) (values mark point) (values point mark))
        (values (markdown-line-start-offset (buffer-text buffer)
                                            (current-line-number buffer))
                (markdown-line-end-offset (buffer-text buffer)
                                          (current-line-number buffer))))))

(defun markdown-region-lines (buffer)
  "选区覆盖的 (values first-line last-line)，0 起、含首尾。"
  (let* ((site (site buffer))
         (point-line (current-line-number buffer))
         (mark (and (mark-active-p site) (mark site))))
    (if mark
        (let ((mark-line (cursor-line-number mark)))
          (values (min mark-line point-line) (max mark-line point-line)))
        (values point-line point-line))))

(defun markdown-line-text (buffer line)
  (or (buffer-line-string buffer line) ""))

;;; ---------------------------------------------------------------------------
;;; 当前块
;;; ---------------------------------------------------------------------------

(defun markdown-block-at-line (buffer line)
  "LINE 对应的解析块；缓存 document 会先按当前正文刷新。"
  (let* ((text (buffer-text buffer))
         (start (markdown-line-start-offset text line))
         (blocks (markdown-document-blocks (markdown-buffer-document buffer))))
    (or (find-if (lambda (block)
                   (let ((block-start (or (getf block :source-start) 0))
                         (block-end (or (getf block :source-end) 0)))
                     (or (and (<= block-start start) (< start block-end))
                         (= block-start start))))
                 blocks)
        (find-if (lambda (block)
                   (string= (or (getf block :source) "")
                            (markdown-line-text buffer line)))
                 blocks))))

(defun markdown-line-block (buffer)
  "当前行对应的**单行**块；表格/围栏这类多行块退回只改当前行。"
  (let ((block (markdown-block-at-line buffer (current-line-number buffer))))
    (when (and block
               (not (find #\Newline (or (getf block :source) ""))))
      block)))

(defun markdown-replace-block (buffer block new-source)
  (let* ((text (buffer-text buffer))
         (line (current-line-number buffer))
         (start (or (getf block :source-start)
                    (markdown-line-start-offset text line)))
         (end (or (getf block :source-end)
                  (markdown-line-end-offset text line))))
    (markdown-replace-offsets buffer start end new-source)))

(defun markdown-current-block-source (buffer)
  (let ((block (markdown-line-block buffer)))
    (and block (or (getf block :source) ""))))

;;; ---------------------------------------------------------------------------
;;; 行内标记：bold / italic / code
;;; ---------------------------------------------------------------------------

(defun markdown-wrap-inline (buffer left right)
  "用 LEFT/RIGHT 包住选区；已经正好被包住就拆掉。"
  (multiple-value-bind (start end) (markdown-region-offsets buffer)
    (let* ((text (buffer-text buffer))
           (selected (subseq text start end))
           (left-length (length left))
           (right-length (length right))
           (wrapped-p (and (>= (length selected) (+ left-length right-length))
                           (string= left selected :end2 left-length)
                           (string= right selected
                                    :start2 (- (length selected) right-length)))))
      (if wrapped-p
          (markdown-replace-offsets
           buffer start end
           (subseq selected left-length (- (length selected) right-length)))
          (markdown-replace-offsets
           buffer start end
           (concatenate 'string left selected right))))))

;;; ---------------------------------------------------------------------------
;;; 标题
;;; ---------------------------------------------------------------------------

(defun markdown-heading-body (source)
  (let* ((trimmed (string-left-trim '(#\Space #\Tab) source))
         (hashes (loop for index below (length trimmed)
                       while (char= (char trimmed index) #\#)
                       finally (return index))))
    (if (and (plusp hashes)
             (< hashes (length trimmed))
             (member (char trimmed hashes) '(#\Space #\Tab)))
        (string-left-trim '(#\Space #\Tab) (subseq trimmed (1+ hashes)))
        source)))

(defun markdown-set-heading-level (buffer level)
  "把当前块的标题级别设成 LEVEL（1–6）；不是标题就加相应前缀。"
  (let* ((level (max 1 (min 6 level)))
         (block (markdown-line-block buffer))
         (source (or (and block (getf block :source))
                     (markdown-line-text buffer (current-line-number buffer))))
         (body (markdown-heading-body source))
         (prefix (make-string level :initial-element #\#)))
    (markdown-replace-block
     buffer block
     (if (zerop (length body))
         prefix
         (format nil "~a ~a" prefix body)))))

(defun markdown-current-heading-level (buffer)
  (let* ((block (markdown-line-block buffer)))
    (and block (getf block :level))))

;;; ---------------------------------------------------------------------------
;;; 列表 / 引用 / 围栏
;;; ---------------------------------------------------------------------------

(defun markdown-list-prefix-length (source)
  "SOURCE 开头的缩进 + 列表标记 / 任务复选框的长度；不是列表给 NIL。"
  (let* ((indent (loop for index below (length source)
                       while (member (char source index) '(#\Space #\Tab))
                       finally (return index)))
         (rest (subseq source indent)))
    (cond
      ((or (and (>= (length rest) 2)
                (member (char rest 0) '(#\- #\* #\+))
                (char= (char rest 1) #\Space))
           (and (>= (length rest) 3)
                (digit-char-p (char rest 0))
                (char= (char rest 1) #\.)
                (char= (char rest 2) #\Space)))
       (let ((marker-end
               (if (digit-char-p (char rest 0)) 3 2)))
         ;; 任务复选框 `- [ ] ` / `- [x] ` 一起算进前缀。
         (if (and (>= (length rest) (+ marker-end 4))
                  (member (subseq rest marker-end (+ marker-end 4))
                          '("[ ] " "[x] " "[X] ") :test #'string=))
             (+ indent marker-end 4)
             (+ indent marker-end))))
      (t nil))))

(defun markdown-bullet-text (source)
  "把列表标记去掉后的正文（保留缩进与内容）。"
  (let ((prefix (markdown-list-prefix-length source)))
    (if prefix (subseq source prefix) source)))

(defun markdown-toggle-bullet-line (buffer)
  "当前行：列表项变普通正文，普通正文变 `- ` 列表项。"
  (let* ((block (markdown-line-block buffer))
         (source (or (and block (getf block :source))
                     (markdown-line-text buffer (current-line-number buffer))))
         (prefix (markdown-list-prefix-length source)))
    (markdown-replace-block
     buffer block
     (if prefix
         (markdown-bullet-text source)
         (format nil "- ~a" source)))))

(defun markdown-prefix-lines (buffer prefix)
  "给选区覆盖的每一行加 PREFIX；已经有前缀时改成去前缀（引用命令用）。"
  (multiple-value-bind (first last) (markdown-region-lines buffer)
    (let* ((text (buffer-text buffer))
           (start (markdown-line-start-offset text first))
           (end (markdown-line-end-offset text last))
           (lines (markdown-split-lines (subseq text start end)))
           (already (every (lambda (line)
                             (or (zerop (length (markdown-trim-line line)))
                                 (and (>= (length line) (length prefix))
                                      (string= prefix line :end2 (length prefix)))))
                           lines))
           (new-text
             (format nil "~{~a~^~%~}"
                     (mapcar (lambda (line)
                               (if already
                                   (if (>= (length line) (length prefix))
                                       (subseq line (length prefix))
                                       line)
                                   (concatenate 'string prefix line)))
                             lines))))
      (markdown-replace-offsets buffer start end new-text))))

(defun markdown-wrap-fence (buffer)
  "给选区覆盖的行加 ``` 围栏（已有围栏就先去掉一层）。"
  (multiple-value-bind (first last) (markdown-region-lines buffer)
    (let* ((text (buffer-text buffer))
           (start (markdown-line-start-offset text first))
           (end (markdown-line-end-offset text last))
           (lines (markdown-split-lines (subseq text start end)))
           (fenced (and (>= (length lines) 2)
                        (string= "```" (markdown-trim-line (first lines)))
                        (string= "```" (markdown-trim-line (car (last lines)))))))
      (markdown-replace-offsets
       buffer start end
       (if fenced
           (format nil "~{~a~^~%~}" (subseq lines 1 (1- (length lines))))
           (format nil "```~%~{~a~^~%~}~%```" lines))))))

;;; ---------------------------------------------------------------------------
;;; 表格：只做识别 + 单元格编辑
;;; ---------------------------------------------------------------------------

(defun markdown-table-cell-ranges (line)
  "LINE 里每个表格单元格的内容区间（相对行首，已去两端空白）。

按 `|` 切；首尾没有 `|` 的行也按相邻 `|` 切。返回 ((start end) ...)，空单元
给 start=end。
"
  (let ((pipes '())
        (cells '()))
    (loop for index below (length line)
          when (char= (char line index) #\|)
            do (push index pipes))
    (setf pipes (nreverse pipes))
    (loop for (left right) on pipes
          while right
          do (let* ((raw-start (1+ left))
                    (raw-end right)
                    (start (loop for i from raw-start below raw-end
                                 while (member (char line i) '(#\Space #\Tab))
                                 finally (return i)))
                    (end (loop for i from (1- raw-end) downto start
                               while (member (char line i) '(#\Space #\Tab))
                               finally (return (1+ i)))))
               (push (list start end) cells)))
    (nreverse cells)))

(defun markdown-table-cell-at-column (line column)
  "LINE 的 COLUMN 落在第几个单元格；返回 (values index content-start content-end) 或 NIL。"
  (let ((ranges (markdown-table-cell-ranges line)))
    (loop for range in ranges
          for index from 0
          for (start end) = range
          when (<= start column (max start end))
            do (return (values index start end)))))

(defun markdown-table-cell-at-point (buffer)
  "当前光标所在的 (values block line cell-index start end)；不在表格里给 NIL。"
  (let* ((line (current-line-number buffer))
         (column (current-column buffer))
         (text (markdown-line-text buffer line))
         (block (markdown-block-at-line buffer line)))
    (when (and block (eq (getf block :kind) :table))
      (multiple-value-bind (index start end)
          (markdown-table-cell-at-column text column)
        (when index
          (let ((line-start (markdown-line-start-offset
                             (buffer-text buffer) line)))
            (values block line index
                    (+ line-start start) (+ line-start end))))))))

(defun markdown-set-table-cell (buffer line index new-text)
  "把 LINE 第 INDEX 个单元格的内容换成 NEW-TEXT，只改这一小段源码。"
  (let* ((text (markdown-line-text buffer line))
         (ranges (markdown-table-cell-ranges text))
         (range (nth index ranges)))
    (unless range
      (error "表格第 ~a 行没有第 ~a 个单元格。" (1+ line) (1+ index)))
    (destructuring-bind (start end) range
      (let ((line-start (markdown-line-start-offset
                         (buffer-text buffer) line)))
        (markdown-replace-offsets buffer (+ line-start start)
                                  (+ line-start end)
                                  new-text)
        (values index new-text)))))

(defun markdown-table-move-cell (buffer delta)
  "把光标移到当前表格的上/下一个单元格。"
  (multiple-value-bind (block line index start end)
      (markdown-table-cell-at-point buffer)
    (when block
      (let* ((text (markdown-line-text buffer line))
             (ranges (markdown-table-cell-ranges text))
             (next (mod (+ index delta) (length ranges)))
             (range (nth next ranges)))
        (destructuring-bind (next-start next-end) range
          (declare (ignore next-end))
          (move-cursor-to-line (point buffer) line next-start)
          next)))))

;;; ---------------------------------------------------------------------------
;;; 链接
;;; ---------------------------------------------------------------------------

(defun markdown-wrap-link (buffer url)
  "把选区包成 `[文字](URL)`；URL 为空只保留文字。"
  (multiple-value-bind (start end) (markdown-region-offsets buffer)
    (let ((selected (subseq (buffer-text buffer) start end)))
      (markdown-replace-offsets
       buffer start end
       (if (plusp (length url))
           (format nil "[~a](~a)" selected url)
           selected)))))

;;; ---------------------------------------------------------------------------
;;; 命令与按键
;;; ---------------------------------------------------------------------------

(defmacro define-markdown-structure-command (name args &body body)
  "定义一个 markdown 内部命令 + 用户命令；BODY 在 buffer 绑定时跑。"
  (let ((display-name
          (substitute #\Space #\- (string-capitalize (symbol-name name)))))
    `(progn
       (eikonal.api:define-internal-command
           (,(intern (format nil "COM-~a" (symbol-name name)) :eikonal.markdown)
            :name ,display-name
            :command-table markdown-table)
           ,args
         (let ((buffer (current-buffer)))
           (if buffer
               (progn ,@body)
               (eikonal.esclados.minibuffer:display-message "当前没有缓冲区"))))
       (eikonal.api:define-user-command (,name
                                         :name ,display-name
                                         :command-table markdown-table)
           ,args
         (let ((buffer (current-buffer)))
           (if buffer
               (progn ,@body)
               (eikonal.esclados.minibuffer:display-message "当前没有缓冲区")))))))

(define-markdown-structure-command markdown-bold ()
  (markdown-wrap-inline buffer "**" "**")
  (eikonal.esclados.minibuffer:display-message "Markdown 粗体已切换"))

(define-markdown-structure-command markdown-italic ()
  (markdown-wrap-inline buffer "_" "_")
  (eikonal.esclados.minibuffer:display-message "Markdown 斜体已切换"))

(define-markdown-structure-command markdown-code ()
  (markdown-wrap-inline buffer "`" "`")
  (eikonal.esclados.minibuffer:display-message "Markdown 行内代码已切换"))

(defun markdown-promote-current-heading (buffer)
  (let ((level (markdown-current-heading-level buffer)))
    (markdown-set-heading-level buffer (if level (max 1 (1- level)) 1))))

(defun markdown-demote-current-heading (buffer)
  (let ((level (markdown-current-heading-level buffer)))
    (markdown-set-heading-level buffer (if level (min 6 (1+ level)) 1))))

(define-markdown-structure-command markdown-promote-heading ()
  (markdown-promote-current-heading buffer)
  (eikonal.esclados.minibuffer:display-message "标题已升级"))

(define-markdown-structure-command markdown-demote-heading ()
  (markdown-demote-current-heading buffer)
  (eikonal.esclados.minibuffer:display-message "标题已降级"))

(defun markdown-heading-level-command (buffer level)
  (markdown-set-heading-level buffer level)
  (eikonal.esclados.minibuffer:display-message "标题级别：~a" level))

(define-markdown-structure-command markdown-heading-level-1 ()
  (markdown-heading-level-command buffer 1))

(define-markdown-structure-command markdown-heading-level-2 ()
  (markdown-heading-level-command buffer 2))

(define-markdown-structure-command markdown-heading-level-3 ()
  (markdown-heading-level-command buffer 3))

(define-markdown-structure-command markdown-heading-level-4 ()
  (markdown-heading-level-command buffer 4))

(define-markdown-structure-command markdown-heading-level-5 ()
  (markdown-heading-level-command buffer 5))

(define-markdown-structure-command markdown-heading-level-6 ()
  (markdown-heading-level-command buffer 6))

(define-markdown-structure-command markdown-toggle-bullet ()
  (markdown-toggle-bullet-line buffer)
  (eikonal.esclados.minibuffer:display-message "列表标记已切换"))

(define-markdown-structure-command markdown-toggle-quote ()
  (markdown-prefix-lines buffer "> ")
  (eikonal.esclados.minibuffer:display-message "引用标记已切换"))

(define-markdown-structure-command markdown-toggle-fence ()
  (markdown-wrap-fence buffer)
  (eikonal.esclados.minibuffer:display-message "代码围栏已切换"))

(define-markdown-structure-command markdown-insert-link ()
  (let* ((frame eikonal.clim:*application-frame*)
         (url (read-minibuffer-line
               (eikonal.clim:frame-standard-input frame) "URL: ")))
    (if url
        (progn
          (markdown-wrap-link buffer url)
          (eikonal.esclados.minibuffer:display-message "链接已插入"))
        (eikonal.esclados.minibuffer:display-message "取消"))))

(define-markdown-structure-command markdown-table-edit-cell ()
  (multiple-value-bind (block line index start end)
      (markdown-table-cell-at-point buffer)
    (declare (ignore block start end))
    (if (null block)
        (eikonal.esclados.minibuffer:display-message "光标不在表格里")
        (let* ((frame eikonal.clim:*application-frame*)
               (current (subseq (buffer-text buffer) start end))
               (new (read-minibuffer-line
                     (eikonal.clim:frame-standard-input frame)
                     (format nil "Cell ~a: " (1+ index))
                     :default current)))
          (if new
              (progn
                (markdown-set-table-cell buffer line index new)
                (eikonal.esclados.minibuffer:display-message "单元格已更新"))
              (eikonal.esclados.minibuffer:display-message "取消"))))))

(define-markdown-structure-command markdown-table-next-cell ()
  (if (markdown-table-move-cell buffer 1)
      (eikonal.esclados.minibuffer:display-message "下一个单元格")
      (eikonal.esclados.minibuffer:display-message "光标不在表格里")))

(define-markdown-structure-command markdown-table-previous-cell ()
  (if (markdown-table-move-cell buffer -1)
      (eikonal.esclados.minibuffer:display-message "上一个单元格")
      (eikonal.esclados.minibuffer:display-message "光标不在表格里")))

;;; 按键：C-c 前缀留给 Markdown 结构命令；原有的 C-c C-p / C-c C-n / C-c C-t 不动。
(bind-key 'markdown-table '((#\c :control) (#\b :control)) 'markdown-bold)
(bind-key 'markdown-table '((#\c :control) (#\i :control)) 'markdown-italic)
(bind-key 'markdown-table '((#\c :control) (#\c :control)) 'markdown-code)
(bind-key 'markdown-table '((#\c :control) (#\u :control)) 'markdown-toggle-bullet)
(bind-key 'markdown-table '((#\c :control) (#\q :control)) 'markdown-toggle-quote)
(bind-key 'markdown-table '((#\c :control) (#\f :control)) 'markdown-toggle-fence)
(bind-key 'markdown-table '((#\c :control) (#\l :control)) 'markdown-insert-link)
(bind-key 'markdown-table '((#\c :control) (#\e :control)) 'markdown-table-edit-cell)
(bind-key 'markdown-table '((#\c :control) (#\< :meta)) 'markdown-promote-heading)
(bind-key 'markdown-table '((#\c :control) (#\> :meta)) 'markdown-demote-heading)
