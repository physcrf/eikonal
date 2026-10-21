;;; 富文本演示：把框架的能力铺到一个真实窗口里给你看。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh demo-rich-text.lisp
;;;
;;; 演示内容（都用框架的公开接口，不碰任何具体语言/标记）：
;;;   0 行  普通等宽文本
;;;   1 行  一段加粗放大 40 号、一段绿色、一段黄底（decorations 的三种属性）
;;;   2 行  文字 + 一张内嵌图片（CLIM pattern，框架自带的行内对象）+ 文字
;;;   3 行  一段很长的文本，软换行折成多行
;;;
;;; 注意：演示**不**去清空已有缓冲区。直接用 cluffer 删行/并行会绕过分析器的
;;; 变更通知（GUI 的 insert-table/delete-table 才负责通知它），分析器的 prefix 于
;;; 是留下旧行，重绘就会把旧内容和新内容叠着画。要重复跑就重开一个 frame —— 见
;;; 文件末尾的 (DEMO)。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

;;; ---------------------------------------------------------------------------
;;; 一张 64x40 的图片（红/蓝方格），作为行内对象
;;; ---------------------------------------------------------------------------

(defun make-demo-image ()
  (let ((image (eikonal.clim.render:make-image 64 40))
        (array (climi::pattern-array (eikonal.clim.render:make-image 64 40))))
    ;; 先建出来再取它自己的数组
    (setf array (climi::pattern-array image))
    (dotimes (y 40)
      (dotimes (x 64)
        (setf (aref array y x)
              (cond ((and (< (mod x 16) 8) (< (mod y 16) 8)) #xFFFF3030)
                    ((< (mod x 16) 8) #xFFFFFFFF)
                    ((< (mod y 16) 8) #xFF3030FF)
                    (t #xFF202020)))))
    image))

;;; ---------------------------------------------------------------------------
;;; 铺内容 + 加属性（都在 frame 上下文里，但只动缓冲区，不触发 redisplay）
;;; ---------------------------------------------------------------------------

(defun insert-text-items (cursor string)
  (loop for char across string do (eikonal.cluffer:insert-item cursor char)))

(defun install-rich-demo ()
  (on-frame-result
   (lambda ()
     (let* ((pane (find-text-pane))
            (view (eikonal.clim:stream-default-view pane))
            (eikonal.view (eikonal.editor.base:eikonal.view view))
            (buffer (eikonal.base:buffer
                     (eikonal.base:analyzer eikonal.view)))
            (cursor (eikonal.text.editing:point buffer)))
       (when (plusp (eikonal.cluffer:item-count (eikonal.cluffer:find-line buffer 0)))
         (error "演示要求空缓冲区；请先重开 frame（脚本末尾的 DEMO 会做）"))
       ;; 0 行
       (insert-text-items cursor "plain monospaced text at the default size")
       (eikonal.cluffer:split-line cursor)
       ;; 1 行：加粗放大 / 绿色 / 黄底
       (insert-text-items cursor "BIG BOLD green highl")
       (eikonal.cluffer:split-line cursor)
       ;; 2 行：文字 + 图片 + 文字
       (insert-text-items cursor "image: ")
       (eikonal.cluffer:insert-item cursor (make-demo-image))
       (insert-text-items cursor " <- inline pattern")
       (eikonal.cluffer:split-line cursor)
       ;; 3 行：长文本（软换行）
       (insert-text-items
        cursor
        (with-output-to-string (out)
          (loop for i from 1 to 60 do (format out "word~2,'0d " i))))
       ;; 属性：第 1 行 [0,8) 加粗 40 号；[9,14) 绿色；[15,22) 黄底
       (eikonal.base:add-decoration
        buffer 1 0 1 8 (list :text-style (eikonal.clim:make-text-style :fix :bold 40)))
       (eikonal.base:add-decoration
        buffer 1 9 1 14 (list :ink eikonal.clim:+green+))
       (eikonal.base:add-decoration
        buffer 1 15 1 22 (list :background-ink eikonal.clim:+yellow+))
       (list :lines (eikonal.cluffer:line-count buffer)
             :line1-items (eikonal.cluffer:item-count (eikonal.cluffer:find-line buffer 1)))))))

;;; ---------------------------------------------------------------------------
;;; 送一个按键（C-b，只移动光标）让 frame 自己的线程重绘
;;; ---------------------------------------------------------------------------

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun demo (&optional (ppm #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))
  ;; 重开一个 frame：干净的 scratch 缓冲区，也顺手验证 STOP-EIKONAL 真能把窗口关掉。
  (when (and (boundp '*frame*) *frame*)
    (stop-eikonal))
  (start-eikonal)
  (format t "~&@@@ 铺内容 = ~s~%" (install-rich-demo))
  (push-key #\l eikonal.clim:+control-key+)
  (sleep 3)
  (format t "~&@@@ 几何 = ~s~%"
          (on-frame-result
           (lambda ()
             (let* ((pane (find-text-pane))
                    (view (eikonal.clim:stream-default-view pane)))
               (list :wrap-width (eikonal.editor.base:view-wrap-width view)
                     :line-heights
                     (loop for n from 0 below 4
                           collect (round (eikonal.editor.base:view-line-height
                                           view n)))
                     :line3-rows
                     (let* ((record (eikonal.editor.base:output-history view))
                            (contents (eikonal.editor.fundamental-view::contents-of-line
                                       record 3))
                            (layout (eikonal.editor.fundamental-view::line-layout-for
                                     record (eikonal.editor.base:view-stream view)
                                     3 contents)))
                       (length (eikonal.editor.fundamental-view::line-layout-rows
                                layout)))
                     :layout-width (eikonal.editor.base:view-layout-width view))))))
  (format t "~&@@@ 快照 = ~a~%"
          (on-frame-result (lambda () (snapshot-frame ppm))))
  *frame*)

(demo)
