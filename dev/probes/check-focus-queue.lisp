;;; check-focus-queue.lisp --- FM4 F4.6: queue requests revalidate/merge/drop.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-queue.lisp

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun make-manager ()
  (let ((manager (eikonal.focus:make-focus-manager :history-limit 8)))
    (eikonal.focus:focus-register-context
     manager (eikonal.focus:make-focus-context :id :root :kind :frame))
    (eikonal.focus:focus-register-context
     manager (eikonal.focus:make-focus-context :id :a :kind :pane :parent-id :root))
    (eikonal.focus:focus-register-context
     manager (eikonal.focus:make-focus-context :id :b :kind :pane :parent-id :root))
    manager))

(let* ((manager (make-manager))
       (ran nil))
  (eikonal.focus:focus-activate manager :a)
  (eikonal.focus:focus-manager-enqueue-request
   manager
   (eikonal.focus:make-focus-queue-request
    :context-id :b :reason :command
    :generation (eikonal.focus:focus-manager-generation manager)
    :thunk (lambda () (setf ran :ok))))
  (eikonal.focus:with-focus-manager-transition (manager :reason :command)
    (eikonal.focus:focus-activate manager :a))
  (check "有效请求在事务后执行并激活目标"
         (and (eq :ok ran) (eq :b (eikonal.focus:focus-manager-active-id manager)))))

(let* ((manager (make-manager))
       (ran nil))
  (eikonal.focus:focus-activate manager :a)
  (eikonal.focus:focus-manager-enqueue-request
   manager
   (eikonal.focus:make-focus-queue-request
    :context-id :missing :reason :command
    :thunk (lambda () (setf ran :bad))))
  (eikonal.focus:with-focus-manager-transition (manager :reason :command)
    (eikonal.focus:focus-activate manager :a))
  (check "目标已删除的请求被丢弃" (null ran)))

(let* ((manager (make-manager))
       (ran nil))
  (eikonal.focus:focus-activate manager :a)
  (eikonal.focus:focus-manager-enqueue-request
   manager
   (eikonal.focus:make-focus-queue-request
    :context-id :b :reason :command :valid-until 0
    :thunk (lambda () (setf ran :bad))))
  (eikonal.focus:with-focus-manager-transition (manager :reason :command)
    (eikonal.focus:focus-activate manager :a))
  (check "过期请求被丢弃" (null ran)))

(let* ((manager (make-manager))
       (count 0))
  (eikonal.focus:focus-activate manager :a)
  (dotimes (i 3)
    (declare (ignore i))
    (eikonal.focus:focus-manager-enqueue-request
     manager
     (eikonal.focus:make-focus-queue-request
      :context-id :b :reason :command
      :thunk (lambda () (incf count)))))
  (eikonal.focus:with-focus-manager-transition (manager :reason :command)
    (eikonal.focus:focus-activate manager :a))
  (check "同 context/reason 的排队请求合并成一次" (= 1 count)))

(format t "~&@@@ FOCUS-QUEUE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
