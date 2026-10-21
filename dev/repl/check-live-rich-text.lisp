;;; 在常驻 REPL 里跑：真实窗口里的富文本 —— 给一段加粗放大、行尾插一个行内对象，
;;; 然后重绘并看几何/像素。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh check-live-rich-text.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(start-eikonal)
(insert-text "abcdef")

(format t "~&@@@ 结果 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (view (eikonal.clim:stream-default-view pane))
                  (buffer (eikonal.base:buffer
                           (eikonal.base:analyzer
                            (eikonal.editor.base:eikonal.view view))))
                  (cursor (eikonal.text.editing:point buffer)))
             ;; 第 0 行 [0,3) 加粗 40 号
             (eikonal.base:add-decoration
              buffer 0 0 0 3
              (list :text-style (eikonal.clim:make-text-style :fix :bold 40)))
             ;; 光标处插一个行内对象
             (eikonal.cluffer:insert-item
              cursor
              (eikonal.editor.base:make-box-object
               :name "live-box" :width 40 :height 24 :ascent 24
               :draw (lambda (stream x y ascent)
                       (declare (ignore ascent))
                       (eikonal.clim:draw-rectangle* stream x (- y 24) (+ x 40) y
                                             :filled t :ink eikonal.clim:+red+))))
             (let ((before (eikonal.editor.base:view-line-height view 0)))
               ;; 走真实重绘：replay 会先吃掉 decoration 变更再画
               (eikonal.editor.base:update-view pane view)
               (list :line-height before
                     :line-width (eikonal.editor.base:view-line-width view 0)
                     :layout-height (eikonal.editor.base:view-layout-height
                                     view)
                     :cursor (multiple-value-list
                              (eikonal.editor.base:view-position-at-pixel
                               view 5 5))))))))

(report-render)
