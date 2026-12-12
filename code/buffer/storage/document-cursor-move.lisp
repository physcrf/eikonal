;;; DOCUMENT-CURSOR-MOVE：delete/kill/case 的区间端点要按单位移动光标。
;;;
;;; text.editing 的单位移动在 document cursor 上要实现同一组 line / semi-line / item
;;; 语义，delete-table 才能算出「这次 C-k / 删行删到哪里」。
;;; 词/句/段单位还没接（GUI 的 M-f/C-右 走 WB1 的 word-motion，不经过这里）。
(cl:in-package #:eikonal.buffer)

(defmethod edit:buffer-boundary-error-p ((condition document-cursor-boundary-error))
  "document cursor 的边界错误，语义同旧 Cluffer 的 end/beginning-of-buffer。"
  (declare (ignore condition))
  t)

;;; --- 单位移动：line / semi-line / item（delete/kill/case 的区间端点）-------------

(defmethod edit:map-items
    (function (cursor document-cursor) (unit document-cursor)
     (direction (eql :forward)))
  (let ((clone (edit:clone-cursor cursor)))
    (loop until (edit:cursor-same-p clone unit)
          do (funcall function (if (edit:cursor-end-of-line-p clone)
                  #\Newline
                  (edit:cursor-item-after clone)))
             (edit:move-item-forward clone))))

(defmethod edit:map-items
    (function (cursor document-cursor) (unit document-cursor)
     (direction (eql :backward)))
  (let ((clone (edit:clone-cursor cursor)))
    (loop until (edit:cursor-same-p clone unit)
          do (funcall function (if (edit:cursor-beginning-of-line-p clone)
                  #\Newline
                  (edit:cursor-item-before clone)))
             (edit:move-item-backward clone))))

(defmethod edit::compute-region-arguments
    ((target document-cursor) (operation t) (unit document-cursor))
  "region 单位：按 document 顺序把两端排成 (start, end)。"
  (declare (ignore operation))
  (if (edit:cursor-before-p unit target)
      (values unit target)
      (values target unit)))

(defmethod edit:items ((cursor document-cursor) (unit t) (direction t))
  "document cursor 的 item 序列（整篇）；对象算一个 item，行间是 #\Newline。"
  (declare (ignore direction))
  (let* ((buffer (edit:cursor-buffer cursor))
         (line-count (edit:buffer-line-count buffer))
         (items '()))
    (dotimes (line line-count)
      (loop for item across (edit:buffer-line-items buffer line)
            do (push item items))
      (when (< line (1- line-count))
        (push #\Newline items)))
    (coerce (nreverse items) 'vector)))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:item)
                     (direction (eql :forward)))
  (edit:move-item-forward cursor))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:item)
                     (direction (eql :backward)))
  (edit:move-item-backward cursor))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:line)
                     (direction (eql :forward)))
  (let* ((buffer (edit:cursor-buffer cursor))
         (next (1+ (edit:cursor-line-number cursor))))
    (when (>= next (edit:buffer-line-count buffer))
      (error 'document-cursor-boundary-error :direction :forward))
    (edit:move-cursor-to-line
     cursor next
     (min (edit:cursor-column cursor)
          (edit:buffer-line-width buffer next)))))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:line)
                     (direction (eql :backward)))
  (let ((line (1- (edit:cursor-line-number cursor))))
    (when (minusp line)
      (error 'document-cursor-boundary-error :direction :backward))
    (edit:move-cursor-to-line
     cursor line
     (min (edit:cursor-column cursor)
          (edit:buffer-line-width (edit:cursor-buffer cursor) line)))))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:line-boundary) (direction t))
  (let* ((buffer (edit:cursor-buffer cursor))
         (line (edit:cursor-line-number cursor)))
    (edit:move-cursor-to-line
     cursor line
     (if (eq direction :forward)
         (edit:buffer-line-width buffer line)
         0))))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:buffer-boundary) (direction t))
  (let ((buffer (edit:cursor-buffer cursor)))
    (if (eq direction :forward)
        (edit:move-cursor-to-line
         cursor (1- (edit:buffer-line-count buffer))
         (edit:buffer-line-width buffer (1- (edit:buffer-line-count buffer))))
        (edit:move-cursor-to-line cursor 0 0))))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:semi-line)
                     (direction (eql :forward)))
  (let ((buffer (edit:cursor-buffer cursor)))
    (edit:move-cursor-to-line
     cursor (edit:cursor-line-number cursor)
     (edit:buffer-line-width buffer (edit:cursor-line-number cursor)))))

(defmethod edit:move ((cursor document-cursor)
                     (unit edit:semi-line)
                     (direction (eql :backward)))
  (edit:move-cursor-to-line cursor (edit:cursor-line-number cursor) 0))

;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
