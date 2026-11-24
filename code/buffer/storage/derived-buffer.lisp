;;;; 派生缓冲区的整体重建（transcript 这类内容由 document 重新生成）。
;;;;
;;;; 聊天 transcript 是**派生**的：内容由 document 重新生成，不是用户正文。重建走
;;;; document 事务（一次 replace/delete），不逐字符 EDIT:PERFORM——长 transcript 上
;;;; 逐字符走协议是一个字符一次编辑。调用方负责收尾（NOTE-WHOLE-BUFFER-CHANGE /
;;;; 刷新装饰），这里只清文本。
;;;;
;;;; P4 收口：这里不再有 Cluffer 分支；BUFFER 必须是 document 存储的缓冲区
;;;; （text-buffer）。旧的 standard-buffer 调用已在 P3 迁走。
(cl:in-package #:eikonal.buffer)

(defun clear-buffer-text (buffer)
  "Drop BUFFER's text, leaving one empty line.  BUFFER 是 document 存储的缓冲区。"
  (check-type buffer doc:document)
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
  buffer)

(defun truncate-buffer-at (buffer line column)
  "Delete BUFFER's text from (LINE, COLUMN) to the end; leave the cursor put.

文档存储（text-buffer）：一次 document-delete 删到文档末尾，再清注解；行号夹到
最后一行，列超出本行时贴到行尾。
"
  (check-type buffer text-document)
  (let* ((line (min line (1- (text-document-line-count buffer))))
         (start (document-line-column-position buffer line column))
         (end (doc:make-document-position (doc:document-node-count buffer) 0)))
    (when (doc:position< start end)
      (doc:with-document-transaction (buffer)
        (doc:document-delete buffer (doc:make-document-range start end))))
    (doc:document-clear-annotations buffer)
    buffer))
