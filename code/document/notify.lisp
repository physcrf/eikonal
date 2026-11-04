;;;; 变更通知：revision 前进 + 通知监听者。
;;;;
;;;; 从 SIMPLE-DOCUMENT.LISP 拆出来（LF1 文件大小 ratchet：那个文件已经顶到
;;;; allowlist 上限）。这里只放「怎么通知」这条策略；节点/事务/撤销还在原文件。
(cl:in-package #:eikonal.document)

(defun note-document-change (document)
  "Bump DOCUMENT's revision and tell its listeners.  Called once per edit, after
the nodes and annotations are in place.

A listener that signals does not fail the edit: the edit has already been applied
and its undo entry recorded, so propagating would tell the caller "nothing
changed" when it did.  The error is reported on *ERROR-OUTPUT* and the remaining
listeners still run - otherwise one broken listener silently stops every later
view from updating.  (Reentrancy has the same shape: a listener that tries to
undo or open another transaction signals DOCUMENT-TRANSACTION-ERROR, which is
reported and ignored the same way.)"
  (incf (document-revision document))
  (dolist (listener (copy-list (%listeners document)) document)
    (handler-case (funcall listener document)
      (error (condition)
        (format *error-output*
                "~&!!! document 变更监听者 ~s 报错（已忽略，编辑本身成功）：~a~%"
                listener condition)
        (finish-output *error-output*)))))
