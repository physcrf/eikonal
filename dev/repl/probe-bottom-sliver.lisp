;;; 探针：对话区底边那条「残线」—— 最后一行被底边切掉、只露出顶上一点。
;;;
;;;   cd eikonal
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/repl/probe-bottom-sliver.lisp
;;;
;;; 验两件事：
;;;   1. 差一点点到底（最后一行的底边落在下边距里）时，下边距那一条里**一个墨点都
;;;      没有**（用户 2026-10-26 报的「好像后面还有文字，只显示了顶上一点」）；
;;;   2. REFRESH-CHAT-BUFFER-PANE :FOLLOW T 真的把 document 的跟随恢复回来。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-bottom-sliver-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))
(defparameter *eikonal* nil)
(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "bottom sliver probe")
(loop repeat 80 until (and *eikonal* (eikonal.editor.base::frame-chat-status *eikonal*))
      do (sleep 0.5))
(sleep 2)
(defun pane-rect (pane)
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation pane) 0 0)
    (list (round x) (round y)
          (round (+ x (eikonal.clim:bounding-rectangle-width pane)))
          (round (+ y (eikonal.clim:bounding-rectangle-height pane))))))
(defun framebuffer ()
  (let* ((mirror (eikonal.clim:sheet-direct-mirror (eikonal.clim:frame-top-level-sheet *eikonal*)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (values (and image (climi::pattern-array image))
            (and image (climi::pattern-width image))
            (and image (climi::pattern-height image)))))
(defun ink-rows (pane y1 y2)
  "Y1..Y2（含头不含尾，窗格坐标）里每一行有多少非白像素。"
  (let* ((rect (pane-rect pane))
         (x1 (first rect)) (x2 (third rect)))
    (multiple-value-bind (array width height) (framebuffer)
      (loop for y from (max 0 y1) below (min height y2)
            collect (let ((count 0))
                      (loop for x from (max 0 x1) below (min width x2)
                            do (unless (= (aref array y x) #xFFFFFFFF) (incf count)))
                      (cons y count))))))
(let* ((frame *eikonal*)
       (session (eikonal.editor.base::frame-chat-session frame))
       (transcript (eikonal.editor.base::frame-chat-buffer-pane frame))
       (margin eikonal.editor.base::+chat-transcript-vertical-margin+))
  (loop for i from 1 to 30
        do (eikonal.chat:chat-append-message session :user (format nil "问题 ~d" i) :kind :text)
           (eikonal.chat:chat-append-message session :assistant
                                             (format nil "回答 ~d：一段够长的回答。" i)
                                             :kind :text :final-p t))
  (eikonal.editor.base::show-chat-session frame session)
  (setf (eikonal.editor.base::chat-transcript-buffer-view transcript) nil
        (eikonal.editor.base::chat-transcript-buffer-view-stamp transcript) nil)
  (eikonal.editor.base::refresh-chat-buffer-pane frame :follow t)
  (sleep 0.8)
  (let* ((rect (pane-rect transcript))
         (pane-bottom (fourth rect))
         (page-bottom (- pane-bottom margin)))
    ;; 跟底时：最后一行的底边正好落在页区下沿，下边距干净。
    (let ((ink (remove-if (lambda (row) (zerop (cdr row)))
                          (ink-rows transcript page-bottom pane-bottom))))
      (check "跟底时下边距没有墨" (null ink) (format nil "~s" ink)))
    (check "跟底标记是 T"
           (eikonal.editor.base::chat-transcript-document-follow-p transcript))
    ;; 差一点点到底：最后一行的下半截压进下边距 —— 修之前这里会露出「顶上一点」。
    (let* ((height (eikonal.clim:bounding-rectangle-height transcript))
           (limit (max 0 (- (+ (eikonal.editor.base::chat-transcript-document-content-height transcript)
                               (* 2 margin))
                            height))))
      (setf (eikonal.editor.base::chat-transcript-document-follow-p transcript) nil
            ;; 约一行高（行高 ~30）：最后一行的顶上几像素正好压在窗格底边上。
            (eikonal.editor.base::chat-transcript-document-scroll transcript) (- limit 40d0))
      (eikonal.editor.base::refresh-chat-buffer-pane frame)
      (sleep 0.5)
      (let ((ink (remove-if (lambda (row) (zerop (cdr row)))
                            (ink-rows transcript page-bottom pane-bottom))))
        (check "差 40 像素到底时下边距没有墨" (null ink) (format nil "~s" ink))))
    ;; :FOLLOW T 要把 document 的跟随恢复回来。
    (eikonal.editor.base::refresh-chat-buffer-pane frame :follow t)
    (sleep 0.5)
    (check ":follow t 恢复了 document 跟随"
           (eikonal.editor.base::chat-transcript-document-follow-p transcript))
    (let ((ink (remove-if (lambda (row) (zerop (cdr row)))
                          (ink-rows transcript page-bottom pane-bottom))))
      (check ":follow t 之后下边距没有墨" (null ink) (format nil "~s" ink)))
    ;; 实时思考那一拍不能把翻上去的读者拽回底部。
    (setf (eikonal.editor.base::chat-transcript-document-follow-p transcript) nil
          (eikonal.editor.base::chat-transcript-document-scroll transcript)
          (- (eikonal.editor.base::chat-transcript-document-scroll transcript) 60d0))
    (eikonal.editor.base::refresh-live-reasoning frame)
    (sleep 0.3)
    (check "实时行刷新不把视图拽回底部"
           (null (eikonal.editor.base::chat-transcript-document-follow-p transcript)))
    ;; 代码卡 / 表格的边框按整组真实上下沿画，行筛选不住；同样不许漏进下边距。
    (eikonal.chat:chat-append-message
     session :assistant
     (with-output-to-string (s)
       (format s "看这段：~%```lisp~%")
       (loop for i from 1 to 12 do (format s "(defun f~d (x) (* x ~d))~%" i i))
       (format s "```"))
     :kind :text :final-p t)
    (eikonal.editor.base::refresh-chat-buffer-pane frame :follow t)
    (sleep 0.6)
    (let* ((height (eikonal.clim:bounding-rectangle-height transcript))
           (limit (max 0 (- (+ (eikonal.editor.base::chat-transcript-document-content-height transcript)
                               (* 2 margin))
                            height))))
      (setf (eikonal.editor.base::chat-transcript-document-follow-p transcript) nil
            (eikonal.editor.base::chat-transcript-document-scroll transcript) (- limit 40d0))
      (eikonal.editor.base::refresh-chat-buffer-pane frame)
      (sleep 0.5)
      (let ((ink (remove-if (lambda (row) (zerop (cdr row)))
                            (ink-rows transcript page-bottom pane-bottom))))
        (check "卡片压在底边时下边距没有墨" (null ink) (format nil "~s" ink)))))
  (format t "~&@@@ 共 ~a 项，失败 ~a 项~%" *checks* *failures*)
  (finish-output)
  (uiop:quit (if (zerop *failures*) 0 1)))
