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

与解析层共用 `MARKDOWN-TABLE-CELL-RANGES-IN-LINE`：首尾竖线可有可无，转义
`\|` 不切开，空单元给 start=end。整行先去掉两端空白再切，和解析层
`MARKDOWN-MD-TABLE-CELLS` 的预处理一致；否则缩进的 `  | a | b |` 会被当成
多一个空首格，结构编辑就会改错偏移。"
  (let* ((length (length line))
         (start (or (position-if-not
                     (lambda (character)
                       (member character '(#\Space #\Tab)))
                     line)
                    length))
         (end (or (position-if-not
                   (lambda (character)
                     (member character '(#\Space #\Tab)))
                   line :from-end t)
                  start)))
    (if (= start end)
        (list (list start start))
        (mapcar (lambda (range)
                  (list (+ start (first range))
                        (+ start (second range))))
                (markdown-table-cell-ranges-in-line
                 (subseq line start (1+ end)))))))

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
;;; 表格结构编辑：插/删行、插/删列、对齐循环
;;;
;;; 所有结构命令先验证完整，再在一次 document 事务里按源码偏移从后往前改；这样
;;; 一次命令只产生一个撤销步，中途失败由事务回滚，不会留下半截表格。
;;; ---------------------------------------------------------------------------

(defun markdown-table-pipe-positions (line)
  "LINE 里所有未转义 `|` 的下标；`\\|` 与 `\\\\` 按解析层同样的规则跳过。"
  (let ((positions '())
        (index 0)
        (length (length line)))
    (loop while (< index length)
          do (let ((character (char line index)))
               (cond
                 ((char= character #\\)
                  (incf index 2))
                 ((char= character #\|)
                  (push index positions)
                  (incf index))
                 (t
                  (incf index)))))
    (nreverse positions)))

(defun markdown-table-cell-pipes (line start end)
  "目标单元格内容区间 [START,END) 前后的分隔竖线下标：前一条、后一条。"
  (let ((previous nil)
        (next nil))
    (dolist (pipe (markdown-table-pipe-positions line))
      (cond ((< pipe start)
             (setf previous pipe))
            ((and (null next) (>= pipe end))
             (setf next pipe))))
    (values previous next)))

(defun markdown-table-cell-insertion (line index side separator-p)
  "在 LINE 的第 INDEX 个单元格 SIDE 侧插入一个空单元格，返回 (values 偏移 文本)。

偏移相对行首；只插一个竖线/空格的小片段。SEPARATOR-P 时新单元格写成 `---`，
否则是空内容。首列无左竖线、末列无右竖线时补一条边界竖线，保证新行仍是合法表格行。"
  (let* ((ranges (markdown-table-cell-ranges line))
         (range (nth index ranges)))
    (unless range
      (error "表格行没有第 ~a 个单元格。" (1+ index)))
    (destructuring-bind (start end) range
      (multiple-value-bind (previous next)
          (markdown-table-cell-pipes line start end)
        (ecase side
          (:left
           (if previous
               (values (1+ previous)
                       (if separator-p " --- |" "  |"))
               (values 0
                       (if separator-p "| --- | " "|  | "))))
          (:right
           (if next
               (values (1+ next)
                       (if separator-p " --- |" "  |"))
               (values (length line)
                       (if separator-p " | --- |" " |  |")))))))))

(defun markdown-table-cell-deletion (line index)
  "删掉 LINE 的第 INDEX 个单元格及一条相邻竖线，返回 (values 偏移 长度)。

首列没有左竖线时保留它后面的分隔竖线改作新的左边界；末列没有右竖线时保留前一条
竖线作新的右边界。这样删列后每行仍是有竖线的合法表格行。"
  (let* ((ranges (markdown-table-cell-ranges line))
         (range (nth index ranges)))
    (unless range
      (error "表格行没有第 ~a 个单元格。" (1+ index)))
    (destructuring-bind (start end) range
      (multiple-value-bind (previous next)
          (markdown-table-cell-pipes line start end)
        (cond
          ((and (zerop index) (null previous))
           (unless next
             (error "表格行没有可保留的分隔竖线。"))
           (values 0 next))
          ((null previous)
           (error "表格行没有第 ~a 个单元格的前分隔竖线。" (1+ index)))
          ((null next)
           (values (1+ previous) (- (length line) (1+ previous))))
          (t
           (values (1+ previous) (- (1+ next) (1+ previous)))))))))

(defun markdown-table-line-range (buffer block)
  "BLOCK 在 BUFFER 里覆盖的 (values 首行 末行)，0 起、含首尾。"
  (let* ((text (buffer-text buffer))
         (start (or (getf block :source-start) 0))
         (end (or (getf block :source-end) start)))
    (multiple-value-bind (start-line start-column)
        (markdown-offset-line-column text start)
      (declare (ignore start-column))
      (multiple-value-bind (end-line end-column)
          (markdown-offset-line-column text end)
        (declare (ignore end-column))
        (values start-line end-line)))))

(defun markdown-table-context (buffer)
  "当前光标所在表格的 (values 块 行 列号 内容起点 内容终点 表首行 表末行)。

光标不在表格里、或行/列已经超出表格时给 NIL（不报错），方便命令层先判断再动手。"
  (multiple-value-bind (block line index start end)
      (markdown-table-cell-at-point buffer)
    (when block
      (multiple-value-bind (table-start table-end)
          (markdown-table-line-range buffer block)
        (when (and (<= table-start line) (<= line table-end))
          (values block line index start end table-start table-end))))))

(defun markdown-require-table-context (buffer)
  "像 MARKDOWN-TABLE-CONTEXT，但不在表格里时直接报错（调用前还没改任何源码）。"
  (multiple-value-bind (block line index start end table-start table-end)
      (markdown-table-context buffer)
    (unless block
      (error "光标不在表格里。"))
    (values block line index start end table-start table-end)))

(defun markdown-table-apply-edits (buffer edits)
  "把 EDITS（(起点 终点 新文本) 的绝对偏移表）在一次事务里从后往前写回 BUFFER。

从后往前写保证前面的偏移在后面的编辑之后仍然有效；整个 BODY 在一个 document
事务里，命令只产生一个撤销步，任何一步失败都会回滚全部改动。"
  (when edits
    (with-document-transaction (buffer)
      (dolist (edit (sort (copy-list edits) #'> :key #'first))
        (destructuring-bind (start end new-text) edit
          (markdown-replace-offsets buffer start end new-text))))))

(defun markdown-table-insert-row (buffer position)
  "在光标所在的表格行上方/下方插入一个空行；POSITION 是 :ABOVE 或 :BELOW。

表头/分隔行没有“上方”（那会破坏表头 + 分隔行结构）；表头/分隔行的“下方”统一
落在分隔行之后，也就是第一条数据行。"
  (multiple-value-bind (block line index start end table-start table-end)
      (markdown-require-table-context buffer)
    (declare (ignore index start end table-end))
    (let* ((text (buffer-text buffer))
           (relative (- line table-start))
           (row (markdown-md-table-row
                 (make-list (length (getf block :header)) :initial-element ""))))
      (ecase position
        (:above
         (when (<= relative 1)
           (error "不能把数据行插到表头或分隔行上方。"))
         (let ((offset (markdown-line-start-offset text line)))
           (markdown-table-apply-edits
            buffer
            (list (list offset offset (format nil "~a~%" row))))))
        (:below
         (let* ((anchor (if (<= relative 1) (1+ table-start) line))
                (offset (markdown-line-end-offset text anchor)))
           (markdown-table-apply-edits
            buffer
            (list (list offset offset (format nil "~%~a" row))))))))))

(defun markdown-remove-table-row (buffer)
  "删除光标所在的数据行（连同它的换行）；表头/分隔行拒绝删除。"
  (multiple-value-bind (block line index start end table-start table-end)
      (markdown-require-table-context buffer)
    (declare (ignore block index start end))
    (when (<= (- line table-start) 1)
      (error "不能删除表头或分隔行。"))
    (let* ((text (buffer-text buffer))
           (line-start (markdown-line-start-offset text line))
           (line-end (markdown-line-end-offset text line))
           (delete-end (if (< line-end (length text)) (1+ line-end) line-end)))
      (markdown-table-apply-edits
       buffer
       (list (list line-start delete-end "")))
      (when (<= line table-end)
        (move-cursor-to-line (point buffer) (min line (1- table-end)) 0)))))

(defun markdown-table-insert-column (buffer side)
  "在光标所在列 SIDE 侧插入一列；SIDE 是 :LEFT 或 :RIGHT。

表头、分隔行和每条数据行都插入一个单元格；分隔行的新单元格是左对齐 `---`。
列数在所有行上同步变化，表格仍能按列数一致解析。"
  (multiple-value-bind (block line index start end table-start table-end)
      (markdown-require-table-context buffer)
    (declare (ignore block line start end))
    (let* ((text (buffer-text buffer))
           (edits '()))
      (loop for current from table-start to table-end
            for current-text = (markdown-line-text buffer current)
            for separator-p = (= current (1+ table-start))
            while (nth index (markdown-table-cell-ranges current-text))
            do (multiple-value-bind (offset insertion)
                   (markdown-table-cell-insertion
                    current-text index side separator-p)
                 (let ((absolute (+ (markdown-line-start-offset text current)
                                    offset)))
                   (push (list absolute absolute insertion) edits))))
      (unless (= (length edits) (1+ (- table-end table-start)))
        (error "表格各行的列数不一致，无法插入列。"))
      (markdown-table-apply-edits buffer edits))))

(defun markdown-remove-table-column (buffer)
  "删除光标所在的当前列（表头、分隔行和每条数据行一起删）。最后一列拒绝删除。"
  (multiple-value-bind (block line index start end table-start table-end)
      (markdown-require-table-context buffer)
    (declare (ignore line start end))
    (when (<= (length (getf block :header)) 1)
      (error "不能删除表格的最后一列。"))
    (let* ((text (buffer-text buffer))
           (edits '()))
      (loop for current from table-start to table-end
            for current-text = (markdown-line-text buffer current)
            do (multiple-value-bind (offset length)
                   (markdown-table-cell-deletion current-text index)
                 (let ((absolute (+ (markdown-line-start-offset text current)
                                    offset)))
                   (push (list absolute (+ absolute length) "") edits))))
      (unless (= (length edits) (1+ (- table-end table-start)))
        (error "表格各行的列数不一致，无法删除列。"))
      (markdown-table-apply-edits buffer edits))))

(defun markdown-table-cycle-column-alignment (buffer)
  "把光标所在列的对齐按 :LEFT → :CENTER → :RIGHT → :LEFT 循环，重写分隔行对应格。"
  (multiple-value-bind (block line index start end table-start table-end)
      (markdown-require-table-context buffer)
    (declare (ignore block line start end table-end))
    (let* ((separator-line (1+ table-start))
           (separator-text (markdown-line-text buffer separator-line))
           (ranges (markdown-table-cell-ranges separator-text))
           (range (nth index ranges)))
      (unless range
        (error "分隔行没有第 ~a 个单元格。" (1+ index)))
      (destructuring-bind (cell-start cell-end) range
        (let* ((current (subseq separator-text cell-start cell-end))
               (align (markdown-md-table-align current))
               (next (ecase (or align :left)
                       (:left :center)
                       (:center :right)
                       (:right :left)))
               (replacement (ecase next
                              (:left "---")
                              (:center ":---:")
                              (:right "---:")))
               (absolute (+ (markdown-line-start-offset (buffer-text buffer)
                                                        separator-line)
                            cell-start)))
          (markdown-replace-offsets
           buffer absolute (+ absolute (- cell-end cell-start)) replacement))))))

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

(defun markdown-table-run-structure-command (buffer function message)
  "跑一个表格结构命令；失败时只显示消息，不动源码。"
  (handler-case
      (progn
        (funcall function buffer)
        (eikonal.esclados.minibuffer:display-message "~a" message))
    (error (condition)
      (eikonal.esclados.minibuffer:display-message "~a" condition))))

(define-markdown-structure-command markdown-table-insert-row-above ()
  (markdown-table-run-structure-command
   buffer (lambda (buffer) (markdown-table-insert-row buffer :above))
   "已在上方插入表格行"))

(define-markdown-structure-command markdown-table-insert-row-below ()
  (markdown-table-run-structure-command
   buffer (lambda (buffer) (markdown-table-insert-row buffer :below))
   "已在下方插入表格行"))

(define-markdown-structure-command markdown-table-delete-row ()
  (markdown-table-run-structure-command
   buffer #'markdown-remove-table-row "已删除表格行"))

(define-markdown-structure-command markdown-table-insert-column-left ()
  (markdown-table-run-structure-command
   buffer (lambda (buffer) (markdown-table-insert-column buffer :left))
   "已在左侧插入表格列"))

(define-markdown-structure-command markdown-table-insert-column-right ()
  (markdown-table-run-structure-command
   buffer (lambda (buffer) (markdown-table-insert-column buffer :right))
   "已在右侧插入表格列"))

(define-markdown-structure-command markdown-table-delete-column ()
  (markdown-table-run-structure-command
   buffer #'markdown-remove-table-column "已删除表格列"))

(define-markdown-structure-command markdown-table-cycle-alignment ()
  (markdown-table-run-structure-command
   buffer #'markdown-table-cycle-column-alignment "表格列对齐已循环"))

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
