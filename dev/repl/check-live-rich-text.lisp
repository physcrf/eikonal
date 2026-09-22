;;; 在常驻 REPL 里跑：真实窗口里的富文本 —— 给一段加粗放大、行尾插一个行内对象，
;;; 然后重绘并看几何/像素。
;;;
;;;   ./climacs-repl-up.sh
;;;   echo '(start-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
;;;   ./repl-eval.sh check-live-rich-text.lisp

(start-climacs)
(insert-text "abcdef")

(format t "~&@@@ 结果 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (view (clim:stream-default-view pane))
                  (buffer (second-climacs-base:buffer
                           (second-climacs-base:analyzer
                            (second-climacs-clim-base:climacs-view view))))
                  (cursor (text.editing:point buffer)))
             ;; 第 0 行 [0,3) 加粗 40 号
             (second-climacs-base:add-decoration
              buffer 0 0 0 3
              (list :text-style (clim:make-text-style :fix :bold 40)))
             ;; 光标处插一个行内对象
             (cluffer:insert-item
              cursor
              (second-climacs-clim-base:make-box-object
               :name "live-box" :width 40 :height 24 :ascent 24
               :draw (lambda (stream x y ascent)
                       (declare (ignore ascent))
                       (clim:draw-rectangle* stream x (- y 24) (+ x 40) y
                                             :filled t :ink clim:+red+))))
             (let ((before (second-climacs-clim-base:view-line-height view 0)))
               ;; 走真实重绘：replay 会先吃掉 decoration 变更再画
               (second-climacs-clim-base:update-view pane view)
               (list :line-height before
                     :line-width (second-climacs-clim-base:view-line-width view 0)
                     :layout-height (second-climacs-clim-base:view-layout-height
                                     view)
                     :cursor (multiple-value-list
                              (second-climacs-clim-base:view-position-at-pixel
                               view 5 5))))))))

(report-render)
