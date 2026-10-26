;;; 探针：思考中光标上下移动 + 实时行只重画那一行之后，屏上有没有残影。
;;;
;;;   cd eikonal
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/repl/probe-chat-think-visual.lisp
;;;
;;; 抓三张图到 ../snapshots/：
;;;   chat-think-1.ppm  刚进入思考（实时行在底部）
;;;   chat-think-2.ppm  光标上移 8 行（跨过用户气泡 / 折叠摘要）后，实时行又变了一次
;;;   chat-think-3.ppm  再上移 4 行，并追加一条正式消息（视图重建一次）
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-think-visual-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defun write-ppm (image path)
  (let ((array (climi::pattern-array image))
        (w (climi::pattern-width image))
        (h (climi::pattern-height image)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (flet ((put (string)
               (map nil (lambda (c) (write-byte (char-code c) out)) string)))
        (put (format nil "P6~%~a ~a~%255~%" w h))
        (dotimes (y h)
          (dotimes (x w)
            (let ((pixel (aref array y x)))
              (write-byte (ldb (byte 8 16) pixel) out)
              (write-byte (ldb (byte 8 8) pixel) out)
              (write-byte (ldb (byte 8 0) pixel) out)))))))
  (format t "~&@@@ 抓图 -> ~a~%" path))

(defun snapshot (name)
  (let* ((mirror (eikonal.clim:sheet-direct-mirror
                  (eikonal.clim:frame-top-level-sheet *eikonal*)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (when image
      (write-ppm image
                 (merge-pathnames (format nil "../snapshots/~a.ppm" name)
                                  *load-truename*)))))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "think visual probe")
(loop repeat 120
      until (and *eikonal* (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
      do (sleep 0.5))
(sleep 2)

(let* ((frame *eikonal*)
       (session (eikonal.chat:make-chat-session))
       (pane (eikonal.editor.base::frame-chat-buffer-pane frame)))
  (eikonal.chat:chat-append-message session :user "先问一句：这段逻辑该怎么拆？" :kind :text)
  (eikonal.chat:chat-append-message session :assistant
                                    "先把状态收拢到一个地方，再把绘制拆开。"
                                    :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant
                                    (format nil "第一段回答。~%~%```~% (defun f (x) (+ x 1))~%```~%~%第二段回答，带一点**粗体**。")
                                    :kind :text :final-p t)
  (eikonal.chat:chat-append-message session :user
                                    "再说说为什么气泡里按方向键会卡？这是一条比较长的用户消息，用来跨几行。"
                                    :kind :text)
  (eikonal.chat:chat-append-message session :assistant
                                    "因为每一格都整页重画。"
                                    :kind :text :final-p t)
  (eikonal.editor.base::show-chat-session frame session)
  (sleep 1.5)
  (eikonal.editor.base::chat-transcript-buffer-focus frame)
  (eikonal.editor.base::chat-transcript-buffer-redraw frame pane)
  (sleep 0.5)
  (setf (eikonal.chat:chat-session-state session) :running)
  (eikonal.chat:chat-session-note-live-reasoning
   session "先把问题拆成两步：第一步找出卡顿来自哪一次重画，第二步只重画真正变了的那一行。")
  (eikonal.editor.base::refresh-live-reasoning frame)
  (sleep 0.4)
  (snapshot "chat-think-1")
  (dotimes (i 8)
    (eikonal.editor.base::chat-document-move-caret frame :previous)
    (sleep 0.03))
  (eikonal.chat:chat-session-note-live-reasoning
   session "第二步要确认气泡和折叠摘要上也不会留下旧方块。")
  (eikonal.editor.base::refresh-live-reasoning frame)
  (sleep 0.4)
  (snapshot "chat-think-2")
  (dotimes (i 4)
    (eikonal.editor.base::chat-document-move-caret frame :previous)
    (sleep 0.03))
  (eikonal.chat:chat-append-message session :assistant
                                    "追加一条正式消息，让视图重建一次。"
                                    :kind :text :final-p t)
  (eikonal.editor.base::refresh-chat-buffer-pane frame :follow nil)
  (sleep 0.4)
  (snapshot "chat-think-3")
  (format t "~&@@@ caret=~s line=~s~%"
          (eikonal.editor.base::chat-transcript-document-caret pane)
          (eikonal.editor.base::chat-transcript-document-caret-line pane)))
(finish-output)
(uiop:quit 0)
