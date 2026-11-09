;;; DOCUMENT-CURSOR-MOVE：delete/kill/case 的区间端点要按单位移动光标。
;;;
;;; text.editing 的单位移动只对 Cluffer cursor 有方法；document cursor 需要同一组
;;; line / semi-line / item 语义，delete-table 才能算出「这次 C-k / 删行删到哪里」。
;;; 词/句/段单位还没接（GUI 的 M-f/C-右 走 WB1 的 word-motion，不经过这里）。
(cl:in-package #:eikonal.base)

(defmethod edit:buffer-boundary-error-p ((condition document-cursor-boundary-error))
  "document cursor 的边界错误与 Cluffer 的 end/beginning-of-buffer 同义。"
  (declare (ignore condition))
  t)

;;; --- 单位移动：line / semi-line / item（delete/kill/case 的区间端点）-------------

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

