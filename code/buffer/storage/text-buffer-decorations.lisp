;;; TEXT-BUFFER-DECORATIONS：text-buffer 的 span 唯一存储是 document annotations。
;;;
;;; decorations 是 annotations 的 (行, 列) 投影（见 EIKONAL.BUFFER 的
;;; DECORATIONS.LISP），不再有第二份可写列表。这里只保留 text-buffer 专属的策略：
;;;
;;;   * annotation-only 变更不算内容改版（不前进 revision）；
;;;   * content edit / undo / redo / rollback 会 bump decoration-change serial，
;;;     即使 annotations 不再由单独一份 decorations 镜像平移；
;;;   * text-buffer 的 (行, 列) 投影只表达根级位置，块内注解由 tree document 承担。
(cl:in-package #:eikonal.buffer)

(defmethod doc:document-annotation-change-bumps-revision-p ((buffer text-buffer))
  "annotations of a text-buffer are view state (decorations); revision is content."
  (declare (ignore buffer))
  nil)

(defmethod doc:document-add-annotation ((buffer text-buffer) annotation)
  "Reject nested endpoints: text-buffer decorations project to (line, column)."
  (dolist (position (list (doc:annotation-start annotation)
                          (doc:annotation-end annotation)))
    (when (> (length (doc:document-position-path position)) 1)
      (error 'doc:document-boundary-error :document buffer :position position)))
  (call-next-method))

;;; Content edits and history moves must invalidate views even when the
;;; annotation list itself was only remapped.  The serial is the view signal;
;;; the line number is deliberately conservative (0 == whole buffer).
(defmethod doc:document-transaction-commit :after ((buffer text-buffer) transaction)
  (declare (ignore transaction))
  (note-decoration-change buffer 0))

(defmethod doc:document-transaction-rollback :after ((buffer text-buffer) transaction)
  (declare (ignore transaction))
  (note-decoration-change buffer 0))

(defmethod doc:document-undo :after ((buffer text-buffer))
  (note-decoration-change buffer 0))

(defmethod doc:document-redo :after ((buffer text-buffer))
  (note-decoration-change buffer 0))
