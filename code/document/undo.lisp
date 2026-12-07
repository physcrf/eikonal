;;; Document-level undo and redo.
;;;
;;; A committed transaction (TRANSACTION.LISP) records what it inserted and what
;;; it removed, so it can be walked backwards and forwards without keeping a
;;; copy of the whole document.  The undo and redo stacks live on the document
;;; (SIMPLE-DOCUMENT has them) and hold transactions, newest first.
;;;
;;; **Annotations come from the transaction snapshot, not from the arithmetic.**
;;; ADJUST-DECORATIONS-FOR-DELETION collapses a span that covered deleted text;
;;; re-inserting the text does not bring the span back.  Undo therefore restores
;;; the annotation list that was current when the transaction started.  The
;;; trade-off: an annotation added *after* that transaction is not preserved by
;;; undoing it.  Spans that are document content (rich text) are the ones that
;;; matter here; a producer of derived annotations (a syntax analyzer) can add
;;; them again.  The plan puts annotation-level history in Phase 4's follow-up.
;;;
;;; The undo stack is per document and capped by +DOCUMENT-UNDO-LIMIT+; a new
;;; edit drops the redo stack (Emacs behaviour).
(cl:in-package #:eikonal.document)

(defparameter +document-undo-limit+ 500
  "How many committed transactions one document keeps for undo.")

(defgeneric document-undo (document)
  (:documentation
   "Undo the document's most recent committed transaction.  Answers true when
something was undone, NIL when the history is empty.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-redo (document)
  (:documentation
   "Redo the transaction last undone.  Answers true when something was redone.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-undoable-p (document)
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-redoable-p (document)
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-clear-undo-history (document)
  (:documentation "Forget every undo and redo step of DOCUMENT.")
  (:method ((document t))
    document))

;;; ---------------------------------------------------------------------------
;;; Applying an edit in either direction
;;; ---------------------------------------------------------------------------

(defgeneric apply-edit-forward (document edit)
  (:documentation "Put EDIT's change back: used by redo.")
  (:method ((document t) (edit document-edit))
    (ecase (document-edit-kind edit)
      (:insert
       (%simple-insert-at document
                          (document-edit-start edit)
                          (coerce (document-edit-nodes edit) 'vector)))
      (:delete
       (%simple-delete-at document
                          (document-edit-start edit)
                          (document-edit-end edit)))
      (:replace
       ;; Forward: remove what the replace put there (END is the old end, and the
       ;; inverse-undo has restored exactly that many nodes).
       (%simple-delete-at document
                          (document-edit-start edit)
                          (document-edit-end edit))
       (%simple-insert-at document
                          (document-edit-start edit)
                          (coerce (document-edit-nodes edit) 'vector)))))
  (:method ((document t) (edit document-object-edit))
    (declare (ignore document))
    (funcall (document-object-edit-redo edit))))

(defgeneric apply-edit-backward (document edit)
  (:documentation "Take EDIT's change back: used by undo and rollback.")
  (:method ((document t) (edit document-edit))
    (ecase (document-edit-kind edit)
      (:insert
       (%simple-delete-at document
                          (document-edit-start edit)
                          (document-edit-end edit)))
      (:delete
       (%simple-insert-at document
                          (document-edit-start edit)
                          (coerce (document-edit-removed edit) 'vector)))
      (:replace
       ;; Backward: remove the nodes the replace INSERTED (not END - a replace
       ;; that removed two nodes and inserted one has END = START + 2 but one
       ;; node to delete), then put the removed ones back.
       (%simple-delete-at document
                          (document-edit-start edit)
                          (+ (document-edit-start edit)
                             (length (document-edit-nodes edit))))
       (%simple-insert-at document
                          (document-edit-start edit)
                          (coerce (document-edit-removed edit) 'vector)))))
  (:method ((document t) (edit document-object-edit))
    (declare (ignore document))
    (funcall (document-object-edit-revert edit))))

;;; ---------------------------------------------------------------------------
;;; Commit / rollback for SIMPLE-DOCUMENT
;;; ---------------------------------------------------------------------------

(defun transaction-boundary-keys-compatible-p (new old)
  "NIL when NEW and OLD meet at two keyed object edits with different keys.

Amalgamation is per editing run.  Two producers can both be amalgamating but
still belong to different runs (a typing run followed by a delete run; two
typing runs separated by navigation).  In that case the new transaction must
start a fresh undo entry, even though the old one is amalgamating; the boundary
object edits are simply appended, not coalesced.  Unkeyed boundaries keep the
old behaviour."
  (let ((newest-new (car (last (document-transaction-edits new))))
        (newest-old (first (document-transaction-edits old))))
    (or (not (and (document-object-edit-p newest-new)
                  (document-object-edit-p newest-old)))
        (let ((new-key (document-object-edit-key newest-new))
              (old-key (document-object-edit-key newest-old)))
          (or (null new-key) (null old-key) (eq new-key old-key))))))

(defmethod document-transaction-commit ((document simple-document)
                                        (transaction document-transaction))
  (setf (document-transaction-annotations-after transaction)
        (document-change-state document))
  (setf (document-transaction-committed-p transaction) t)
  (let ((annotations-changed
          (not (equal (document-change-state document)
                      (document-transaction-annotations-before transaction)))))
    (when (or (document-transaction-edits transaction) annotations-changed)
      (when (%context-undo-recording-p)
        (setf (%simple-redo-stack document) '())
        (let ((top (first (%simple-undo-stack document))))
          (if (and (document-transaction-amalgamate-p transaction)
                   top
                   (document-transaction-amalgamate-p top)
                   ;; D1：撤销栈是 per-document 的，两个窗口可以同时开着一份文档。
                   ;; 不同 owner 的连续打字不能并进同一条撤销：否则 A 的 C-_ 会把
                   ;; B 的输入一起撤掉，而 B 又撤不了属于 A 的那条。
                   (eq (document-transaction-owner transaction)
                       (document-transaction-owner top))
                   (transaction-boundary-keys-compatible-p transaction top))
              ;; 连续打字：新编辑并进上一条，撤销一次撤掉整段输入。
              (progn
                (setf (document-transaction-edits top)
                      (merge-amalgamated-edits
                       (document-transaction-edits transaction)
                       (document-transaction-edits top))
                      (document-transaction-annotations-after top)
                      (document-transaction-annotations-after transaction))
                (unless (document-transaction-caret-before top)
                  (setf (document-transaction-caret-before top)
                        (document-transaction-caret-before transaction)))
                (when (document-transaction-caret-after transaction)
                  (setf (document-transaction-caret-after top)
                        (document-transaction-caret-after transaction))))
              (progn
                (push transaction (%simple-undo-stack document))
                (when (> (length (%simple-undo-stack document))
                         +document-undo-limit+)
                  (setf (%simple-undo-stack document)
                        (subseq (%simple-undo-stack document) 0
                                +document-undo-limit+)))))))
      (document-note-history-change document transaction :commit)
      ;; 内容编辑才前进 revision；只改 annotation 只通知，不算内容改版。
      (if (or (document-transaction-edits transaction)
              (document-annotation-change-bumps-revision-p document))
          (note-document-change document)
          (notify-document-listeners document))))
  document)

(defmethod document-transaction-rollback ((document simple-document)
                                          (transaction document-transaction))
  (let ((snapshot (%context-content-before)))
    (if snapshot
        (progn
          ;; The snapshot is the transaction-start node vector + annotations:
          ;; node edits are undone in one O(1) restore, even the ones that were
          ;; spliced before DOCUMENT-NOTE-EDIT had a chance to record them.
          (restore-document-content document snapshot)
          ;; Object edits mutate an object in place, so they still need their
          ;; revert closures; the node vector just restored does not cover them.
          (dolist (edit (document-transaction-edits transaction))
            (when (typep edit 'document-object-edit)
              (apply-edit-backward document edit))))
        ;; No snapshot (rollback called outside CALL-WITH-DOCUMENT-TRANSACTION):
        ;; keep the old inverse-replay behaviour.
        (dolist (edit (document-transaction-edits transaction))
          (apply-edit-backward document edit))))
  (note-document-edit-epoch document)
  (setf (document-transaction-committed-p transaction) nil)
  document)

;;; ---------------------------------------------------------------------------
;;; Undo / redo
(defun %history-change-bumps-revision-p (document transaction)
  "Whether moving TRANSACTION through the undo history counts as a content change.

Same rule as a commit: node edits always bump; an annotation-only transaction
bumps only on a document whose annotations are content (the
DOCUMENT-ANNOTATION-CHANGE-BUMPS-REVISION-P predicate), never on a view-state
backend such as text-buffer.  Commit, undo and redo therefore agree (IN1.1)."
  (or (document-transaction-edits transaction)
      (document-annotation-change-bumps-revision-p document)))

;;; ---------------------------------------------------------------------------

(defmethod document-undo ((document simple-document))
  (when (current-document-transaction document)
    (error 'document-state-error
           :document document
           :operation 'document-undo
           :revision (document-revision document)))
  (let ((transaction (pop (%simple-undo-stack document))))
    (when transaction
      (let ((snapshot (document-content-snapshot document)))
        (handler-case
            (progn
              (dolist (edit (document-transaction-edits transaction))
                (apply-edit-backward document edit))
              ;; Undo splices nodes through the low-level primitives, which do not
              ;;; record an edit; epoch-keyed caches (the line index) need to see
              ;; that the content moved (IN1.0).
              (when (document-transaction-edits transaction)
                (note-document-edit-epoch document))
              (setf (document-change-state document)
                    (document-transaction-annotations-before transaction))
              (push transaction (%simple-redo-stack document))
              (document-note-history-change document transaction :undo)
              (if (%history-change-bumps-revision-p document transaction)
                  (note-document-change document)
                  (notify-document-listeners document))
              t)
          (error (condition)
            ;; A failed inverse must not eat the entry or leave a half-undone
            ;; document: the O(1) snapshot is exactly the pre-undo state.
            (restore-document-content document snapshot)
            (push transaction (%simple-undo-stack document))
            (error condition)))))))

(defmethod document-redo ((document simple-document))
  (when (current-document-transaction document)
    (error 'document-state-error
           :document document
           :operation 'document-redo
           :revision (document-revision document)))
  (let ((transaction (pop (%simple-redo-stack document))))
    (when transaction
      (let ((snapshot (document-content-snapshot document)))
        (handler-case
            (progn
              (dolist (edit (reverse (document-transaction-edits transaction)))
                (apply-edit-forward document edit))
              (when (document-transaction-edits transaction)
                (note-document-edit-epoch document))
              (setf (document-change-state document)
                    (document-transaction-annotations-after transaction))
              (push transaction (%simple-undo-stack document))
              (document-note-history-change document transaction :redo)
              (if (%history-change-bumps-revision-p document transaction)
                  (note-document-change document)
                  (notify-document-listeners document))
              t)
          (error (condition)
            (restore-document-content document snapshot)
            (push transaction (%simple-redo-stack document))
            (error condition)))))))

(defun document-top-undo-transaction (document)
  "DOCUMENT 全局撤销栈顶的事务；没有给 NIL。"
  (first (%simple-undo-stack document)))

(defun document-top-redo-transaction (document)
  "DOCUMENT 全局重做栈顶的事务；没有给 NIL。"
  (first (%simple-redo-stack document)))

(defun document-undo-depth (document)
  "DOCUMENT 撤销栈里已提交事务的数量（诊断用，O(1)）。"
  (length (%simple-undo-stack document)))

(defun document-redo-depth (document)
  "DOCUMENT 重做栈里事务的数量（诊断用，O(1)）。"
  (length (%simple-redo-stack document)))

(defmethod document-undoable-p ((document simple-document))
  (not (null (%simple-undo-stack document))))

(defmethod document-redoable-p ((document simple-document))
  (not (null (%simple-redo-stack document))))

(defmethod document-clear-undo-history ((document simple-document))
  (setf (%simple-undo-stack document) '()
        (%simple-redo-stack document) '())
  document)
