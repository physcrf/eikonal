;;; 大文件只读分页（EL1 P4）：不建 document、不排版整份，只换只读缓冲区的页。
(cl:in-package #:eikonal.editor.base)

(defun source-pager-current-buffer ()
  (or (frame:current-buffer)
      (error "没有当前缓冲区。")))

(defun source-pager-require ()
  (let ((buffer (source-pager-current-buffer)))
    (unless (source-pager-state buffer)
      (error "当前缓冲区不是源码分页缓冲区；用 M-x open-raw-source 或超限文件打开。"))
    (values buffer (source-pager-state buffer))))

(defun source-pager-refresh (buffer)
  (when (typep eikonal.clim:*application-frame* 'eikonal.clim:application-frame)
    (document-surface-refresh eikonal.clim:*application-frame*))
  (mini:display-message "源码分页：~a" (utils:name buffer)))

(defun source-pager-show (buffer start)
  (let* ((state (source-pager-state buffer))
         (total (or (getf state :total)
                    (setf (getf state :total)
                          (source-pager-total-characters state))))
         (start (max 0 (min start total))))
    (setf (source-pager-state buffer) state)
    (source-pager-load-page buffer start)
    (source-pager-refresh buffer)
    (let ((offset (getf (source-pager-state buffer) :offset)))
      (mini:display-message "源码分页：字符 ~d–~d / ~d（只读）"
                            start offset total))))

(define-user-command (source-pager-next-page
                      :name "Source pager next page"
                      :command-table global-table) ()
  "大文件只读分页：下一段。"
  (handler-case
      (multiple-value-bind (buffer state) (source-pager-require)
        (let* ((total (or (getf state :total)
                          (setf (getf state :total)
                                (source-pager-total-characters state))))
               (offset (getf state :offset)))
          (setf (source-pager-state buffer) state)
          (if (>= offset total)
              (mini:display-message "已经是最后一页（~d 字符）。" total)
              (source-pager-show buffer offset))))
    (error (condition)
      (mini:display-message "翻页失败：~a" condition))))

(define-user-command (source-pager-previous-page
                      :name "Source pager previous page"
                      :command-table global-table) ()
  "大文件只读分页：上一段。"
  (handler-case
      (multiple-value-bind (buffer state) (source-pager-require)
        (let* ((size (getf state :size))
               (offset (getf state :offset))
               (start (max 0 (- offset size))))
          (source-pager-show buffer start)))
    (error (condition)
      (mini:display-message "翻页失败：~a" condition))))

(define-user-command (source-pager-goto-percent
                      :name "Source pager go to percent"
                      :command-table global-table) ()
  "大文件只读分页：按百分比跳。"
  (handler-case
      (multiple-value-bind (buffer state) (source-pager-require)
        (let* ((total (or (getf state :total)
                          (setf (getf state :total)
                                (source-pager-total-characters state))))
               (input (read-minibuffer-line
                       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                       "源码位置（0-100%）："))
               (percent (and input (parse-integer input :junk-allowed t))))
          (setf (source-pager-state buffer) state)
          (if (or (null percent) (< percent 0) (> percent 100))
              (mini:display-message "百分比要在 0–100 之间。")
              (source-pager-show buffer (round (* total (/ percent 100.0)))))))
    (error (condition)
      (mini:display-message "跳转失败：~a" condition))))
