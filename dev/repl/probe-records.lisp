;;; 常驻 REPL 探针：打印当前文本窗格的缓冲区行数、output history 类型与 record 个数、
;;; 以及 view 用的 stream 类型 —— 查重放历史的形状。
;;;   ./repl-eval.sh probe-records.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(on-frame-result
 (lambda ()
   (let* ((pane (find-text-pane))
          (view (eikonal.clim:stream-default-view pane))
          (eikonal.view (eikonal.editor.base:eikonal.view view))
          (buffer (eikonal.base:buffer
                   (eikonal.base:analyzer eikonal.view)))
          (history (eikonal.editor.base:output-history view)))
     (list :buffer-lines (eikonal.cluffer:line-count buffer)
           :history-type (type-of history)
           :records (and (typep history 'eikonal.clim:output-record)
                         (length (eikonal.clim:output-record-children history)))
           :stream (type-of (eikonal.editor.base:view-stream view))))))
