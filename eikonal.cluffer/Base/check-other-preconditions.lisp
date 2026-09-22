(cl:in-package #:eikonal.cluffer.base)

(defmethod (setf eikonal.cluffer:cursor-position) :before (new-position cursor)
  (when (minusp new-position)
    (error 'eikonal.cluffer:beginning-of-line))
  (when (> new-position (eikonal.cluffer:item-count (eikonal.cluffer:line cursor)))
    (error 'eikonal.cluffer:end-of-line)))

(defmethod eikonal.cluffer:item-at-position :before
    ((line eikonal.cluffer:line) position)
  (when (minusp position)
    (error 'eikonal.cluffer:beginning-of-line))
  (when (>= position (eikonal.cluffer:item-count line))
    (error 'eikonal.cluffer:end-of-line)))

(defmethod eikonal.cluffer:insert-item-at-position :before
    ((line eikonal.cluffer:line) item position)
  (when (minusp position)
    (error 'eikonal.cluffer:beginning-of-line))
  (when (> position (eikonal.cluffer:item-count line))
    (error 'eikonal.cluffer:end-of-line)))

(defmethod eikonal.cluffer:delete-item-at-position :before
    ((line eikonal.cluffer:line) position)
  (when (minusp position)
    (error 'eikonal.cluffer:beginning-of-line))
  (when (>= position (eikonal.cluffer:item-count line))
    (error 'eikonal.cluffer:end-of-line)))

(defmethod eikonal.cluffer:find-line :before ((buffer eikonal.cluffer:buffer) line-number)
  (when (minusp line-number)
    (error 'eikonal.cluffer:beginning-of-buffer))
  (when (>= line-number (eikonal.cluffer:line-count buffer))
    (error 'eikonal.cluffer:end-of-buffer)))

(defmethod eikonal.cluffer:attach-cursor :before
    ((cursor eikonal.cluffer:cursor) (line eikonal.cluffer:line) &optional position)
  (when (eikonal.cluffer:cursor-attached-p cursor)
    (error 'eikonal.cluffer:cursor-attached))
  (unless (or (null position) (<= 0 position (eikonal.cluffer:item-count line)))
    (error 'eikonal.cluffer:end-of-line)))

(defmethod eikonal.cluffer:detach-cursor :before ((cursor eikonal.cluffer:cursor))
  (unless (eikonal.cluffer:cursor-attached-p cursor)
    (error 'eikonal.cluffer:cursor-detached)))

(defmethod eikonal.cluffer:split-line-at-position :before
    ((line eikonal.cluffer:line) position)
  (when (minusp position)
    (error 'eikonal.cluffer:beginning-of-line))
  (when (> position (eikonal.cluffer:item-count line))
    (error 'eikonal.cluffer:end-of-line)))

(defmethod eikonal.cluffer:join-line :before ((line eikonal.cluffer:line))
  (when (eikonal.cluffer:last-line-p line)
    (error 'eikonal.cluffer:end-of-buffer)))
