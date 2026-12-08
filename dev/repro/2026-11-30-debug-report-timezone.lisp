;;; 现象：debug-report 的 :TIME 把时区小时当分钟，Asia/Shanghai 打成 -00:08。
;;; 复现：调用 debug-report，比较 :TIME 的偏移与 decode-universal-time。
;;; 期望：+08:00（与本地时区一致）；修复：%DEBUG-TIME-STRING 先乘 60。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "scenario.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defun expected-offset ()
  (let* ((zone (nth-value 8 (decode-universal-time (get-universal-time))))
         (minutes (round (* 60 zone)))
         (offset (abs minutes)))
    (format nil "~a~2,'0d:~2,'0d"
            (if (minusp minutes) "-" "+")
            (floor offset 60) (mod offset 60))))

(eikonal.repro:with-editor-scenario (:name "debug-report-timezone")
  (let* ((report (eikonal.editor.platform:debug-report))
         (time (getf report :time))
         (expected (expected-offset)))
    (eikonal.repro:check 'timezone-suffix
                         (and time (search expected time))
                         (format nil "期望偏移 ~a，实际 ~s" expected time))))
