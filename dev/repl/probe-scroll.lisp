;;; 取证：滚动时可视行范围与「真正画了哪些行」。
;;;
;;;   ./eikonal-repl-up.sh
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh probe-scroll.lisp
;;;
;;; 要回答的是：滚下去之后 (a) 视图认得的可视行范围对不对，(b) 重放真的把
;;; 这些行画上去了没有（指纹表里存着哪些行 = 上一次重放画过哪些行）。
;;;
;;; **不要用 INSERT-TEXT 灌文本**：它走 EXECUTE-FRAME-COMMAND，redisplay 会跑到
;;; REPL 线程上，撞上 SDL2 后端的全局鼠标表报 "Unsafe concurrent operations"
;;; （见 check-live-wrap.lisp 的说明）。直接往 Cluffer 里插，再 push-key 让 frame
;;; 自己的线程重绘。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(start-eikonal)

(defparameter *snap-dir* "/home/crf/.quicklisp/local-projects/eikonal/dev/snapshots/")

;;; 60 行带编号的文本，足够超过一屏（视口约 29 行）。缓冲区里已经有行就跳过，
;;; 一个 REPL 可以反复跑这个探针。
(format t "~&@@@ 插入后行数 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((view (eikonal.clim:stream-default-view (find-text-pane)))
                  (buffer (eikonal.base:buffer
                           (eikonal.base:analyzer
                            (eikonal.editor.base:eikonal.view view))))
                  (cursor (eikonal.text.editing:point buffer)))
             (when (< (eikonal.cluffer:line-count buffer) 60)
               ;; 用 text.editing 的 INSERT-ITEMS：它认得 #\Newline（走 SPLIT-LINE），
               ;; 直接 cluffer:insert-item 会把换行当成普通 item 插进同一行。
               (loop for i from 0 below 60
                     do (eikonal.text.editing:insert-items
                         cursor (format nil "line ~2,'0d .......... tail~%" i))))
             (eikonal.cluffer:line-count buffer)))))

(push-key #\a)
(sleep 3)

(defun scroll-state (&optional frame)
  "视图认得的可视行范围，以及指纹表里实际画过的行。"
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (view (eikonal.clim:stream-default-view pane))
              (analyzer (eikonal.base:analyzer
                         (eikonal.editor.base:eikonal.view view)))
              (region (eikonal.clim:pane-viewport-region pane)))
         (multiple-value-bind (l top r bottom)
             (eikonal.clim:bounding-rectangle* region)
           (declare (ignore l r))
           (let ((first (eikonal.editor.base:view-line-at-y view top))
                 (last (eikonal.editor.base:view-line-at-y view (max 0 (1- bottom)))))
             (list :scroll (pane-scroll-y frame)
                   :region-y (list (round top) (round bottom))
                   :first first
                   :last last
                   :expected-count (1+ (- last first))
                   :painted (sort (loop for k being the hash-keys
                                          of (eikonal.editor.fundamental-view::line-fingerprints
                                              analyzer)
                                        collect k)
                                  #'<)))))))))

(format t "~&@@@ 顶部 ~s~%" (scroll-state))
(snapshot-frame (concatenate 'string *snap-dir* "scroll-top.ppm"))

;; 滚 8 格（每格 40 像素），分步送事件，让命令循环每格重画一次。
(dotimes (i 8)
  (push-scroll 1)
  (sleep 0.4))

(sleep 1)
(format t "~&@@@ 滚后 ~s~%" (scroll-state))
(snapshot-frame (concatenate 'string *snap-dir* "scroll-after.ppm"))

;; 再滚回去，确认没有残留。
(dotimes (i 8)
  (push-scroll -1)
  (sleep 0.4))
(sleep 1)
(format t "~&@@@ 回顶 ~s~%" (scroll-state))
(snapshot-frame (concatenate 'string *snap-dir* "scroll-back.ppm"))
