;;; B4 第一片：:frame 交接超时后，排队的 thunk 被取消（不再替放弃的调用方执行）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-editor-handoff.lisp
;;;
;;; 只测 PENDING 的取消闸门与结果发布，不需要起窗口；真实 frame 交接超时仍属
;;; 窗口验收。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))

;; 1) 已取消：thunk 不跑。
(let* ((ran nil)
       (pending (eikonal.editor.platform::%make-pending-editor-read
                 (lambda () (setf ran t)))))
  (setf (eikonal.editor.platform::pending-editor-read-cancelled-p pending) t
        (eikonal.editor.platform::pending-editor-read-done-p pending) t)
  (eikonal.editor.platform:%run-pending-editor-read pending)
  (check "cancelled thunk 不执行" (null ran))
  (check "cancelled thunk 不发布结果"
         (null (eikonal.editor.platform::pending-editor-read-result pending))))

;; 2) 正常：thunk 跑，结果发布，done=T。
(let* ((pending (eikonal.editor.platform::%make-pending-editor-read
                 (lambda () :ok))))
  (eikonal.editor.platform:%run-pending-editor-read pending)
  (check "正常 thunk 发布结果"
         (and (eq :ok (eikonal.editor.platform::pending-editor-read-result pending))
              (eikonal.editor.platform::pending-editor-read-done-p pending))))

;; 3) 出错：错误发布，done=T。
(let* ((pending (eikonal.editor.platform::%make-pending-editor-read
                 (lambda () (error "boom")))))
  (eikonal.editor.platform:%run-pending-editor-read pending)
  (check "出错 thunk 发布 error"
         (and (typep (eikonal.editor.platform::pending-editor-read-error pending)
                     'simple-error)
              (eikonal.editor.platform::pending-editor-read-done-p pending))))

(format t "~&@@@ B4-HANDOFF checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
