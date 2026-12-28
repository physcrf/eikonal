;;; 章的导航（BK1 P3 第一片）：顶层 include 块或 level-1 标题就是「章」。
;;;
;;; 书的章节在树里是平的：章可以是 include 块（外置），也可以是 heading level 1
;;; （内联）。这里只做「章列表 + 位置 + 上/下一章」，不拥有大纲面板或样式。
(cl:in-package #:eikonal.eikon)

(defun eikon-chapter-title (node)
  (cond
    ((eikon-include-block-p node)
     (or (getf (eikonal.document:node-attributes node) :title)
         (eikon-include-path node)
         "（无标题章）"))
    ((and (typep node 'eikonal.document:block)
          (eq (eikonal.document:node-block-kind node) :heading)
          (= 1 (or (getf (eikonal.document:node-attributes node) :heading-level) 0)))
     (eikonal.document:node-rendered-text node))
    (t nil)))

(defun eikon-chapters (document)
  "顶层章列表：`(:index :title :kind)`；include 块或 level-1 标题。"
  (let ((chapters '()))
    (loop for node in (coerce (eikonal.document:document-nodes document) 'list)
          for index from 0
          for title = (eikon-chapter-title node)
          when title
            do (push (list :index index :title title
                           :kind (if (eikon-include-block-p node) :include :heading))
                     chapters))
    (nreverse chapters)))

(defun eikon-chapter-position (chapter)
  "章（EIKON-CHAPTERS 的一项）的 document 位置：块起点。"
  (api:make-document-position-path (vector (getf chapter :index)) 0))

(defun eikon-chapter-at-position (document position)
  "POSITION 所在的章；不在任何章里（章前内容）给 NIL。"
  (let* ((path (eikonal.document:document-position-path position))
         (index (and (plusp (length path)) (aref path 0))))
    (and index
         (find index (eikon-chapters document)
               :key (lambda (chapter) (getf chapter :index))))))

(defun eikon-heading-targets (document)
  "骨架里的标题条目（含已加载 include 的子标题）；给大纲选择器用。"
  (remove-if-not (lambda (entry) (eq (getf entry :kind) :heading))
                 (eikon-heading-skeleton document)))

(defun eikon-heading-target-label (entry)
  (format nil "~a~a  ~a"
          (make-string (* 2 (max 0 (1- (or (getf entry :level) 1))))
                       :initial-element #\Space)
          (or (getf entry :level) 1)
          (or (getf entry :text) "")))

(api:define-user-command (eikon-goto-heading
                          :name "Go to heading"
                          :command-table api:global-table) ()
  "列出全书标题（含已加载 include 的子标题）并跳过去；没有独立大纲面板。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (entries (eikon-heading-targets document)))
        (if (null entries)
            (mini:display-message "当前书没有标题。")
            (let* ((labels (mapcar #'eikon-heading-target-label entries))
                   (input (api:read-minibuffer-line
                           (clim:frame-standard-input clim:*application-frame*)
                           "Heading：" :completions labels))
                   (entry (and input
                               (find input entries
                                     :key #'eikon-heading-target-label
                                     :test #'string-equal))))
              (if entry
                  (progn
                    (base:session-set-caret
                     session
                     (base:document-block-start-position
                      document
                      (api:make-document-position-path
                       (coerce (getf entry :path) 'vector) 0)))
                    (api:refresh-current-pane clim:*application-frame*)
                    (mini:display-message "~a" (or (getf entry :text) "")))
                  (mini:display-message "没有这个标题：~a" input)))))
    (error (condition)
      (mini:display-message "跳标题失败：~a" condition))))

(defun eikon-next-chapter-position (document position direction)
  "下一章（:forward）或上一章（:backward）的位置；没有给 NIL。"
  (let* ((path (eikonal.document:document-position-path position))
         (index (if (plusp (length path)) (aref path 0) 0))
         (chapters (eikon-chapters document))
         (chapter
           (ecase direction
             (:forward (find-if (lambda (chapter)
                                  (> (getf chapter :index) index))
                                chapters))
             (:backward (find-if (lambda (chapter)
                                   (< (getf chapter :index) index))
                                 (reverse chapters))))))
    (and chapter (eikon-chapter-position chapter))))

(defun eikon-goto-position (session position)
  (base:session-set-caret
   session
   (base:document-block-start-position (api:session-document session) position))
  (api:refresh-current-pane clim:*application-frame*)
  position)

(api:define-user-command (eikon-next-chapter
                          :name "Next chapter"
                          :command-table api:global-table) ()
  "把光标移到下一章（顶层 include 或 level-1 标题）。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (caret (api:view-state-caret (api:session-view-state session)))
             (position (eikon-next-chapter-position document caret :forward)))
        (if position
            (progn (eikon-goto-position session position)
                   (mini:display-message "下一章"))
            (mini:display-message "后面没有章了")))
    (error (condition)
      (mini:display-message "下一章失败：~a" condition))))

(api:define-user-command (eikon-previous-chapter
                          :name "Previous chapter"
                          :command-table api:global-table) ()
  "把光标移到上一章（顶层 include 或 level-1 标题）。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (caret (api:view-state-caret (api:session-view-state session)))
             (position (eikon-next-chapter-position document caret :backward)))
        (if position
            (progn (eikon-goto-position session position)
                   (mini:display-message "上一章"))
            (mini:display-message "前面没有章了")))
    (error (condition)
      (mini:display-message "上一章失败：~a" condition))))

(api:define-user-command (eikon-goto-chapter
                          :name "Go to chapter"
                          :command-table api:global-table) ()
  "按标题选一章并跳过去。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (chapters (eikon-chapters document))
             (titles (mapcar (lambda (chapter) (getf chapter :title)) chapters)))
        (if (null chapters)
            (mini:display-message "当前文档没有章。")
            (let ((input (api:read-minibuffer-line
                          (clim:frame-standard-input clim:*application-frame*)
                          "Chapter：" :completions titles)))
              (when (and input (plusp (length input)))
                (let ((chapter (or (find input chapters
                                         :key (lambda (chapter)
                                                (getf chapter :title))
                                         :test #'string=)
                                   (find input chapters
                                         :key (lambda (chapter)
                                                (getf chapter :title))
                                         :test #'string-equal))))
                  (if chapter
                      (progn
                        (eikon-goto-position session (eikon-chapter-position chapter))
                        (mini:display-message "~a" (getf chapter :title)))
                      (mini:display-message "没有这一章：~a" input)))))))
    (error (condition)
      (mini:display-message "跳章失败：~a" condition))))
