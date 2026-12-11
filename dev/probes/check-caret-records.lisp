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

(defun caret-records (record &optional acc)
  (let ((acc (or acc '())))
    (when (and (typep record 'eikonal.typesetting.clim:typeset-highlight-record)
               (eq (eikonal.typesetting.clim:typeset-highlight-record-role record)
                   :caret))
      (push record acc))
    (dolist (child (record-children record))
      (when child
        (setf acc (caret-records child acc))))
    acc))

(defun nil-children (record)
  (let ((count 0))
    (dolist (child (record-children record))
      (if (null child)
          (incf count)
          (incf count (nil-children child))))
    count))

(defun record-summary (pane)
  (let* ((history (eikonal.clim:stream-output-history pane))
         (carets (caret-records history)))
    (values history carets (nil-children history))))

(defun parent-name (record)
  (let ((parent (eikonal.clim:output-record-parent record)))
    (and parent (string (type-of parent)))))

(defun walk-records (pane &optional (label ""))
  (multiple-value-bind (history carets nils) (record-summary pane)
    (declare (ignore history))
    (check (format nil "~a恰好一条 caret 记录" label)
           (= 1 (length carets))
           (format nil "n=~d" (length carets)))
    (check (format nil "~a没有 NIL 子记录" label)
           (zerop nils)
           (format nil "nil=~d" nils))
    (let ((caret (first carets)))
      (check (format nil "~acaret 的父级是内容 wrapper" label)
             (and caret
                  (let ((name (parent-name caret)))
                    (and name (search "DOCUMENT-CONTENT-RECORD" name))))
             (format nil "parent=~a" (and caret (parent-name caret)))))))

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
