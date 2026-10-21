;;; 在常驻 REPL 里跑：开窗 -> 打字 -> 看渲染与几何，验证新的行布局在真实 pane 上没坏。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh check-live-layout.lisp
;;;
;;; 注意：只有 INSERT-TEXT / ON-FRAME-RESULT 里才有 frame 的动态上下文
;;; （eikonal.esclados.frame:*ESCLADOS-INSTANCE*），在 REPL 顶层直接调 BUFFER-SUMMARY
;;; 之类需要 current-window 的函数会报 present-window NIL。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(start-eikonal)
(insert-text "Hello layout")

(format t "~&@@@ 缓冲区 = ~s~%"
        (on-frame-result (lambda () (buffer-summary))))

(format t "~&@@@ 几何 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (view (eikonal.clim:stream-default-view pane)))
             (list :view (type-of view)
                   :line-height-0 (eikonal.editor.base:view-line-height view 0)
                   :line-top-1 (eikonal.editor.base:view-line-top view 1)
                   :layout-height (eikonal.editor.base:view-layout-height view)
                   :layout-width (eikonal.editor.base:view-layout-width view)
                   :pixel-30-5 (multiple-value-list
                                (eikonal.editor.base:view-position-at-pixel
                                 view 30 5)))))))

(report-render)
