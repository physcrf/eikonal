;;; 在常驻 REPL 里跑：真实窗口里的软换行。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh check-live-wrap.lisp
;;;
;;; 注意：**不要**用 INSERT-TEXT 往编辑器里塞长文本。它走
;;; eikonal.clim:EXECUTE-FRAME-COMMAND，于是 redisplay 跑在 REPL 起的那个线程上，而
;;; CLIM 的 SDL2 后端在 redisplay 里会读 SDL2 的全局鼠标状态表
;;; (eikonal.sdl2:PUSH-USER-EVENT -> CLIM-SDL2-GET-GLOBAL-MOUSE-STATE)，那张表同时被 SDL2
;;; 事件循环线程写，SBCL 会直接报 "Unsafe concurrent operations on #<HASH-TABLE>"。
;;; 所以这里只做两件安全的事：
;;;   1. 直接往 Cluffer 里插文本（不触发 redisplay）；
;;;   2. 用 eikonal.clim:DISTRIBUTE-EVENT 送一个按键，让 **frame 自己的线程** 处理命令并重绘
;;;      （重绘时 UPDATE-VIEW 会从 pane 视口取折行宽度）。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(start-eikonal)

(defun push-key (char)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0 :modifier-state 0
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

;;; 1. 直接插一段长文本（约 280 个字符，真实窗格放不下）
(format t "~&@@@ 插入 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((view (eikonal.clim:stream-default-view (find-text-pane)))
                  (buffer (eikonal.base:buffer
                           (eikonal.base:analyzer
                            (eikonal.editor.base:eikonal.view view))))
                  (cursor (eikonal.text.editing:point buffer)))
             (loop for i from 0 below 40
                   do (loop for char across (format nil "word~2,'0d " i)
                            do (eikonal.cluffer:insert-item cursor char)))
             (eikonal.cluffer:line-count buffer)))))

;;; 2. 送一个按键：frame 线程跑命令 + 重绘（顺带把折行宽度设上）
(push-key #\a)
(sleep 3)

;;; 3. 读几何（只读缓存/测量，不触发 redisplay）
(format t "~&@@@ 几何 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (view (eikonal.clim:stream-default-view pane))
                  (record (eikonal.editor.base:output-history view))
                  (contents (eikonal.editor.fundamental-view::contents-of-line
                             record 0))
                  (layout (eikonal.editor.fundamental-view::line-layout-for
                           record (eikonal.editor.base:view-stream view)
                           0 contents)))
             (list :wrap-width (eikonal.editor.base:view-wrap-width view)
                   :items (length contents)
                   :rows (mapcar (lambda (row)
                                   (list (eikonal.editor.fundamental-view::row-start row)
                                         (eikonal.editor.fundamental-view::row-end row)
                                         (round (eikonal.editor.fundamental-view::row-width row))))
                                 (eikonal.editor.fundamental-view::line-layout-rows layout))
                   :line-height (eikonal.editor.base:view-line-height view 0)
                   :layout-width (eikonal.editor.base:view-layout-width view))))))

(report-render)
