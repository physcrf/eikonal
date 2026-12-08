;;; B4：:worker eval 的硬超时（不再裸 eval）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-worker-timeout.lisp
;;;
;;; 注意：这是中断式超时；form 已经做了一半的进程内修改不回滚（agent 的
;;; :child 才是隔离/回滚路径）。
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

(let ((eikonal.editor.platform:*eval-debugger-p* nil))
  ;; 正常 form 仍然成功。
  (let ((result (eikonal.editor.platform:eval-form '(+ 1 2) :thread :worker :timeout 5)))
    (check "正常 worker eval 成功"
           (and (eq :ok (eikonal.editor.platform::eval-result-status result))
                (equal '(3) (eikonal.editor.platform::eval-result-values result)))))
  ;; (loop) 在预算内收成 EVAL-TIMEOUT。
  (let* ((start (get-internal-real-time))
         (result (eikonal.editor.platform:eval-form '(loop) :thread :worker :timeout 1))
         (ms (round (* 1000 (/ (- (get-internal-real-time) start)
                               internal-time-units-per-second))))
         (condition (eikonal.editor.platform::eval-result-condition result)))
    (format t "~&(loop) took ~dms~%" ms)
    (check "死循环被硬超时收住"
           (and (eq :failed (eikonal.editor.platform::eval-result-status result))
                (typep condition 'eikonal.editor.platform:eval-timeout)
                (< ms 5000))))
  ;; 停完以后 image 还在。
  (let ((result (eikonal.editor.platform:eval-form '(+ 2 2) :thread :worker :timeout 5)))
    (check "超时后 image 仍可 eval"
           (and (eq :ok (eikonal.editor.platform::eval-result-status result))
                (equal '(4) (eikonal.editor.platform::eval-result-values result))))))

(format t "~&@@@ B4-WORKER-TIMEOUT checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
