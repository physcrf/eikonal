;;; PROJECT-COMMAND --- M-x project-describe-file.
;;;
;;; A one-line human entry to the EIKONAL.PROJECT query surface: the current
;;; file's system, layer, line count and header purpose.  The query system is
;;; loaded on first use, so the core image still starts without it.
(cl:in-package #:eikonal.editor.base)

(define-user-command (project-describe-file
                      :name "Describe project file"
                      :command-table global-table)
    ()
  "Show the current file's system/layer/lines/purpose in the minibuffer."
  (let* ((frame eikonal.clim:*application-frame*)
         (document (and frame (eikonal.editor.platform:platform-current-document frame)))
         (pathname (and document (base:document-pathname document))))
    (if (null pathname)
        (display-message "当前缓冲区没有文件，无法查项目索引。")
        (let ((row (eikonal.editor.platform:platform-project-query
                    (list :query "file" :path (namestring pathname)))))
          (if (eq (getf row :status) :error)
              (display-message "项目索引不可用：~a" (getf row :message))
              (let ((layer (getf row :layer)))
                (display-message "~a · ~a · ~a · ~d 行~@[ · ~a~]"
                                 (getf row :path)
                                 (getf row :system)
                                 (if (keywordp layer)
                                     (string-downcase (symbol-name layer))
                                     layer)
                                 (getf row :lines)
                                 (getf row :purpose))))))))
