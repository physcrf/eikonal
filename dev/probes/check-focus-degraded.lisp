;;; check-focus-degraded.lisp --- FM4 F4.6: deferred projection repair.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-degraded.lisp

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

(defun to-b (manager &key damage)
  (eikonal.focus:make-focus-path-plan
   :from-path (eikonal.focus:focus-manager-path manager)
   :to-path (eikonal.focus:make-focus-path
             :context-ids '(:root :b) :active-id :b
             :generation (eikonal.focus:focus-manager-generation manager))
   :reason :command
   :generation (eikonal.focus:focus-manager-generation manager)
   :damage damage))

(let* ((manager (make-manager))
       (plan (to-b manager :damage '((:damage 1 2 3 4)))))
  (eikonal.focus:focus-activate manager :a)
  (check "deferred 只登记，不立刻切 active"
         (and (eq :deferred (eikonal.focus:apply-focus-path-plan
                             manager plan :projection :deferred))
              (eq :a (eikonal.focus:focus-manager-active-id manager))
              (not (null (eikonal.focus:focus-manager-pending-repair manager)))))
  (check "deferred 保留 damage"
         (equal '((:damage 1 2 3 4))
                (eikonal.focus:focus-plan-damage
                 (eikonal.focus:focus-manager-pending-repair manager))))
  (check "repair 激活 to-path leaf"
         (and (eikonal.focus:focus-manager-repair-projection manager)
              (eq :b (eikonal.focus:focus-manager-active-id manager))
              (null (eikonal.focus:focus-manager-pending-repair manager))))
  (check "repair 幂等：第二次没有 pending" 
         (null (eikonal.focus:focus-manager-repair-projection manager)))
  ;; A new transition repairs the previous deferred projection first.
  (eikonal.focus:focus-activate manager :a)
  (eikonal.focus:apply-focus-path-plan manager (to-b manager) :projection :deferred)
  (eikonal.focus:with-focus-manager-transition (manager :reason :command) nil)
  (check "下一次 transition 前完成 repair"
         (and (eq :b (eikonal.focus:focus-manager-active-id manager))
              (null (eikonal.focus:focus-manager-pending-repair manager))))
  (eikonal.focus:focus-activate manager :a)
  (check "repair 后仍能显式切回 a"
         (eq :a (eikonal.focus:focus-manager-active-id manager))))

(format t "~&@@@ FOCUS-DEGRADED：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
