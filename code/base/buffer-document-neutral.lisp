;;; BUFFER-DOCUMENT-NEUTRAL：buffer ↔ document 的剩余中立入口。
;;;
;;; Cluffer adapter 删除后，命令层仍需要的两个函数留在这里：
;;;   * INSERT-NODES-AT-CURSOR：光标处插节点（text-buffer 的 document cursor）；
;;;   * BUFFER-FRAGMENT：按行/列取 document-fragment。
(cl:in-package #:eikonal.base)

(defmacro with-undo-suppressed (&body body)
  "在 BODY 里关掉撤销记录（派生刷新、只读镜像重画等非用户编辑）。"
  `(let ((*undo-recording* nil)
         (doc:*document-undo-recording* nil))
     ,@body))

(defun seal-undo-group (buffer)
  "关掉 BUFFER 的合并窗口：下一条命令不再并进上一段连续打字。"
  (when (typep buffer 'buffer)
    (setf (buffer-document-undo-open-p buffer) nil))
  buffer)

(defun insert-nodes-at-cursor (buffer cursor nodes &key (record t))
  "Insert NODES at CURSOR, answer (values position line column).

Cluffer 后端已删；CURSOR 必须是 document cursor。RECORD 保留给旧调用方
（document 事务自己决定撤销，不再需要它）。"
  (declare (ignore record))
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
