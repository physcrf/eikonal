;;; BUFFER-DOCUMENT-NEUTRAL：buffer ↔ document 的剩余中立入口。
;;;
;;; Cluffer adapter 删除后，命令层仍需要的入口留在这里：
;;;   * WITH-UNDO-SUPPRESSED：派生刷新等非用户编辑关掉撤销记录；
;;;   * INSERT-NODES-AT-CURSOR：光标处插节点（document cursor）；
;;;   * BUFFER-FRAGMENT：按行/列取 document-fragment。
(cl:in-package #:eikonal.buffer)

(defmacro with-undo-suppressed (&body body)
  "在 BODY 里关掉撤销记录（派生刷新、只读镜像重画等非用户编辑）。"
  `(let ((*undo-recording* nil)
         (doc:*document-undo-recording* nil))
     ,@body))

(defun insert-nodes-at-cursor (buffer cursor nodes)
  "Insert NODES at CURSOR, answer (values position line column).

CURSOR 必须是 document cursor；撤销由 document 事务自己记录。"
  (check-buffer-writable buffer)
  (if (typep cursor 'document-cursor)
      (%document-cursor-insert-nodes buffer cursor nodes)
      (error "INSERT-NODES-AT-CURSOR 需要 document cursor，收到 ~s。"
             (type-of cursor))))

(defun buffer-fragment (buffer start-line start-column end-line end-column
                        &key origin)
  "A document fragment of BUFFER between two buffer locations."
  (let ((fragment
          (doc:document-fragment
           buffer (doc:make-document-range
                   (document-line-column-position buffer start-line start-column)
                   (document-line-column-position buffer end-line end-column)))))
    (if origin
        (doc:fragment-with-origins fragment (list origin))
        fragment)))
