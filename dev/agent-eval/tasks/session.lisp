;;; tasks/session.lisp --- AE1 eval-session group.
(in-package #:eikonal.agent-eval)

(add-task
 (make-task
  :name "session-package-persists" :group :session :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-session"
                           :form "(in-package :eikonal.editor.base)"))
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-session"
                           :form "(package-name *package*)")))
  :expect (lambda (row)
            (if (equal (getf row :package) "EIKONAL.EDITOR.BASE")
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "session-isolated" :group :session :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-other"
                           :form "(package-name *package*)")))
  :expect (lambda (row)
            (if (equal (getf row :package) "COMMON-LISP-USER")
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "session-reset-marker" :group :session :needs :headless
  :call (lambda ()
          (tool-call :lisp-session-reset (list :session-id "chat:ae1-reset"))
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-reset" :form "(+ 1 1)"))
          (tool-call :lisp-transcript (list :session-id "chat:ae1-reset" :limit 10)))
  :expect (lambda (row)
            (let ((entries (getf row :entries)))
              (if (and (plusp (getf row :total))
                       (find :reset entries :key (lambda (entry) (getf entry :status))))
                  (values t nil)
                  (values nil (format nil "~s" row)))))))

(add-task
 (make-task
  :name "session-snapshot-written" :group :session :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-persist"
                           :form "(+ 2 2)"))
          (tool-call :lisp-session (list :session-id "chat:ae1-persist")))
  :expect (lambda (row)
            (if (and (getf row :persisted)
                     (plusp (getf row :transcript-count)))
                (values t nil)
                (values nil (format nil "~s" row))))))
