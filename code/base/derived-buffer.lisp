;;;; 派生缓冲区的整体重建（RAW-WRITE 的唯一允许处）。
;;;;
;;;; 聊天 transcript 这类缓冲区是**派生**的：内容由 document 重新生成，不是用户正文。
;;;; 整体重建要走 Cluffer 的原始写（一次 gap move 清一行、拼行），逐字符走协议在长
;;;; transcript 上是一个字符一个 EDIT:PERFORM（740k 字符 ≈ 3 秒）。这些原语集中在这里，
;;;; 别的模块不许再直接写 Cluffer（`check-document-write-paths` 盯着白名单）。
;;;;
;;;; 约定：调用方负责收尾（`NOTE-WHOLE-BUFFER-CHANGE` / 刷新装饰），这里只清文本。
(cl:in-package #:eikonal.base)

(defun %clear-line-items (line)
  "Remove every item from LINE and keep the buffer's item counts honest.

CLEAR-LINE is a direct cluffer edit, so unlike INSERT-ITEM/DELETE-ITEM it does
not update the node's ITEM-COUNT; the transcript buffer asks for the buffer's
total item count when it moves the point to the end, and a stale count there is
exactly the kind of error that shows up as \"end of buffer\" in the middle of the
text.
"
  (let ((old (eikonal.cluffer:item-count line)))
    (eikonal.cluffer:clear-line line)
    (unless (zerop old)
      (eikonal.cluffer.internal:notify-item-count-changed
       (eikonal.cluffer.internal:dock line) (- old)))
    old))

(defun clear-buffer-text (buffer)
  "Drop BUFFER's text, line by line, leaving one empty line.

The old REPLACE-BUFFER-TEXT deleted one item at a time; for a long transcript
that is one EDIT:PERFORM per character (740k characters ≈ 3 seconds).  Clearing
a line is a single gap move, and the joins below concatenate empty lines, so the
whole clear is proportional to the number of LINES, not characters.

document 存储的 buffer（text-buffer）一次 replace 清空，不做逐行 gap move。
"
  (when (typep buffer 'doc:document)
    (let ((count (doc:document-node-count buffer)))
      (when (plusp count)
        (doc:with-document-transaction (buffer)
          (doc:document-replace
           buffer
           (doc:make-document-range
            (doc:make-document-position 0 0)
            (doc:make-document-position count 0))
           '()))))
    (doc:document-clear-annotations buffer)
    (return-from clear-buffer-text buffer))
  (let ((line-count (eikonal.cluffer:line-count buffer)))
    (dotimes (index line-count)
      (%clear-line-items (eikonal.cluffer:find-line buffer index)))
    ;; All lines are empty now: joining two empty lines is a vector
    ;; concatenation of length 0, so this is cheap even for 20k lines.
    (loop while (> (eikonal.cluffer:line-count buffer) 1)
          do (eikonal.cluffer:join-line
              (eikonal.cluffer:find-line buffer
                                          (- (eikonal.cluffer:line-count buffer) 2))))
    (clear-decorations buffer)
    buffer))

(defun truncate-buffer-at (buffer line column)
  "Delete BUFFER's text from (LINE, COLUMN) to the end.

The current line is cut with one bulk gap move; the following lines are cleared
and joined away as empty lines (see CLEAR-BUFFER-TEXT).  Leaves the point on
LINE/COLUMN when it was after the cut.
"
  (when (typep buffer 'doc:document)
    (let* ((line (min line (1- (text-document-line-count buffer))))
           (start (document-line-column-position buffer line column))
           (end (doc:make-document-position (doc:document-node-count buffer) 0)))
      (when (doc:position< start end)
        (doc:with-document-transaction (buffer)
          (doc:document-delete buffer (doc:make-document-range start end))))
      (doc:document-clear-annotations buffer)
      (return-from truncate-buffer-at buffer)))
  (let* ((line-object (eikonal.cluffer:find-line buffer line))
         (old (eikonal.cluffer:item-count line-object)))
    (when (< column old)
      (eikonal.cluffer:delete-items-at-position line-object column
                                                 (- old column))
      (eikonal.cluffer.internal:notify-item-count-changed
       (eikonal.cluffer.internal:dock line-object) (- old column))))
  (let ((line-count (eikonal.cluffer:line-count buffer)))
    (loop for index from (1+ line) below line-count
          do (%clear-line-items (eikonal.cluffer:find-line buffer index))))
  (loop while (> (eikonal.cluffer:line-count buffer) (1+ line))
        do (eikonal.cluffer:join-line
            (eikonal.cluffer:find-line buffer
                                        (- (eikonal.cluffer:line-count buffer) 2))))
  (clear-decorations buffer)
  buffer)
