;;; F3：包自动加载三档的启动预算（每档一个独立进程；热 fasl）。
;;;
;;;   make startup-budget
;;;   EIKONAL_PACKAGE_AUTO_LOAD=none sbcl --non-interactive \
;;;     --load dev/probes/measure-package-startup.lisp
;;;
;;; 计时只算 EIKONAL.PACKAGE:PACKAGE-STARTUP（initialize + lock check + auto-load），
;;; 不含编辑器系统加载与开窗；数字与模式打一行给脚本/人读。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t))

(let* ((mode (or (uiop:getenv "EIKONAL_PACKAGE_AUTO_LOAD") "(default)"))
       (start (get-internal-real-time))
       (loaded (eikonal.package:package-startup))
       (elapsed-ms (round (* 1000 (/ (- (get-internal-real-time) start)
                                     internal-time-units-per-second)))))
  (format t "~&=== STARTUP-BUDGET mode=~a loaded=~d ms=~d ===~%"
          mode (length loaded) elapsed-ms)
  (format t "~~ packages: ~{~a~^, ~}~%"
          (mapcar #'eikonal.package:package-desc-name loaded)))
(format t "~&@@@ STARTUP-BUDGET-DONE~%")
