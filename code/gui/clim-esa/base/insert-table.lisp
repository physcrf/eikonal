;;; ascii-insert-table 命令表：把可打印字符绑到 com-insert-item（插入后调整装饰），
;;; 另有 com-open-line。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table ascii-insert-table)

(defun insert-node-at-point (buffer node)
  "在 BUFFER 的点处插入一个 document 节点，点落到插入之后。

走 DOCUMENT-INSERT（节点 -> document 节点）：装饰平移、只读检查、undo 包装都由那一层
统一处理；点显式移到返回的规范化位置（行尾是下一节点/文档末尾）。
"
  (let ((cursor (edit:point buffer)))
    (base:insert-nodes-at-cursor buffer cursor (list node))
    (edit:move-cursor-to-line
     cursor (edit:cursor-line-number cursor) (edit:cursor-column cursor))))

(eikonal.editor.base:define-command (com-insert-item :name          t
                                      :command-table ascii-insert-table)
    ((item 'character))
  (let* ((buffer (current-buffer))
         (newline-p (member item '(#\Newline #\Return))))
    (base:check-buffer-writable buffer)
    ;; 行内对象协议：任何改动光标处内容的键都先问对象。字符走
    ;; INLINE-OBJECT-INSERT-CHARACTER；Enter 走 INLINE-OBJECT-NEWLINE（公式收尾、
    ;; 把光标交到自己后面），换行仍由下面插。文档面那三条命令走的是同一组判断
    ;; （见 DOCUMENT-SURFACE-TRY-INLINE-OBJECT-*），两条前端不再各写一套。
    (let ((object (and (not newline-p) (item-at-point buffer))))
      (when (and object (inline-object-insert-character object item))
        (when eikonal.clim:*application-frame*
          (refresh-current-pane eikonal.clim:*application-frame*))
        (return-from com-insert-item (values))))
    (when newline-p
      (let ((object (item-at-point buffer)))
        (when object (inline-object-newline object))))
    (insert-node-at-point buffer
                          (if newline-p
                              (doc:make-line-break)
                              (doc:make-text-run (string item))))))

(loop for i from 32 to 126
      for char = (code-char i)
      do (bind-key 'ascii-insert-table `(,char) 'com-insert-item char))
(bind-key 'ascii-insert-table '(#\Return)     'com-insert-item #\Newline)
(bind-key 'ascii-insert-table '(#\j :control) 'com-insert-item #\Newline)

(define-buffer-command (com-open-line ascii-insert-table) ()
  (insert-node-at-point buffer (doc:make-line-break))
  (edit:perform buffer 'edit:move edit:item :backward))
(bind-key 'ascii-insert-table '(#\o :control) 'com-open-line)
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
