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
  (markdown-buffer-document buffer))

(add-hook 'markdown-mode-hook #'markdown-mode-enter)

(define-mode markdown-mode
    (:description "Markdown"
     :lighter "MD"
     :command-table 'markdown-table
     :view-class 'markdown-syntax-view
     :comment-syntax "<!-- "
     :hook markdown-mode-hook)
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
