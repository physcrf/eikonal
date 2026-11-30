;;; GUI 探针共用的等待原语（GT1 后放在 dev/probes/）。
;;;
;;; 只收语义完全一致、各脚本只是抄了一份的东西。**不要**把下面这些也塞进来：
;;;
;;;   - PUSH-KEY：有 `(frame char)` / `(char &optional modifier)` / `(frame key-name
;;;     key-character)` 三种签名，sheet 与事件字段都不同；
;;;   - MAKE-BUFFER：有的建 text-buffer、有的用 `make-empty-standard-buffer` 兼容
;;;     别名，有的清 undo、有的不清；
;;;   - CLOSE-FRAME：简单版只 `frame-exit`，等线程版还要等 process 退出再 sleep；
;;;     把简单版换成等线程版会改变 teardown 时序，不是去重。
;;;
;;; 用法：load 完 ../bootstrap.lisp 之后 load 本文件（不依赖任何系统）。
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 30) (interval 0.005))
  "轮询 PREDICATE 直到为真或 SECONDS 秒超时，返回最后一次调用的值。

默认 30 秒是各脚本旧默认值（10 / 15 / 30）里的最大值：成功路径一命中就返回，
只有断言要失败时才多等；宁可慢一点，也不让慢机器上的 GUI 审计因默认值变短而抖。"
  (loop repeat (round (/ seconds interval))
        until (funcall predicate)
        do (sleep interval))
  (funcall predicate))
