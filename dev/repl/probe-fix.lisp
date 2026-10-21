;;; 常驻 REPL 探针：查 text-pane 上的 handle-repaint :after 方法，再手动清掉重放状态、
;;; 强制 replay，最后抓图 —— 排查「内容画不出来」。
;;;   ./repl-eval.sh probe-fix.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(format t "~&@@@ method = ~s~%"
        (ignore-errors
          (find-method #'eikonal.clim:handle-repaint '(:after)
                       (list (find-class 'eikonal.editor.base:text-pane)) nil)))
(format t "~&@@@ pane class = ~s~%" (on-frame-result (lambda () (class-name (class-of (find-text-pane))))))
(format t "~&@@@ 手动修 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (history (eikonal.clim:stream-output-history pane)))
             (eikonal.editor.fundamental-view::forget-painted-state history)
             (eikonal.clim:replay history pane)
             :replayed))))
(sleep 2)
(format t "~&@@@ 手动修后 = ~s~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/repro-manual.ppm"))))
