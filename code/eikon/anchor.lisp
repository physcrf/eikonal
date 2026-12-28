;;; 标题锚点与跨章链接（BK1 P4 第一片）。
;;;
;;; 标题 id 默认由文字生成 slug（`Intro` → `intro`，重复加 `-2`），也可在 heading
;;; 属性里用 `:id` 显式给。链接目标支持：
;;;   #intro            当前页
;;;   ch1.eikon#intro   相对当前页目录的另一页
;;; 打开仍走 core 的 OPEN-LINK；这里只装一个钩子，核心不引用 eikon 包。
(cl:in-package #:eikonal.eikon)

(defun eikon-heading-slug (text)
  "标题文字 → 小写 slug；空格/标点折成 `-`，非 ASCII（CJK 等）保留。"
  (eikonal.util:slugify text :profile :anchor :empty "section"))

(defun eikon-heading-id (node used)
  "NODE 的标题 id；USED 是本次扫描已用的 id 哈希（保证同页唯一）。"
  (let* ((attributes (eikonal.document:node-attributes node))
         (explicit (getf attributes :id))
         (base (if explicit
                   (string-downcase (string explicit))
                   (eikon-heading-slug (eikonal.document:node-rendered-text node))))
         (candidate base)
         (suffix 1))
    (loop while (gethash candidate used)
          do (incf suffix)
             (setf candidate (format nil "~a-~d" base suffix)))
    (setf (gethash candidate used) t)
    candidate))

(defun eikon-cross-reference-anchor-id (entry)
  "Anchor id for a labeled non-heading cross-reference target, or NIL."
  (let ((label (cross-reference-entry-label entry))
        (kind (cross-reference-entry-kind entry)))
    (when (and label (not (member kind '(:section :heading) :test #'eq)))
      (format nil "xref-~a" label))))

(defun eikon-anchor-entries (document)
  "标题骨架条目与带 label 的非标题目标条目（每个都有 :id 和 :path）。"
  (let ((headings (remove-if-not (lambda (entry) (getf entry :id))
                                 (eikon-heading-skeleton document)))
        (used (make-hash-table :test #'equal))
        (result '()))
    (dolist (entry headings)
      (setf (gethash (getf entry :id) used) t)
      (push entry result))
    (dolist (entry (cross-reference-index-entries
                    (eikon-cross-reference-index document)))
      (let ((id (eikon-cross-reference-anchor-id entry)))
        (when (and id (not (gethash id used)))
          (setf (gethash id used) t)
          (push (list :id id
                      :path (coerce (cross-reference-entry-path entry)
                                    'vector)
                      :kind (cross-reference-entry-kind entry))
                result))))
    (nreverse result)))

(defun eikon-anchor-entry (document anchor)
  (let ((anchor (string-trim "#" (string anchor))))
    (find anchor (eikon-anchor-entries document)
          :key (lambda (entry) (getf entry :id))
          :test #'string-equal)))

(defun eikon-anchor-position (entry)
  (api:make-document-position-path
   (coerce (getf entry :path) 'vector) 0))

(defun eikon-anchor-target-parts (target)
  "解析 `#anchor` / `path.eikon#anchor`；不是文档锚点给 (values NIL NIL)。"
  (when (stringp target)
    (let ((hash (position #\# target)))
      (when (and hash
                 (< hash (1- (length target)))
                 (not (search "://" target)))
        (let ((path (subseq target 0 hash))
              (anchor (subseq target (1+ hash))))
          (when (or (zerop (length path))
                    ; swallow-ok: 锚点目标/当前页路径探测回落；锚点数据不变
                    (ignore-errors
                      (string-equal "eikon" (pathname-type (pathname path)))))
            (values (if (zerop (length path)) nil path) anchor)))))))

(defun eikon-anchor-target-p (target)
  (multiple-value-bind (path anchor) (eikon-anchor-target-parts target)
    (declare (ignore path))
    (not (null anchor))))

(defun eikon-goto-anchor-in-document (document session anchor)
  "在当前 SESSION 的 DOCUMENT 里跳到 ANCHOR；找不到给 NIL。"
  (let ((entry (eikon-anchor-entry document anchor)))
    (when entry
      (base:session-set-caret
       session
       (base:document-block-start-position
        document (eikon-anchor-position entry)))
      t)))

(defun eikon-resolve-anchor-path (document path)
  "把锚点里的相对 PATH 解析成绝对路径；当前页没有路径时就按 cwd。"
  ; swallow-ok: 锚点目标/当前页路径探测回落；锚点数据不变
  (let ((current (ignore-errors (eikonal.document:document-pathname document))))
    (if current
        (merge-pathnames path (uiop:pathname-directory-pathname current))
        (merge-pathnames path *default-pathname-defaults*))))

(defun eikon-open-anchor-link (target)
  "core OPEN-LINK 的锚点钩子：同页跳转，或打开 `x.eikon` 再跳。"
  (when (eikon-anchor-target-p target)
    (handler-case
        (multiple-value-bind (path anchor) (eikon-anchor-target-parts target)
          (let* ((session (or (api:current-document-session)
                              (error "当前没有 document surface。")))
                 (document (api:session-document session)))
            ;; 同页 `#anchor` 只在 eikon 页里接管；别的文档/Markdown 的 `#fragment`
            ;; 继续走 core 原来的外部打开/复制路径。
            (when (and (null path)
                       (not (typep document 'eikon-document)))
              (return-from eikon-open-anchor-link nil))
            (when path
              (let ((full (eikon-resolve-anchor-path document path)))
                (api:open-path (namestring full))
                (setf session (or (api:current-document-session)
                                  (error "打开 ~a 后没有 document session。" path))
                      document (api:session-document session))))
            (if (eikon-goto-anchor-in-document document session anchor)
                (progn
                  (api:refresh-current-pane clim:*application-frame*)
                  (mini:display-message "锚点：~a" anchor)
                  t)
                (progn
                  (mini:display-message "找不到锚点：~a" anchor)
                  t))))
      (error (condition)
        (mini:display-message "打开锚点失败：~a" condition)
        t))))

(api:define-user-command (eikon-goto-anchor
                          :name "Go to anchor"
                          :command-table api:global-table) ()
  "按标题锚点（id/slug）在当前页里跳。"
  (handler-case
      (let* ((session (eikon-session))
             (document (api:session-document session))
             (anchors (mapcar (lambda (entry) (getf entry :id))
                              (eikon-anchor-entries document))))
        (if (null anchors)
            (mini:display-message "当前页没有标题锚点。")
            (let ((input (api:read-minibuffer-line
                          (clim:frame-standard-input clim:*application-frame*)
                          "Anchor：" :completions anchors)))
              (when (and input (eikon-goto-anchor-in-document
                                document session input))
                (api:refresh-current-pane clim:*application-frame*)
                (mini:display-message "锚点：~a" input)))))
    (error (condition)
      (mini:display-message "跳锚点失败：~a" condition))))

;;; 装到 core 的字符串打开钩子上。
(setf eikonal.editor.base::*anchor-link-opener* #'eikon-open-anchor-link)
