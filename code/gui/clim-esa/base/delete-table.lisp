;;; delete-table 命令表：按 item/word/line/region 等单位删除、剪切、复制与粘贴
;;; （com-delete 系、com-kill-line、com-copy、com-unkill 等），并把一次删除描述的
;;; 位置交给 base 的装饰调整函数。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table delete-table)

(defmacro define-delete-command (name (&rest extra-parameters) &body body)
  `(define-buffer-command (,name delete-table) ,extra-parameters
     ,@body))

;;; What a deletion of a single item is about to remove, described so that the
;;; decorations can be moved afterwards: either an item inside a line, or the
;;; newline between two lines (which is what deleting at the end of a line, or at
;;; the start of the next one, amounts to).
;;;
;;;   (:items LINE COLUMN COUNT)
;;;   (:newline JOINED-LINE LINE-LENGTH)   ; the newline after JOINED-LINE
;;;
;;; Anything else - words, sentences, regions - is reported as NIL and left
;;; alone.
(defun decorated-deletion (buffer unit direction)
  (when (eq unit 'edit:item)
    (let* ((cursor (edit:point buffer))
           (line-number (eikonal.cluffer:line-number cursor))
           (column-number (eikonal.cluffer:cursor-position cursor))
           (line (eikonal.cluffer:find-line buffer line-number))
           (item-count (eikonal.cluffer:item-count line))
           (line-count (eikonal.cluffer:line-count buffer)))
      (case direction
        (:forward (cond ((< column-number item-count)
                         (list :items line-number column-number 1))
                        ((< line-number (1- line-count))
                         (list :newline line-number item-count))))
        (:backward (cond ((plusp column-number)
                          (list :items line-number (1- column-number) 1))
                         ((plusp line-number)
                          (list :newline (1- line-number)
                                (eikonal.cluffer:item-count
                                 (eikonal.cluffer:find-line buffer (1- line-number)))))))))))

(define-delete-command com-delete (&key (unit 'unit) (direction 'direction))
  (let ((deletion (decorated-deletion buffer unit direction)))
    (edit:perform buffer 'edit:delete unit direction)
    ;; The text is gone, so the decorations move with what is left of it.
    (when deletion
      (ecase (first deletion)
        (:items (apply #'base:adjust-decorations-for-deletion buffer
                       (rest deletion)))
        (:newline (apply #'base:adjust-decorations-for-line-join buffer
                         (rest deletion)))))))

(define-command-specializations (delete-table com-delete)
  (com-kill-region      (:unit edit:region-or-item :direction :forward)  (#\w :control))
  ;; Buffer structure units
  (com-delete-item      (:unit edit:item           :direction :forward)  (#\d :control))
  (com-erase-item       (:unit edit:item           :direction :backward) #\Backspace)
  (com-kill-line        (:unit edit:semi-line      :direction :forward)  (#\k :control))
  ;; TODO line backward is C-0 C-k in Emacs
  (com-erase-buffer     (:unit edit:buffer         :direction :forward))
  ;; Prose units
  (com-delete-word      (:unit edit:word           :direction :forward)  (#\d :meta))
  (com-erase-word       (:unit edit:word           :direction :backward) (#\Backspace :meta))
  (com-delete-sentence  (:unit edit:sentence       :direction :forward))
  (com-erase-sentence   (:unit edit:sentence       :direction :backward))
  (com-delete-paragraph (:unit edit:paragraph      :direction :forward))
  (com-erase-paragraph  (:unit edit:paragraph      :direction :backward))
  ;; Expression
  (com-delete-expression-forward  (:unit edit.exp:expression :direction :forward)  (#\k :control :meta))
  (com-delete-expression-backward (:unit edit.exp:expression :direction :backward) (#\Backspace :control :meta)))

(define-delete-command com-delete-indentation ()
  (edit:perform buffer 'edit:delete-indentation))
(bind-key 'delete-table '(#\^ :meta) 'com-delete-indentation)

(define-delete-command com-delete-trailing-spaces ()
  (edit:perform buffer 'edit:delete-trailing-whitespace))

(define-delete-command com-fixup-whitespace ()
  (edit:perform buffer 'edit:fixup-whitespace))

;;; Copying and inserting

(define-delete-command com-copy ()
  (edit:perform buffer 'edit:copy edit:region :forward))
(bind-key 'delete-table '(#\w :meta) 'com-copy)

(define-delete-command com-unkill ()
  (edit:perform buffer 'edit:yank :forward))
(bind-key 'delete-table '(#\y :control) 'com-unkill)
