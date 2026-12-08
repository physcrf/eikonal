;;; B1/B4：全局 Stop 能停掉正在跑的 :WORKER `(loop)`。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-stop-worker-eval.lisp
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

(let* ((result nil)
       (eikonal.editor.platform:*eval-debugger-p* nil)
       (thread (sb-thread:make-thread
                (lambda ()
                  (setf result
                        (eikonal.editor.platform:eval-form
                         '(loop) :thread :worker :timeout 60)))
                :name "worker loop")))
  ;; 等它登记（最长 2s）。
  (loop repeat 200
        until (plusp (eikonal.editor.platform:active-worker-eval-count))
        do (sleep 0.01))
  (check "worker eval 已登记"
         (= 1 (eikonal.editor.platform:active-worker-eval-count)))
  (let ((cancelled (eikonal.editor.platform:cancel-active-worker-evals)))
    (check "Stop 取消 1 个 worker" (= 1 cancelled)))
  (sb-thread:join-thread thread :timeout 5 :default nil)
  (let ((condition (and result (eikonal.editor.platform::eval-result-condition result))))
    (check "worker 收到 EVAL-CANCELLED"
           (and result
                (eq :failed (eikonal.editor.platform::eval-result-status result))
                (typep condition 'eikonal.editor.platform:eval-cancelled))))
  (check "登记表已清空"
         (zerop (eikonal.editor.platform:active-worker-eval-count))))

(format t "~&@@@ B1-STOP-WORKER checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
