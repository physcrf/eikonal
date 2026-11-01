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
     :comment-syntax "<!-- "
     :hook markdown-mode-hook
     :leave-hook 'markdown-mode-leave)
  ;; 模式体在加载时跑；真正的每缓冲区状态以后要加就在这里。
  nil)

(define-file-type ("md" "markdown" "mdown" "mkd") markdown-mode)

;;; ---------------------------------------------------------------------------
;;; document 能力与 codec（roadmap §3.2）
;;;
;;; Markdown 的源码是真相：document 是源码的投影，结构命令改源码 span，未编辑区域
;;; 逐字保留。能力集合包含行内标记与块结构，但不含 :INLINE.OBJECT —— 任意对象是
;;; eik mode 的事；链接和图片单独列出，因为它们有明确的 Markdown 写法。
;;; ---------------------------------------------------------------------------

(defmethod mode-document-capabilities ((mode markdown-mode))
  (declare (ignore mode))
  '(:text.edit
    :text.markup
    :inline.link
    :inline.image
    :block.heading
    :block.list
    :block.quote
    :block.code
    :block.table
    :selection
    :copy))

(defmethod mode-parse-document ((mode markdown-mode) source &key path)
  (declare (ignore mode path))
  (document-parse source :markdown))

(defmethod mode-serialize-document ((mode markdown-mode) document &key path)
  (declare (ignore mode path))
  ;; 源码是真相：缓冲区本身就是当前源码，直接交回正文；只有解析出来的
  ;; MARKDOWN-DOCUMENT 才按块序列化。缓冲区走 tree 化的 document 会在保存时丢掉
  ;; 没进 blocks 的改动，所以这里必须区分。
  (if (typep document 'buffer)
      (buffer-text document)
      (document-serialize document :markdown)))

;;; 保存前的规范化入口：解析 Markdown，按规范标记重新生成纯文本，再通过 document
;;; replace 写回缓冲区。未编辑区域本来就有 :SOURCE，所以默认序列化其实逐字不变；
;;; 这个命令显式走 :MARKDOWN-CANONICAL，用来整理手写标记（例如 __x__ -> **x**）。
(defun markdown-normalize-buffer (buffer)
  (let* ((source (buffer-text buffer))
         (document (markdown-buffer-document buffer))
         (normalized (document-serialize document :markdown-canonical))
         (nodes (document-nodes (make-text-document normalized))))
    (unless (string= source normalized)
      (let ((session (make-buffer-document-session buffer :mode markdown-mode)))
        (session-edit
         session :replace-text
         :range (make-document-range (make-document-position 0 0)
                                     (document-end-position buffer))
         :nodes nodes)))
    normalized))

(eikonal.api:define-internal-command (com-markdown-normalize-buffer
                 :name "Normalize Markdown buffer"
                 :command-table markdown-table) ()
  "用 :MARKDOWN-CANONICAL 重写当前 Markdown 缓冲区（规范标记）。"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (eikonal.api:display-message "当前没有缓冲区")
        (progn
          (markdown-normalize-buffer buffer)
          (eikonal.api:display-message "Markdown 已规范化")))))

(defun markdown-before-save (buffer path)
  "Serialize edited Markdown blocks back to source before writing BUFFER to PATH."
  (declare (ignore path))
  (when (buffer-local-value buffer :markdown-document)
    (let* ((document (markdown-buffer-document buffer))
           (serialized (document-serialize document :markdown))
           (text (buffer-text buffer)))
      (unless (string= text serialized)
        (document-replace
         buffer
         (make-document-range (make-document-position 0 0)
                              (document-end-position buffer))
         (document-nodes (make-text-document serialized)))))))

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
  "Return (START END ATTRIBUTES) spans inside LINE for common inline markup.

Attributes name a face (`:face :markdown-link' ...), not a resolved color: the
layout resolves it per redraw, so loading a theme changes existing buffers
without reparsing or refreshing their decorations."
  (let ((spans '())
        (length (length line))
        (index 0))
    (labels ((emit (start end attributes)
               (when (< start end)
                 (push (list start end attributes) spans)))
             (find-close (marker from)
               (search marker line :start2 from)))
      (loop while (< index length)
            do (let ((char (char line index)))
                 (cond
                   ((char= char #\`)
                    (let ((close (position #\` line :start (1+ index))))
                      (if close
                          (progn (emit (1+ index) close
                                       (list :face :markdown-code-inline))
                                 (setf index (1+ close)))
                          (incf index))))
                   ((and (char= char #\*) (< (1+ index) length)
                         (char= (char line (1+ index)) #\*))
                    (let ((close (find-close "**" (+ index 2))))
                      (if close
                          (progn (emit (+ index 2) close
                                       (list :face :markdown-strong))
                                 (setf index (+ close 2)))
                          (incf index))))
                   ((and (char= char #\~) (< (1+ index) length)
                         (char= (char line (1+ index)) #\~))
                    (let ((close (find-close "~~" (+ index 2))))
                      (if close
                          (progn (emit (+ index 2) close
                                       '(:face :markdown-emphasis :underline t))
                                 (setf index (+ close 2)))
                          (incf index))))
                   ((char= char #\[)
                    (let ((close (position #\] line :start (1+ index))))
                      (if (and close (< (1+ close) length)
                               (char= (char line (1+ close)) #\())
                          (let ((url-close (position #\) line :start (+ close 2))))
                            (if url-close
                                (progn (emit (1+ index) close
                                             (list :face :markdown-link))
                                       (setf index (1+ url-close)))
                                (incf index)))
                          (incf index))))
                   ((member char '(#\* #\_))
                    (let ((close (position char line :start (1+ index))))
                      (if close
                          (progn (emit (1+ index) close
                                       (list :face :markdown-emphasis))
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

(defun markdown-common-prefix-length (old new)
  (let ((limit (min (length old) (length new))))
    (loop for index below limit
          while (char= (char old index) (char new index))
          finally (return index))))

(defun markdown-common-suffix-length (old new prefix)
  (let ((old-length (length old))
        (new-length (length new)))
    (loop for count from 0
          while (and (< (+ prefix count) old-length)
                     (< (+ prefix count) new-length)
                     (char= (char old (- old-length 1 count))
                            (char new (- new-length 1 count))))
          finally (return count))))

(defun markdown-refresh-document-after-change (buffer)
  "Reparse BUFFER and mark blocks touched by the edit as :EDITED."
  (let* ((old (or (buffer-local-value buffer :markdown-source) ""))
         (new (buffer-text buffer)))
    (unless (string= old new)
      (let* ((document (document-parse new :markdown))
             (prefix (markdown-common-prefix-length old new))
             (suffix (markdown-common-suffix-length old new prefix))
             (start prefix)
             (end (- (length new) suffix))
             (blocks (markdown-document-blocks document)))
        (setf (markdown-document-blocks document)
              (mapcar (lambda (block)
                        (let ((block-start (or (getf block :source-start) 0))
                              (block-end (or (getf block :source-end) 0)))
                          (if (if (= start end)
                                  (and (<= block-start start)
                                       (< start block-end))
                                  (and (< block-start end)
                                       (> block-end start)))
                              (mark-markdown-block-edited block)
                              block)))
                      blocks)
              (buffer-local-value buffer :markdown-source) new
              (buffer-local-value buffer :markdown-document) document)))))

(defun markdown-on-change (buffer)
  (markdown-refresh-document-after-change buffer)
  (markdown-refresh-decorations buffer))

(defun markdown-preview-document (buffer)
  (let* ((file (buffer-file buffer))
         (*default-pathname-defaults*
           (if file
               (make-pathname :name nil :type nil :defaults file)
               *default-pathname-defaults*)))
    (document-parse (buffer-text buffer) :markdown)))

(eikonal.api:define-internal-command (com-markdown-preview
                 :name "Preview Markdown"
                 :command-table markdown-table) ()
  "把当前缓冲区解析成 document，在只读 document 窗口里渲染（标记隐藏）。

窗口用 builder 源，每 0.5 秒重新解析缓冲区，所以边写边看。
"
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (eikonal.api:display-message "当前没有缓冲区")
        (progn
          (open-document-window
           nil
           :builder (lambda () (markdown-preview-document buffer))
           :title "*Markdown Preview*")
          (eikonal.api:display-message "Markdown 预览已打开")))))

(bind-key 'markdown-table '((#\c :control) (#\p :control))
          'markdown-preview)
(bind-key 'markdown-table '((#\c :control) (#\n :control))
          'normalize-markdown-buffer)

(defun markdown-toggle-task (buffer)
  "Toggle `[ ]` / `[x]` on BUFFER's current line; answer T when changed."
  (let* ((line (current-line-number buffer))
         (text (buffer-line-string buffer line)))
    (when text
      (let ((position (or (search "[ ]" text)
                          (search "[x]" text)
                          (search "[X]" text))))
        (when position
          (let* ((replacement (if (char= (char text (1+ position)) #\Space)
                                  "x"
                                  " "))
                 (session (make-buffer-document-session
                           buffer :mode markdown-mode))
                 (range (make-document-range
                         (buffer-document-position buffer line (1+ position))
                         (buffer-document-position buffer line (+ position 2)))))
            (session-edit session :replace-text :range range
                          :nodes (document-nodes (make-text-document replacement)))
            t))))))

(eikonal.api:define-internal-command (com-markdown-toggle-task
                 :name "Toggle Markdown task" :command-table markdown-table) ()
  (let ((buffer (current-buffer)))
    (cond ((null buffer)
           (eikonal.api:display-message "当前没有缓冲区"))
          ((markdown-toggle-task buffer)
           (eikonal.api:display-message "任务状态已切换"))
          (t
           (eikonal.api:display-message "这一行没有任务复选框")))))

(bind-key 'markdown-table '((#\c :control) (#\t :control))
          'markdown-toggle-task-at-point)


;;; 用户入口：M-x/键绑定只暴露无 COM- 的名字。
(eikonal.api:define-user-command (markdown-preview :name "Preview Markdown"
                                                   :command-table markdown-table) ()
  "用户入口：在只读 document 窗口预览 Markdown。"
  (com-markdown-preview))

(eikonal.api:define-user-command (normalize-markdown-buffer
                                  :name "Normalize Markdown buffer"
                                  :command-table markdown-table) ()
  "用户入口：规范化当前 Markdown 缓冲区。"
  (com-markdown-normalize-buffer))

(eikonal.api:define-user-command (markdown-toggle-task-at-point :name "Toggle Markdown task"
                                                       :command-table markdown-table) ()
  "用户入口：切换当前行的任务复选框。"
  (com-markdown-toggle-task))

;;; ---------------------------------------------------------------------------
;;; 生命周期：撤掉加载时挂的两个 hook
;;; ---------------------------------------------------------------------------
;;;
;;; 两个 hook 都是在**文件加载阶段**挂的（见本文件开头与 before-save-hook 那段），
;;; 所以包退役时必须自己摘掉：MARKDOWN-MODE-HOOK 由清单的 :hooks + 加载前快照负责，
;;; 而 BEFORE-SAVE-HOOK 是全局 hook、不归这个包独占 —— 用通用 retire 会误删别的包/用户
;;; 后加的函数，这里精确地只删这两个。
(eikonal.api:register-package-lifecycle
 "markdown"
 :teardown (lambda (descriptor)
             (declare (ignore descriptor))
             (ignore-errors (eikonal.api:remove-hook 'markdown-mode-hook
                                                     #'markdown-mode-enter))
             (ignore-errors (eikonal.api:remove-hook 'before-save-hook
                                                     #'markdown-before-save))))
