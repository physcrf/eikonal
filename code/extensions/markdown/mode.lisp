;;; Markdown 主模式：命令表继承 fundamental-table，视图类换成 markdown 视图。
(cl:in-package #:eikonal.markdown)

(eikonal.clim:define-command-table markdown-table
  :inherit-from (fundamental-table))

(defun markdown-buffer-document (buffer)
  "Return BUFFER's cached Markdown document, reparsing when the text changed."
  (let* ((source (buffer-text buffer))
         (cached-source (buffer-local-value buffer :markdown-source))
         (cached-document (buffer-local-value buffer :markdown-document)))
    (if (and cached-document (string= source cached-source))
        cached-document
        (let ((document (document-parse source :markdown)))
          (setf (buffer-local-value buffer :markdown-source) source
                (buffer-local-value buffer :markdown-document) document)
          document))))

(define-hook markdown-mode-hook
  :documentation "Markdown 模式进入时刷新 document 缓存。")

(defun markdown-mode-enter (buffer)
  (setf (buffer-local-value buffer :markdown-source) nil
        (buffer-local-value buffer :markdown-document) nil)
  (markdown-buffer-document buffer)
  (markdown-refresh-decorations buffer)
  (setf (buffer-local-value buffer :markdown-change-listener)
        (document-add-change-listener buffer #'markdown-on-change)))

(add-hook 'markdown-mode-hook #'markdown-mode-enter)

(define-mode markdown-mode
    (:description "Markdown"
     :lighter "MD"
     :command-table 'markdown-table
     :view-class 'markdown-syntax-view
     :comment-syntax "<!-- "
     :hook markdown-mode-hook
     :leave-hook 'markdown-mode-leave)
  ;; 模式体在加载时跑；真正的每缓冲区状态以后要加就在这里。
  nil)

(define-file-type ("md" "markdown" "mdown" "mkd") markdown-mode)

;;; 保存前的规范化入口：解析 Markdown，按规范标记重新生成纯文本，再通过 document
;;; replace 写回缓冲区。未编辑区域本来就有 :SOURCE，所以默认序列化其实逐字不变；
;;; 这个命令显式走 :MARKDOWN-CANONICAL，用来整理手写标记（例如 __x__ -> **x**）。
(defun markdown-normalize-buffer (buffer)
  (let* ((source (buffer-text buffer))
         (document (markdown-buffer-document buffer))
         (normalized (document-serialize document :markdown-canonical))
         (nodes (document-nodes (make-text-document normalized))))
    (unless (string= source normalized)
      (document-replace
       buffer
       (make-document-range (make-document-position 0 0)
                            (document-end-position buffer))
       nodes))
    normalized))

(define-command (com-markdown-normalize-buffer
                 :name "Normalize Markdown buffer"
                 :command-table markdown-table) ()
  "用 :MARKDOWN-CANONICAL 重写当前 Markdown 缓冲区（规范标记）。"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (eikonal.esclados.minibuffer:display-message "当前没有缓冲区")
        (progn
          (markdown-normalize-buffer buffer)
          (eikonal.esclados.minibuffer:display-message "Markdown 已规范化")))))

(defun markdown-before-save (buffer path)
  "Refresh the cached Markdown document before writing BUFFER to PATH."
  (declare (ignore path))
  (when (buffer-local-value buffer :markdown-document)
    (markdown-buffer-document buffer)))

(add-hook 'before-save-hook #'markdown-before-save)

;;; 行内 Markdown：把强调/代码/链接落成 decoration（编辑器里就能看到粗体/斜体/代码/蓝链）。
(defun markdown-split-lines (text)
  (let ((lines '()) (start 0))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (push (subseq text start (or newline (length text))) lines)
        (if newline (setf start (1+ newline)) (return))))
    (nreverse lines)))

(defun markdown-inline-spans (line)
  "Return (START END ATTRIBUTES) spans inside LINE for common inline markup."
  (let ((spans '())
        (length (length line))
        (index 0)
        (base (markdown-line-text-style 0 (coerce line 'vector))))
    (labels ((emit (start end attributes)
               (when (< start end)
                 (push (list start end attributes) spans)))
             (style (family face)
               (clim:make-text-style (or family (clim:text-style-family base))
                                     (or face (clim:text-style-face base))
                                     (clim:text-style-size base)))
             (find-close (marker from)
               (search marker line :start2 from)))
      (loop while (< index length)
            do (let ((char (char line index)))
                 (cond
                   ((char= char #\`)
                    (let ((close (position #\` line :start (1+ index))))
                      (if close
                          (progn (emit (1+ index) close
                                       (list :text-style (style :fix nil)))
                                 (setf index (1+ close)))
                          (incf index))))
                   ((and (char= char #\*) (< (1+ index) length)
                         (char= (char line (1+ index)) #\*))
                    (let ((close (find-close "**" (+ index 2))))
                      (if close
                          (progn (emit (+ index 2) close
                                       (list :text-style (style nil :bold)))
                                 (setf index (+ close 2)))
                          (incf index))))
                   ((and (char= char #\~) (< (1+ index) length)
                         (char= (char line (1+ index)) #\~))
                    (let ((close (find-close "~~" (+ index 2))))
                      (if close
                          (progn (emit (+ index 2) close '(:underline t))
                                 (setf index (+ close 2)))
                          (incf index))))
                   ((char= char #\[)
                    (let ((close (position #\] line :start (1+ index))))
                      (if (and close (< (1+ close) length)
                               (char= (char line (1+ close)) #\())
                          (let ((url-close (position #\) line :start (+ close 2))))
                            (if url-close
                                (progn (emit (1+ index) close
                                             (list :ink eikonal.clim:+blue+))
                                       (setf index (1+ url-close)))
                                (incf index)))
                          (incf index))))
                   ((member char '(#\* #\_))
                    (let ((close (position char line :start (1+ index))))
                      (if close
                          (progn (emit (1+ index) close
                                       (list :text-style (style nil :italic)))
                                 (setf index (1+ close)))
                          (incf index))))
                   (t (incf index)))))
      (nreverse spans))))

(defun markdown-refresh-decorations (buffer)
  "Recompute inline decorations for BUFFER from its current text."
  (clear-decorations buffer)
  (let ((lines (markdown-split-lines (buffer-text buffer))))
    (loop for line in lines
          for line-number from 0
          do (dolist (span (markdown-inline-spans line))
               (destructuring-bind (start end attributes) span
                 (add-decoration buffer line-number start line-number end
                                 attributes)))))
  buffer)

(defun markdown-mode-leave (buffer mode)
  (declare (ignore mode))
  (document-remove-change-listener
   buffer (buffer-local-value buffer :markdown-change-listener))
  (setf (buffer-local-value buffer :markdown-change-listener) nil)
  (clear-decorations buffer))

(defun markdown-on-change (buffer)
  (markdown-refresh-decorations buffer))
