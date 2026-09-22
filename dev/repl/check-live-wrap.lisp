;;; 在常驻 REPL 里跑：真实窗口里的软换行。
;;;
;;;   ./climacs-repl-up.sh
;;;   echo '(start-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
;;;   ./repl-eval.sh check-live-wrap.lisp
;;;
;;; 注意：**不要**用 INSERT-TEXT 往编辑器里塞长文本。它走
;;; CLIM:EXECUTE-FRAME-COMMAND，于是 redisplay 跑在 REPL 起的那个线程上，而
;;; McCLIM 的 SDL2 后端在 redisplay 里会读 SDL2 的全局鼠标状态表
;;; (SDL2:PUSH-USER-EVENT -> CLIM-SDL2-GET-GLOBAL-MOUSE-STATE)，那张表同时被 SDL2
;;; 事件循环线程写，SBCL 会直接报 "Unsafe concurrent operations on #<HASH-TABLE>"。
;;; 所以这里只做两件安全的事：
;;;   1. 直接往 Cluffer 里插文本（不触发 redisplay）；
;;;   2. 用 CLIM:DISTRIBUTE-EVENT 送一个按键，让 **frame 自己的线程** 处理命令并重绘
;;;      （重绘时 UPDATE-VIEW 会从 pane 视口取折行宽度）。

(start-climacs)

(defun push-key (char)
  (clim:distribute-event
   (clim:find-port)
   (make-instance 'clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0 :modifier-state 0
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

;;; 1. 直接插一段长文本（约 280 个字符，真实窗格放不下）
(format t "~&@@@ 插入 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((view (clim:stream-default-view (find-text-pane)))
                  (buffer (second-climacs-base:buffer
                           (second-climacs-base:analyzer
                            (second-climacs-clim-base:climacs-view view))))
                  (cursor (text.editing:point buffer)))
             (loop for i from 0 below 40
                   do (loop for char across (format nil "word~2,'0d " i)
                            do (cluffer:insert-item cursor char)))
             (cluffer:line-count buffer)))))

;;; 2. 送一个按键：frame 线程跑命令 + 重绘（顺带把折行宽度设上）
(push-key #\a)
(sleep 3)

;;; 3. 读几何（只读缓存/测量，不触发 redisplay）
(format t "~&@@@ 几何 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (view (clim:stream-default-view pane))
                  (record (second-climacs-clim-base:output-history view))
                  (contents (second-climacs-clim-view-fundamental::contents-of-line
                             record 0))
                  (layout (second-climacs-clim-view-fundamental::line-layout-for
                           record (second-climacs-clim-base:view-stream view)
                           0 contents)))
             (list :wrap-width (second-climacs-clim-base:view-wrap-width view)
                   :items (length contents)
                   :rows (mapcar (lambda (row)
                                   (list (second-climacs-clim-view-fundamental::row-start row)
                                         (second-climacs-clim-view-fundamental::row-end row)
                                         (round (second-climacs-clim-view-fundamental::row-width row))))
                                 (second-climacs-clim-view-fundamental::line-layout-rows layout))
                   :line-height (second-climacs-clim-base:view-line-height view 0)
                   :layout-width (second-climacs-clim-base:view-layout-width view))))))

(report-render)
