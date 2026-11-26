;;;; 变更通知：revision 前进 + 通知监听者。
;;;;
;;;; 从 SIMPLE-DOCUMENT.LISP 拆出来（LF1 文件大小 ratchet：那个文件已经顶到
;;;; allowlist 上限）。这里只放「怎么通知」这条策略；节点/事务/撤销还在原文件。
(cl:in-package #:eikonal.document)

(defgeneric document-annotation-change-bumps-revision-p (document)
  (:documentation
   "只改 annotation 时是否前进 content revision；text-buffer 的 decorations 是
视图属性，不算内容改版。")
  (:method ((document t)) t))

(defgeneric document-note-history-change (document transaction direction)
  (:documentation
   "A committed transaction entered/left the undo history (DIRECTION :COMMIT/:UNDO/:REDO).

The document core has no idea of block structure; TREE-DOCUMENT specialises this to
remember which top-level nodes changed, for per-block saving (BK1 P2).  Default is
a no-op.")
  (:method ((document t) transaction direction)
    (declare (ignore document transaction direction))
    nil))

(defun note-document-change (document)
  "Bump DOCUMENT's revision and tell its listeners.  Called once per commit, after
the nodes and annotations are in place.

A listener that signals does not fail the edit: the edit has already been applied
and its undo entry recorded, so propagating would tell the caller “nothing
changed” when it did.  The error is reported on *ERROR-OUTPUT* and the remaining
listeners still run - otherwise one broken listener silently stops every later
view from updating.  (Reentrancy: a listener that tries to undo signals a plain
error because the transaction is still open; opening a transaction on another
document signals DOCUMENT-TRANSACTION-ERROR.  Both are reported and ignored the
same way.)"
  (incf (document-revision document))
  (notify-document-listeners document))

(defun notify-document-listeners (document)
  "Tell DOCUMENT's listeners without touching REVISION (annotation-only changes)."
  (dolist (listener (copy-list (%listeners document)) document)
    (handler-case (funcall listener document)
      (error (condition)
        (format *error-output*
                "~&!!! document 变更监听者 ~s 报错（已忽略，编辑本身成功）：~a~%"
                listener condition)
        (finish-output *error-output*)))))
