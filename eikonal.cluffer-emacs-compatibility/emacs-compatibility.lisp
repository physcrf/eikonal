(cl:in-package #:eikonal.cluffer.emacs)

(defun forward-item (cursor)
  (cond ((eikonal.cluffer:end-of-buffer-p cursor)
	 (error 'eikonal.cluffer:end-of-buffer
		:buffer (eikonal.cluffer:buffer cursor)))
	((eikonal.cluffer:end-of-line-p cursor)
	 (let* ((this-line-number (eikonal.cluffer:line-number cursor))
		(buffer (eikonal.cluffer:buffer cursor))
		(next-line (eikonal.cluffer:find-line buffer (1+ this-line-number))))
	   (eikonal.cluffer:detach-cursor cursor)
	   (eikonal.cluffer:attach-cursor cursor next-line 0)))
	(t
	 (eikonal.cluffer:forward-item cursor))))

(defun backward-item (cursor)
  (cond ((eikonal.cluffer:beginning-of-buffer-p cursor)
	 (error 'eikonal.cluffer:beginning-of-buffer
		:buffer (eikonal.cluffer:buffer cursor)))
	((eikonal.cluffer:beginning-of-line-p cursor)
	 (let* ((this-line-number (eikonal.cluffer:line-number cursor))
		(buffer (eikonal.cluffer:buffer cursor))
		(prev-line (eikonal.cluffer:find-line buffer (1- this-line-number)))
		(end (eikonal.cluffer:item-count prev-line)))
	   (eikonal.cluffer:detach-cursor cursor)
	   (eikonal.cluffer:attach-cursor cursor prev-line end)))
	(t
	 (eikonal.cluffer:backward-item cursor))))

(defun item-before-cursor (cursor)
  (cond ((eikonal.cluffer:beginning-of-buffer-p cursor)
	 (error 'eikonal.cluffer:beginning-of-buffer
		:buffer (eikonal.cluffer:buffer cursor)))
	((eikonal.cluffer:beginning-of-line-p cursor)
	 #\Newline)
	(t
	 (eikonal.cluffer:item-before-cursor cursor))))

(defun item-after-cursor (cursor)
  (cond ((eikonal.cluffer:end-of-buffer-p cursor)
	 (error 'eikonal.cluffer:end-of-buffer
		:buffer (eikonal.cluffer:buffer cursor)))
	((eikonal.cluffer:end-of-line-p cursor)
	 #\Newline)
	(t
	 (eikonal.cluffer:item-after-cursor cursor))))

(defun insert-item (cursor item)
  (cond ((eql item #\Newline)
	 (eikonal.cluffer:split-line cursor))
	(t
	 (eikonal.cluffer:insert-item cursor item))))

(defun delete-item (cursor)
  (cond ((eikonal.cluffer:end-of-buffer-p cursor)
	 (error 'eikonal.cluffer:end-of-buffer
		:buffer (eikonal.cluffer:buffer cursor)))
	((eikonal.cluffer:end-of-line-p cursor)
	 (eikonal.cluffer:join-line cursor))
	(t
	 (eikonal.cluffer:delete-item cursor))))

(defun erase-item (cursor)
  (cond ((eikonal.cluffer:beginning-of-buffer-p cursor)
	 (error 'eikonal.cluffer:beginning-of-buffer
		:buffer (eikonal.cluffer:buffer cursor)))
	((eikonal.cluffer:beginning-of-line-p cursor)
	 (backward-item cursor)
	 (eikonal.cluffer:join-line cursor))
	(t
	 (eikonal.cluffer:erase-item cursor))))
