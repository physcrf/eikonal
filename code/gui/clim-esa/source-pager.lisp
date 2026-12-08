;;; 大文件只读分页（EL1 P4）：不建 document、不排版整份，只换只读缓冲区的页。
(cl:in-package #:eikonal.editor.surface)

(defun source-pager-current-buffer ()
  (or (eikonal.clim.esa.frame:current-buffer)
      (error "没有当前缓冲区。")))

(defun source-pager-require ()
  (let ((buffer (source-pager-current-buffer)))
    (unless (source-pager-state buffer)
      (error "当前缓冲区不是源码分页缓冲区；用 M-x open-raw-source 或超限文件打开。"))
    (values buffer (source-pager-state buffer))))

(defun source-pager-refresh (buffer)
  (when (typep eikonal.clim:*application-frame* 'eikonal.clim:application-frame)
    (eikonal.editor.surface:document-surface-refresh eikonal.clim:*application-frame*))
  (display-message "源码分页：~a" (eikonal.clim.esa.utils:name buffer)))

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
      (display-message "源码分页：字符 ~d–~d / ~d（只读）"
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
              (display-message "已经是最后一页（~d 字符）。" total)
              (source-pager-show buffer offset))))
    (error (condition)
      (display-message "翻页失败：~a" condition))))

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
      (display-message "翻页失败：~a" condition))))

(defun source-pager-search-file (path query &key (start 0))
  "从字符偏移 START 起在 PATH 里搜 QUERY；返回 (values 绝对偏移 匹配文本) 或 NIL。
按 64K 窗口读，重叠 QUERY 长度-1，跨窗口匹配也能命中；不建整份字符串。"
  (when (plusp (length query))
    (with-open-file (in path :direction :input :external-format :utf-8)
      (let ((chunk-size 65536)
            (overlap (1- (length query)))
            (remaining (max 0 start))
            (skip (make-string 65536))
            (position 0)
            (tail "")
            (tail-start 0))
        ;; 先跳过 START 个字符。
        (loop while (plusp remaining)
              for n = (read-sequence skip in :end (min (length skip) remaining))
              while (plusp n)
              do (decf remaining n)
                 (incf position n))
        (setf tail-start position)
        (let ((buffer (make-string chunk-size)))
          (loop for n = (read-sequence buffer in)
                while (plusp n)
                do (let* ((text (concatenate 'string tail (subseq buffer 0 n)))
                          (text-start (- position (length tail)))
                          (hit (search query text :test (search-test-for query))))
                     (when hit
                       (return-from source-pager-search-file
                         (values (+ text-start hit)
                                 (subseq text hit (+ hit (length query))))))
                     (setf position (+ position n)
                           tail (if (plusp overlap)
                                    (subseq text (max 0 (- (length text) overlap)))
                                    "")
                           tail-start (- position (length tail))))
                finally (return nil)))))))

(define-user-command (source-pager-search
                      :name "Source pager search"
                      :command-table global-table) ()
  "大文件只读分页：搜文本并翻到命中页。"
  (handler-case
      (multiple-value-bind (buffer state) (source-pager-require)
        (let* ((input (eikonal.editor.chat:read-minibuffer-line
                       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                       "源码搜索："))
               (query (and input (string-trim '(#\Space #\Tab) input))))
          (when (and query (plusp (length query)))
            (multiple-value-bind (offset match)
                (or (source-pager-search-file (getf state :path) query
                                              :start (getf state :offset))
                    (source-pager-search-file (getf state :path) query))
              (if offset
                  (progn
                    (source-pager-show buffer (max 0 (- offset 200)))
                    (display-message "命中：~a（字符 ~d）" match offset))
                  (display-message "没有找到：~a" query))))))
    (error (condition)
      (display-message "源码搜索失败：~a" condition))))

(define-user-command (source-pager-goto-percent
                      :name "Source pager go to percent"
                      :command-table global-table) ()
  "大文件只读分页：按百分比跳。"
  (handler-case
      (multiple-value-bind (buffer state) (source-pager-require)
        (let* ((total (or (getf state :total)
                          (setf (getf state :total)
                                (source-pager-total-characters state))))
               (input (eikonal.editor.chat:read-minibuffer-line
                       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                       "源码位置（0-100%）："))
               (percent (and input (parse-integer input :junk-allowed t))))
          (setf (source-pager-state buffer) state)
          (if (or (null percent) (< percent 0) (> percent 100))
              (display-message "百分比要在 0–100 之间。")
              (source-pager-show buffer (round (* total (/ percent 100.0)))))))
    (error (condition)
      (display-message "跳转失败：~a" condition))))
