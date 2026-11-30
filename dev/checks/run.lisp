;;; `make test` 的 in-process runner：一个 SBCL 进程跑完纯层 FiveAM 套件与
;;; 4 条核心数据完整性检查。
;;;
;;;   make test
;;;   sbcl --non-interactive --disable-debugger --load dev/checks/run.lisp
;;;
;;; GT1（2026-11-30）的形态：
;;;   * 无锁、无 fresh-process 编排、无 gate-report、无超时看门狗；
;;;   * 目标 <10s；失败时打印检查文件名 + 检查名，退出码非 0；
;;;   * 4 条检查文件仍可单独 `sbcl --load` 跑（见各文件头）。
;;;
;;; 检查循环在 code/test/checks.lisp（`eikonal.checks:run-dev-checks`）；
;;; 顺序编排在 code/test/all.lisp（纯层先跑，editor 后加载）。
(cl:in-package #:cl-user)

(defparameter *started* (get-internal-real-time)
  "脚本自己的起点：墙钟覆盖「加载 + 跑检查」，SBCL 启动不计。")

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.test" :silent t))

(let ((ok (eikonal.test:run-all)))
  (let ((elapsed-ms (round (* 1000.0 (/ (- (get-internal-real-time) *started*)
                                       internal-time-units-per-second)))))
    (format t "~&@@@ 加载 + 运行 ~d ms~%" elapsed-ms)
    (if ok
        (progn (format t "~&@@@ TEST-OK~%") (uiop:quit 0))
        (progn (format t "~&@@@ TEST-FAILED~%") (uiop:quit 1)))))
