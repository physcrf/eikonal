;;; RD1.0 刷新合并探针（手动，不进 make test）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-rd1-refresh.lisp
;;;
;;; 验证 DOCUMENT-SURFACE-REQUEST-REFRESH 的合并规则：连打 10 个字符时，首帧
;;; （队列空）+ 中间 8 个只改模型 + 尾帧（队列空），整块刷新恰好 2 次，欠下的帧
;;; 标志在落帧时清掉。真实窗口的键盘队列由 DOCUMENT-SURFACE-INPUT-PENDING-P
;;; 提供；这里替换它和 REFRESH 两个函数，只测请求合并这一层。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(let* ((pane (make-instance 'eikonal.editor.api:document-surface-pane))
       (refresh-calls 0)
       (pending nil)
       (old-refresh (symbol-function 'eikonal.editor.surface:document-surface-refresh))
       (old-pending
         (symbol-function 'eikonal.editor.surface:document-surface-input-pending-p))
       (base-package (find-package '#:eikonal.editor.base)))
  (flet ((set-fn (name function)
           (setf (symbol-function (find-symbol (string name) base-package))
                 function)))
    (unwind-protect
         (progn
           ;; 首帧：队列空 -> 立刻画一次。
           (setf pending nil)
           (set-fn "DOCUMENT-SURFACE-REFRESH"
                   (lambda (pane)
                     (incf refresh-calls)
                     (setf (eikonal.editor.surface:document-surface-refresh-pending-p
                            pane)
                           nil)))
           (set-fn "DOCUMENT-SURFACE-INPUT-PENDING-P"
                   (lambda (pane) (declare (ignore pane)) pending))
           (let ((request
                   (symbol-function
                    (find-symbol "DOCUMENT-SURFACE-REQUEST-REFRESH"
                                 base-package))))
             (funcall request pane)
             (check "首帧落帧" (= refresh-calls 1))
             ;; 中间 8 个键：队列非空 -> 只置欠帧标志，不画。
             (setf pending t)
             (loop repeat 8 do (funcall request pane))
             (check "中间帧合并为 0 次整块刷新" (= refresh-calls 1))
             (check "欠帧标志已置"
                    (eikonal.editor.surface:document-surface-refresh-pending-p pane))
             ;; 尾帧：队列空 -> 画一次，标志清掉。
             (setf pending nil)
             (funcall request pane)
             (check "尾帧落帧" (= refresh-calls 2))
             (check "落帧后欠帧标志清掉"
                    (not (eikonal.editor.surface:document-surface-refresh-pending-p
                          pane)))))
      (setf (symbol-function
             (find-symbol "DOCUMENT-SURFACE-REFRESH" base-package))
            old-refresh
            (symbol-function
             (find-symbol "DOCUMENT-SURFACE-INPUT-PENDING-P" base-package))
            old-pending))))

(format t "~&@@@ RD1 刷新合并检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD1-REFRESH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD1-REFRESH-FAILED~%") (uiop:quit 1)))
