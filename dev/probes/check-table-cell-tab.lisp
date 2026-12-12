;;; check-table-cell-tab.lisp --- FM2 CE2：Tab/Shift-Tab 走单一 focus-move 入口。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-table-cell-tab.lisp
;;;
;;; 2×2 表格（root 2）：Tab 行主序走格；最后一格 Tab 退出到表后第一个可停位置；
;;; 第一格 Shift-Tab 退出到表前；命令层（com-document-editor-next-table-cell）
;;; 与直接调用 `DOCUMENT-SURFACE-FOCUS-MOVE` 同结果。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun make-row (&rest texts)
  (eikonal.document:make-block
   :table-row (mapcar #'make-cell texts)))

(defun table-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-line-break)
                (eikonal.document:make-block
                 :table (list (make-row "name" "value")
                              (make-row "alpha" "beta")))
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "after"))))

(defun cell-position (row column)
  (eikonal.document:make-document-position-path (vector 2 row column 0) 0))

(defun caret (pane)
  (eikonal.editor.surface:document-surface-caret pane))

(defun same-position (a b)
  (and a b (eikonal.document:position= a b)))

(let* ((session (eikonal.base:make-document-session
                 (table-document) :backend :tree))
       (frame (eikonal.editor.surface:open-document-session
               session :title "table tab")))
  (unwind-protect
       (progn
         (check "frame/session 就绪" (wait-session frame))
         (let ((pane (frame-pane frame)))
           (labels ((goto (position)
                      (eikonal.editor.surface:document-surface-goto-position
                       pane position))
                    (cell-coordinate (position)
                      (multiple-value-list
                       (eikonal.buffer:document-table-coordinates
                        (eikonal.base:session-document
                         (eikonal.editor.surface:document-surface-session pane))
                        position))))
             ;; 行主序 Tab
             (goto (cell-position 0 0))
             (eikonal.editor.surface:document-surface-focus-move pane :cell :forward)
             (check "Tab (0,0) -> (0,1)"
                    (same-position (caret pane) (cell-position 0 1))
                    (format nil "caret=~a" (caret pane)))
             (eikonal.editor.surface:document-surface-focus-move pane :cell :forward)
             (check "Tab (0,1) -> (1,0)"
                    (same-position (caret pane) (cell-position 1 0))
                    (format nil "caret=~a" (caret pane)))
             (eikonal.editor.surface:document-surface-focus-move pane :cell :forward)
             (check "Tab (1,0) -> (1,1)"
                    (same-position (caret pane) (cell-position 1 1))
                    (format nil "caret=~a" (caret pane)))
             ;; 最后一格 Tab：退出到表后
             (eikonal.editor.surface:document-surface-focus-move pane :cell :forward)
             (let ((after (caret pane)))
               (check "最后一格 Tab 离开表格"
                      (and after
                           (null (eikonal.buffer:document-table-coordinates
                                  (eikonal.base:session-document
                                   (eikonal.editor.surface:document-surface-session pane))
                                  after)))
                      (format nil "caret=~a" after))
               (check "退出落点是表后的第一个可停缝隙"
                      (same-position
                       after
                       (eikonal.document:make-document-position-path (vector 3) 0))
                      (format nil "caret=~a" after)))
             ;; 第一格 Shift-Tab：退出到表前
             (goto (cell-position 0 0))
             (eikonal.editor.surface:document-surface-focus-move pane :cell :backward)
             (let ((before (caret pane)))
               (check "第一格 Shift-Tab 离开表格"
                      (and before
                           (null (eikonal.buffer:document-table-coordinates
                                  (eikonal.base:session-document
                                   (eikonal.editor.surface:document-surface-session pane))
                                  before)))
                      (format nil "caret=~a" before)))
             ;; 命令层与直接入口同结果
             (goto (cell-position 0 0))
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.surface:com-document-editor-next-table-cell))
             (check "命令层 Tab 与 focus-move 同结果"
                    (same-position (caret pane) (cell-position 0 1))
                    (format nil "caret=~a" (caret pane)))
             ;; 非表格位置：Tab no-op
             (goto (eikonal.document:make-document-position 0 0))
             (eikonal.editor.surface:document-surface-focus-move pane :cell :forward)
             (check "非表格位置 Tab 不动"
                    (same-position (caret pane)
                                   (eikonal.document:make-document-position 0 0))
                    (format nil "caret=~a coords=~s"
                            (caret pane) (cell-coordinate (caret pane)))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.2)))

(format t "~&@@@ TABLE-CELL-TAB：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ TABLE-CELL-TAB-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TABLE-CELL-TAB-FAILED~%") (uiop:quit 1)))
