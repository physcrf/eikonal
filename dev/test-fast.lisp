;;; 快速套件（Q2-B2）：只加载纯层，不碰 CLIM、不开窗、不跑门禁脚本。
;;;
;;;   make test-fast
;;;
;;; 覆盖 eikonal.document（位置/事务/撤销/fragment）与 eikonal.typesetting
;;; （固定度量、几何快照、增量等价、断行、查询）。分工：
;;;   * test-fast：改纯层时的第一道，秒级；
;;;   * make test：同一套纯层 + 4 条核心数据完整性检查（GT1 之后唯一自动安全网）。
;;;
;;; 预算：TEST_FAST_BUDGET_MS 默认 5000；超预算只提示不失败（冷 fasl 第一次
;;; 编译必然超）。TEST_FAST_STRICT=1 时超预算也失败。
(cl:in-package #:cl-user)
(defparameter *started* (get-internal-real-time)
  "脚本自己的起点：预算覆盖「加载 + 跑套件」，SBCL 启动不计。")

(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(defparameter *budget-ms*
  (or (ignore-errors
        (parse-integer (uiop:getenv "TEST_FAST_BUDGET_MS") :junk-allowed t))
      5000))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.document/tests" :silent t)
  (ql:quickload "eikonal.typesetting/tests" :silent t)
  (ql:quickload "eikonal.focus/tests" :silent t))

(let* ((document-ok (eikonal.document.tests:run-document-tests))
       (typesetting-ok (eikonal.typesetting.tests:run-typesetting-tests))
       (focus-ok (eikonal.focus.tests:run-focus-tests))
       (elapsed-ms (round (* 1000.0 (/ (- (get-internal-real-time) *started*)
                                       internal-time-units-per-second)))))
  (format t "~&@@@ test-fast：加载 + 套件 ~d ms（预算 ~d ms）~%" elapsed-ms *budget-ms*)
  (when (> elapsed-ms *budget-ms*)
    (format t "~&@@@ 注意：超过预算。冷 fasl 第一次会编译；再跑一次通常是热的。~%")
    (when (uiop:getenv "TEST_FAST_STRICT")
      (format t "~&@@@ TEST-FAST-OVER-BUDGET~%")
      (uiop:quit 1)))
  (if (and document-ok typesetting-ok focus-ok)
      (progn (format t "~&@@@ TEST-FAST-OK~%") (uiop:quit 0))
      (progn (format t "~&@@@ TEST-FAST-FAILED~%") (uiop:quit 1))))
