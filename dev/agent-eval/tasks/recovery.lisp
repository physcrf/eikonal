;;; tasks/recovery.lisp --- AE1 failure/recovery group.
(in-package #:eikonal.agent-eval)

(add-task
 (make-task
  :name "eval-restart" :group :recovery :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :form "(restart-case (error \"ae1-boom\") (retry () :retried))"
                           :restart "retry")))
  :expect (lambda (row)
            (if (and (eq (getf row :status) :ok)
                     (search ":RETRIED" (getf row :printed)))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "eval-failure-shape" :group :recovery :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval (list :form "(error \"ae1-boom\")")))
  :expect (lambda (row)
            (let ((condition (getf row :condition)))
              (if (and (eq (getf row :status) :failed)
                       condition
                       (plusp (length (or (getf row :restarts) '()))))
                  (values t nil)
                  (values nil (format nil "~s" row)))))))
