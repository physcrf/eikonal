;;; tasks/image.lisp --- AE1 image group.
(in-package #:eikonal.agent-eval)

(add-task
 (make-task
  :name "image-checkpoint" :group :image :needs :headless
  :call (lambda () (tool-call :lisp-checkpoint '()))
  :expect (lambda (row)
            (if (and (integerp (getf row :generation))
                     (member (getf row :cold-p) '(t nil))
                     (member (getf row :truncated) '(t nil))
                     (listp (getf row :recipe)))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "child-eval" :group :image :needs :headless
  :call (lambda ()
          (tool-call :eval-child (list :form "(+ 1 2)" :profile "workspace")))
  :expect (lambda (row)
            (if (and (eq (getf row :status) :ok)
                     (search "3" (getf row :printed)))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "child-replay-session" :group :image :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-replay"
                           :form "(in-package :cl-user)"))
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-replay"
                           :form "(defun ae1-probe-fn () :ae1-ok)"))
          (tool-call :eval-child
                     (list :form "(ae1-probe-fn)"
                           :profile "workspace"
                           :replay-session t :replay-limit 20
                           :session-id "chat:ae1-replay")))
  :expect (lambda (row)
            (let ((replay (getf row :replay)))
              (if (and (eq (getf row :status) :ok)
                       (search "AE1-OK" (or (getf row :printed) ""))
                       replay
                       (plusp (getf replay :count))
                       (zerop (getf replay :failed)))
                  (values t nil)
                  (values nil (format nil "~s" row)))))))

(add-task
 (make-task
  :name "child-core-replay-refused" :group :image :needs :headless
  :expect-error "REPLAY_NEEDS_WORKSPACE"
  :call (lambda ()
          (tool-call :eval-child
                     (list :form "(+ 1 2)" :profile "core"
                           :replay-session t
                           :session-id "chat:ae1-replay")))))

(add-task
 (make-task
  :name "child-class-isolation" :group :image :needs :headless
  :call (lambda ()
          (let ((child (tool-call :eval-child
                                  (list :form "(defclass ae1-child-only () ())"
                                        :profile "workspace"))))
            (let ((symbol (find-symbol "AE1-CHILD-ONLY" :cl-user)))
              (list :child child
                    :main-class (and symbol (find-class symbol nil))))))
  :expect (lambda (r)
            (if (and (eq (getf (getf r :child) :status) :ok)
                     (null (getf r :main-class)))
                (values t nil)
                (values nil (format nil "~s" r))))))
