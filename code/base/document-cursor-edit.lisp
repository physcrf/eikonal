;;; DOCUMENT-CURSOR-EDIT：document cursor 的插入/删除原语（DS1 P2）。
;;;
;;; 位置模型见 DOCUMENT-CURSOR.LISP：cursor 只存一个 document position，行/列由
;;; TEXT-DOCUMENT 的行索引派生。这里的每条操作都是一个 document 事务（一条撤销）；
;;; 删除之后光标按 (行, 列) 重算——把「行尾缺口」存成节点下标再合行会指到错误的列。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 边界
;;; ---------------------------------------------------------------------------

(defmethod edit:cursor-at-end-of-buffer-p ((cursor document-cursor))
  (let* ((document (document-cursor-document cursor))
         (line (edit:cursor-line-number cursor))
         (column (edit:cursor-column cursor))
         (last-line (1- (text-document-line-count document))))
    (and (= line last-line)
         (= column (%line-item-count document last-line)))))

;;; ---------------------------------------------------------------------------
;;; 插入
;;; ---------------------------------------------------------------------------

(defun %document-cursor-insert (cursor text)
  "在 CURSOR 处插入 TEXT（可含换行）；返回 CURSOR。"
  (unless (plusp (length text))
    (return-from %document-cursor-insert cursor))
  (let* ((document (document-cursor-document cursor))
         (position (document-cursor-position cursor))
         (new (doc:document-insert document position
                                   (list (doc:make-text-run text)))))
    (setf (document-cursor-position cursor) new)
    cursor))

(defun %items-text (items)
  "insert-items 的 ITEMS → 字符串；只支持字符。"
  (with-output-to-string (out)
    (map nil (lambda (item)
               (unless (characterp item)
                 (error "DOCUMENT-CURSOR 暂时只能插入字符，收到 ~s（DS1 P3 再接对象）。"
                        item))
               (write-char item out))
         items)))

(defmethod edit:insert-item ((cursor document-cursor) (item t))
  (%document-cursor-insert cursor (string item)))

(defmethod edit:insert-newline ((cursor document-cursor))
  (%document-cursor-insert cursor (string #\Newline)))

(defmethod edit:insert-items ((cursor document-cursor) (items string)
                              &key (start 0) end)
  (%document-cursor-insert cursor (subseq items start end)))

(defmethod edit:insert-items ((cursor document-cursor) (items list)
                              &key (start 0) end)
  (%document-cursor-insert cursor (%items-text (subseq items start end))))

(defmethod edit:insert-items ((cursor document-cursor) (items vector)
                              &key (start 0) end)
  (%document-cursor-insert cursor (%items-text (subseq items start end))))

;;; ---------------------------------------------------------------------------
;;; 命令层入口：insert-nodes-at-cursor
;;; ---------------------------------------------------------------------------

(defun %document-cursor-insert-nodes (buffer cursor nodes)
  "在 CURSOR 处插入 NODES（text-run / line-break），返回 (values position line column)。"
  (let ((text (%text-document-nodes-text nodes)))
    (if (zerop (length text))
        (multiple-value-bind (line column)
            (text-document-line-column buffer (document-cursor-position cursor))
          (values (document-cursor-position cursor) line column))
        (let ((new (doc:document-insert buffer (document-cursor-position cursor)
                                        (list (doc:make-text-run text)))))
          (setf (document-cursor-position cursor) new)
          (multiple-value-bind (line column)
              (text-document-line-column buffer new)
            (values new line column))))))

;;; ---------------------------------------------------------------------------
;;; 文件载入
;;; ---------------------------------------------------------------------------

(defmethod fill-buffer-from-stream ((cursor document-cursor) stream)
  "把 STREAM 的剩余字符插到 CURSOR 处（file I/O 的载入路径）。

file-io 只是「读盘 → 往光标处填」；对 text-buffer，光标是 document cursor，
这里读完整块再插一次，比逐字符走 text.editing 少一堆事务。"
  (let ((text (with-output-to-string (out)
                (let ((chunk (make-string 8192)))
                  (loop for count = (read-sequence chunk stream)
                        while (plusp count)
                        do (write-string chunk out :end count))))))
    (%document-cursor-insert cursor text)
    cursor))

;;; ---------------------------------------------------------------------------
;;; 删除
;;; ---------------------------------------------------------------------------

(defmethod edit:delete-item-forward ((cursor document-cursor))
  (let* ((document (document-cursor-document cursor))
         (position (document-cursor-position cursor))
         (line (edit:cursor-line-number cursor))
         (column (edit:cursor-column cursor))
         (width (edit:buffer-line-width document line)))
    (cond
      ((< column width)
       (doc:document-delete
        document
        (doc:make-document-range position
                                 (text-document-position document line (1+ column))))
       (setf (document-cursor-position cursor)
             (text-document-position document line column)))
      ((< line (1- (text-document-line-count document)))
       (doc:document-delete
        document
        (doc:make-document-range position
                                 (text-document-position document (1+ line) 0)))
       (setf (document-cursor-position cursor)
             (text-document-position document line column)))
      (t
       (error 'document-cursor-boundary-error :direction :forward)))
    cursor))

(defmethod edit:delete-item-backward ((cursor document-cursor))
  (let* ((document (document-cursor-document cursor))
         (position (document-cursor-position cursor))
         (line (edit:cursor-line-number cursor))
         (column (edit:cursor-column cursor))
         (previous-width (and (plusp line)
                              (edit:buffer-line-width document (1- line))))
         (start
           (cond
             ((plusp column)
              (text-document-position document line (1- column)))
             ((plusp line)
              (text-document-position document (1- line) previous-width))
             (t
              (error 'document-cursor-boundary-error :direction :backward)))))
    (doc:document-delete document (doc:make-document-range start position))
    ;; 位置要按 (行, 列) 重算：删除把断行合掉后，原来指向 line-break 的位置会指到
    ;; 合并后新行的行尾（列就错了）。
    (setf (document-cursor-position cursor)
          (if (plusp column)
              (text-document-position document line (1- column))
              (text-document-position document (1- line) previous-width)))
    cursor))

;;; ---------------------------------------------------------------------------
;;; 选区
;;; ---------------------------------------------------------------------------

(defun document-cursor-region (site)
  "SITE 的 point/mark 顺序化成 (values start-position end-position)；没有 mark 给 NIL。"
  (let ((point (edit:point site))
        (mark (edit:mark site)))
    (when (and (edit:mark-active-p site) mark)
      (if (edit:cursor-before-p mark point)
          (values (document-cursor-position mark)
                  (document-cursor-position point))
          (values (document-cursor-position point)
                  (document-cursor-position mark))))))
