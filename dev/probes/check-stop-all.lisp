;;; B1/D6 探针：全局 Stop 能杀 child `(loop)`；文字区默认指针是 I-beam。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-stop-all.lisp
;;;
;;; 不开窗：child 是独立 SBCL 进程，SIGKILL 可验证；I-beam 只查类默认 initargs，
;;; 真正的系统指针要开窗看。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; D6：document-surface-pane 的默认指针（实际 make-instance，不查 MOP 表）。
(let ((pane (make-instance 'eikonal.editor.surface:document-surface-pane)))
  (format t "~&pane cursor: ~s~%" (eikonal.clim:sheet-pointer-cursor pane))
  (assert (eq :i-beam (eikonal.clim:sheet-pointer-cursor pane))))

;; B1：child 里的 (loop) 能被全局 Stop 杀掉。
(defvar *child-result* nil)
(defvar *child-thread*
  (bt:make-thread
   (lambda ()
     (setf *child-result*
           (eikonal.editor.platform:eval-in-child '(loop) :timeout 60 :profile :core)))
   :name "stop-all-probe-child"))

(defun inflight-count ()
  (bt:with-lock-held (eikonal.editor.platform:*eval-child-inflight-lock*)
    (hash-table-count eikonal.editor.platform:*eval-child-inflight*)))

(let ((deadline (+ (get-internal-real-time) (* 10 internal-time-units-per-second))))
  (loop until (plusp (inflight-count))
        while (< (get-internal-real-time) deadline)
        do (sleep 0.1)))
(format t "~&inflight before stop: ~d~%" (inflight-count))
(assert (plusp (inflight-count)))

(let* ((start (get-internal-real-time))
       (result (eikonal.editor.platform:stop-running-work))
       (killed (getf result :eval-children)))
  (format t "~&stop-running-work: ~s~%" result)
  (assert (>= killed 1))
  (bt:join-thread *child-thread*)
  (let ((elapsed (/ (- (get-internal-real-time) start)
                    internal-time-units-per-second)))
    (format t "~&child finished in ~,2fs, status=~a~%"
            elapsed
            (eikonal.editor.platform::eval-result-status *child-result*))
    (assert (< elapsed 10))
    (assert (not (eq :ok (eikonal.editor.platform::eval-result-status *child-result*))))))

(format t "~&@@@ B1-STOP-ALL-PROBE-OK~%")
