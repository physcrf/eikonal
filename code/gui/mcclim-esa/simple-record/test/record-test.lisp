;;; 一个最小的 CLIM 测试应用 record-test：一个应用窗格加一个交互窗格，命令用于
;;; 把窗格顶层输出记录换成 simple editor 的 record，以及 inspect / trace 重放。
(cl:in-package #:eikonal.clim.simple.editor.record.test)

(eikonal.clim:define-application-frame record-test ()
  ()
  (:panes
   (app :application :width 200 :height 300)
   (int :interactor :width 200 :height 100))
  (:layouts
   (default (eikonal.clim:vertically () app int))))

(defun record-test ()
  (eikonal.clim:run-frame-top-level (eikonal.clim:make-application-frame 'record-test)))

(define-record-test-command (quit :name t) ()
  (eikonal.clim:frame-exit eikonal.clim:*application-frame*))

(define-record-test-command (inspect :name t) ()
  (eikonal.clouseau:inspect eikonal.clim:*application-frame*))

(define-record-test-command (com-trace :name t) ()
  (format *trace-output* "~%++++++++++++++++++++ trace~%")
  (trace eikonal.clim:replay-output-record))

(define-record-test-command (com-untrace :name t) ()
  (format *trace-output* "~%-------------------- untrace~%")
  (untrace))

;;; Replace the existing top-level output record in the application
;;; pane by an instance of our new one.
(define-record-test-command (com-replace :name t) ()
  (let ((pane (eikonal.clim:find-pane-named eikonal.clim:*application-frame* 'app)))
    (reinitialize-instance
     pane
     :output-record (make-instance 'eikonal.clim.simple.editor.record:record))))

(define-record-test-command (com-insert :name t)
    ((line-number 'integer) (text 'string))
  (declare (ignore line-number text)))
