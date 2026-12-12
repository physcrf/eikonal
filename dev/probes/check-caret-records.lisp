;;; 光标记录结构不变量：恰好一条 :caret 高亮记录、没有 NIL 子记录、父级是内容
;;; wrapper；移动/重画/滚动之后仍成立。记录层是显示真相，残影/双光标先看这里。
(load #P"/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (unless ok (incf *failures*)))

(defun record-children (record)
  ;; COMPOUND-OUTPUT-RECORD 不是 CLIM 导出符号；非复合记录取孩子会报错。
  (ignore-errors
    (coerce (eikonal.clim:output-record-children record) 'list)))

(defun content-chrome-records (record &optional acc)
  "Walk the content history for old chrome highlight records (must be none)."
  (let ((acc (or acc '())))
    (when (and (typep record 'eikonal.typesetting.clim:typeset-highlight-record)
               (member (eikonal.typesetting.clim:typeset-highlight-record-role record)
                       '(:caret :caret-inactive :preview-caret :selection)))
      (push record acc))
    (dolist (child (record-children record))
      (when child
        (setf acc (content-chrome-records child acc))))
    acc))

(defun nil-children (record)
  (let ((count 0))
    (dolist (child (record-children record))
      (if (null child)
          (incf count)
          (incf count (nil-children child))))
    count))

(defun decorations-of-role (pane role)
  (remove-if-not (lambda (decoration)
                   (eq (eikonal.clim:decoration-role decoration) role))
                 (eikonal.clim:pane-decorations pane)))

(defun decoration-summary (pane)
  (let* ((history (eikonal.clim:stream-output-history pane))
         (chromes (content-chrome-records history)))
    (values (length chromes)
            (decorations-of-role pane :caret)
            (decorations-of-role pane :selection)
            (nil-children history))))

(defun walk-records (pane &optional (label ""))
  (multiple-value-bind (chromes carets selections nils) (decoration-summary pane)
    (check (format nil "~acontent history 里 0 条 caret/selection 记录" label)
           (zerop chromes)
           (format nil "n=~d" chromes))
    (check (format nil "~adecoration 层恰好一条 :caret" label)
           (= 1 (length carets))
           (format nil "n=~d" (length carets)))
    (check (format nil "~adecoration 层没有 :selection" label)
           (null selections)
           (format nil "n=~d" (length selections)))
    (check (format nil "~a没有 NIL 子记录" label)
           (zerop nils)
           (format nil "nil=~d" nils))
    (let ((caret (first carets)))
      (check (format nil "~acaret decoration 的 rectangle 有效" label)
             (and caret
                  (multiple-value-bind (x1 y1 x2 y2)
                      (eikonal.clim:bounding-rectangle*
                       (eikonal.clim:decoration-region caret))
                    (and (< x1 x2) (< y1 y2)))
                  t)))))

(defun probe ()
  (let* ((buffer (eikonal.base:make-text-buffer-from-string
                  (format nil "alpha~%beta~%gamma~%")))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "caret records")))
    (unwind-protect
         (progn
           (check "surface 就绪"
                  (loop repeat 100
                        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
                        when (and pane
                                  (eikonal.editor.surface:document-surface-layout pane))
                          return t
                        do (sleep 0.02)))
           (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                  (session (eikonal.editor.surface:document-surface-session pane)))
             ;; 初始 display 可能还没画光标（窗格未聚焦）；先明确移动/刷新一次。
             (eikonal.editor.surface:document-surface-goto-position
              pane (eikonal.document:make-document-position 1 2))
             (eikonal.editor.surface:document-surface-refresh pane)
             (walk-records pane "移动后：")
             (eikonal.base:session-set-caret
              session (eikonal.document:make-document-position 0 2))
             (eikonal.editor.surface:document-surface-refresh pane)
             (walk-records pane "BASE 置光标后：")
             (eikonal.editor.surface:document-surface-scroll-to pane 12)
             (walk-records pane "滚动后：")))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.3))))

(probe)
(format t "~&@@@ 光标记录探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CARET-RECORDS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CARET-RECORDS-FAILED~%") (uiop:quit 1)))
