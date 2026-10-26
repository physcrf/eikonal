;;; ascii-insert-table 命令表：把可打印字符绑到 com-insert-item（插入后调整装饰），
;;; 另有 com-open-line。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table ascii-insert-table)

(defun insert-node-at-point (buffer node)
  "在 BUFFER 的点处插入一个 document 节点，点落到插入之后。

走 DOCUMENT-INSERT（节点 -> Cluffer item）：装饰平移、只读检查、undo 包装都由那一层
统一处理；点显式移到返回的规范化位置（行尾是下一节点/文档末尾）。
"
  (let* ((cursor (edit:point buffer))
         (line (eikonal.cluffer:line-number cursor))
         (column (eikonal.cluffer:cursor-position cursor))
         (after (eikonal.document:document-insert
                 buffer
                 (base:buffer-document-position buffer line column)
                 (list node))))
    (multiple-value-bind (after-line after-column)
        (base:document-position-buffer-location buffer after)
      (edit:move-cursor-to-line cursor after-line after-column))))

(eikonal.editor.base:define-command (com-insert-item :name          t
                                      :command-table ascii-insert-table)
    ((item 'character))
  (let* ((buffer (current-buffer)))
    (base:check-buffer-writable buffer)
    (let ((object (and (not (member item '(#\Newline #\Return)))
                       (item-at-point buffer))))
      ;; A focused object (a formula's structural editor) gets the character
      ;; before the buffer does; a newline still ends the line.
      (when (and object (inline-object-insert-character object item))
        (when eikonal.clim:*application-frame*
          (refresh-current-pane eikonal.clim:*application-frame*))
        (return-from com-insert-item (values)))
      (let ((node (if (member item '(#\Newline #\Return))
                      (eikonal.document:make-line-break)
                      (eikonal.document:make-text-run (string item)))))
        (insert-node-at-point buffer node)))))

(loop for i from 32 to 126
      for char = (code-char i)
      do (bind-key 'ascii-insert-table `(,char) 'com-insert-item char))
(bind-key 'ascii-insert-table '(#\Return)     'com-insert-item #\Newline)
(bind-key 'ascii-insert-table '(#\j :control) 'com-insert-item #\Newline)

(define-buffer-command (com-open-line ascii-insert-table) ()
  (insert-node-at-point buffer (eikonal.document:make-line-break))
  (edit:perform buffer 'edit:move edit:item :backward))
(bind-key 'ascii-insert-table '(#\o :control) 'com-open-line)
