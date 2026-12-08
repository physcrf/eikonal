;;; document surface 的跳行/跳百分比（EL1 P3）。
;;;
;;; tree document 用 EL1 P3 的纯文本索引直接算逻辑行；buffer 文档走原有的
;;; 行数/行列位置。两者最后都设置同一个 session caret，并让窗格滚到可见。
(cl:in-package #:eikonal.editor.surface)

(defun %goto-document-lines (document)
  "DOCUMENT 的逻辑行数（至少 1）。"
  (cond
    ((typep document 'base:tree-document)
     (base:tree-document-line-count document))
    ((typep document 'base:text-document)
     (base:text-document-line-count document))
    (t 1)))

(defun %goto-document-line-position (document line)
  "1 起第 LINE 行的 document 位置；越界由调用方夹住。"
  (if (typep document 'base:tree-document)
      (document-surface-position-from-flat
       document
       (base:tree-document-line-start-offset document (1- line)))
      (base:document-line-column-position document (1- line) 0)))

(defun %goto-document-position (pane position)
  "把 PANE 的光标放 POSITION，滚到可见并重画。"
  (eikonal.editor.surface:document-surface-set-caret pane position)
  (with-noted-errors () (document-surface-ensure-caret-visible pane))
  (document-surface-refresh pane)
  position)

(defun %goto-document-session ()
  (or (current-document-session)
      (error "当前窗口不是 document surface。")))

(define-user-command (goto-document-line
                      :name "Go to line"
                      :command-table global-table) ()
  "按逻辑行号跳到当前 document 的一行（tree 走纯文本索引）。"
  (handler-case
      (let* ((session (%goto-document-session))
             (document (base:session-document session))
             (lines (%goto-document-lines document))
             (input (%chat-call "READ-MINIBUFFER-LINE"
                     (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                     (format nil "Go to line (1-~d): " lines)))
             (line (and input (parse-integer input :junk-allowed t))))
        (cond
          ((or (null line) (< line 1) (> line lines))
           (display-message "行号要在 1–~d 之间。" lines))
          (t
           (%goto-document-position
            (document-surface-current-pane)
            (%goto-document-line-position document (min line lines)))
           (display-message "第 ~d 行" line))))
    (error (condition)
      (display-message "跳行失败：~a" condition))))

(define-user-command (goto-document-percent
                      :name "Go to percent"
                      :command-table global-table) ()
  "按整篇百分比跳到当前 document 的字符位置（0–100）。"
  (handler-case
      (let* ((session (%goto-document-session))
             (document (base:session-document session))
             (total (if (typep document 'base:tree-document)
                        (base:tree-document-text-length document)
                        (doc:document-character-count document)))
             (input (%chat-call "READ-MINIBUFFER-LINE"
                     (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                     "Go to percent (0-100): "))
             (percent (and input (parse-integer input :junk-allowed t))))
        (cond
          ((or (null percent) (< percent 0) (> percent 100))
           (display-message "百分比要在 0–100 之间。"))
          (t
           (let ((offset (round (* total (/ percent 100.0)))))
             (%goto-document-position
              (document-surface-current-pane)
              (document-surface-position-from-flat document offset))
             (display-message "~d%%（字符 ~d/~d）" percent offset total)))))
    (error (condition)
      (display-message "跳百分比失败：~a" condition))))

(set-key 'goto-document-line 'global-table '((#\g :meta)))
