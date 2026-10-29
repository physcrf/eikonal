;;; 审计：typeset layout 的增量与视口查询。
;;;
;;; 120 行文档：改最后一行只重排最后一段，前面的盒对象复用；滚动 100px 不触发
;;; 重新 typeset；同一 revision 连续两帧 layout 对象相同；boxes-in 只返回视口盒。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-layout-incremental.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(eikonal.base:define-mode audit-layout-incremental-mode
    (:description "Audit layout incremental" :lighter "LI")
  nil)

(defmethod eikonal.base:mode-document-capabilities
    ((mode audit-layout-incremental-mode))
  (declare (ignore mode))
  '(:document.read-only :selection :copy))

(defmethod eikonal.base:mode-document-editable-p
    ((mode audit-layout-incremental-mode))
  (declare (ignore mode))
  nil)

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame)))

(let* ((text (with-output-to-string (out)
               (loop for i below 120
                     do (format out "line ~d with some words~%" i))))
       (document (eikonal.document:make-text-document text))
       (session (eikonal.base:make-document-session
                 document :mode audit-layout-incremental-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (progn
         (wait-until
          (lambda ()
            (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
              (and pane
                   (plusp (eikonal.editor.base:document-surface-content-height
                           pane)))))
          :seconds 15)
         (let* ((pane (eikonal.editor.base:document-surface-pane-of-frame frame))
                (first (eikonal.editor.base:document-surface-layout pane))
                (first-line (aref (eikonal.typesetting:layout-lines first) 0))
                (first-box (first (eikonal.typesetting:line-box-boxes first-line)))
                (cache-count
                  (hash-table-count
                   (eikonal.typesetting:layout-paragraph-cache first))))
           (check "120 行文档全部入段落缓存" (= 120 cache-count)
                  (format nil "~a" cache-count))
           (check "同 revision 连续两帧复用同一 layout"
                  (eq first (eikonal.editor.base:document-surface-layout pane)))
           (eikonal.editor.base:document-surface-scroll-to pane 100)
           (check "滚动 100px 不重新 typeset"
                  (eq first (eikonal.editor.base:document-surface-layout pane)))
           (let ((visible (eikonal.typesetting:layout-boxes-in first 0 120)))
             (check "视口 boxes-in 只返回视口盒"
                    (and (plusp (length visible))
                         (< (length visible) 120))
                    (format nil "~a boxes" (length visible))))
           ;; 改最后一条文本 run；前面的段落缓存/盒对象应复用。
           (let* ((count (eikonal.document:document-node-count document))
                  (last-index (1- count)))
             (eikonal.document:document-insert
              document (p last-index 0)
              (list (eikonal.document:make-text-run "X"))))
           (let* ((second (eikonal.editor.base:document-surface-layout pane))
                  (second-line (aref (eikonal.typesetting:layout-lines second) 0))
                  (second-box (first (eikonal.typesetting:line-box-boxes second-line))))
             (check "改最后一行后 layout 版本前进"
                    (> (eikonal.typesetting:layout-version second)
                       (eikonal.typesetting:layout-version first)))
             (check "未改的第一行盒对象复用" (eq first-box second-box))
             (check "段落缓存仍是 120 段"
                    (= 120 (hash-table-count
                            (eikonal.typesetting:layout-paragraph-cache second)))))))
    (close-frame frame)
    (sleep 0.3)))

(unless (report-audit :label "layout 增量检查") (uiop:quit 1))
(format t "@@@ LAYOUT-INCREMENTAL-OK~%")
(finish-output)
