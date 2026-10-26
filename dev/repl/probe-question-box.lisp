;;; 探针：document 视图里的「问人」选择框还画得出来吗（旧分页视图删掉之后）。
;;;
;;;   cd eikonal
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/repl/probe-question-box.lisp
;;;
;;; 抓图 -> dev/snapshots/chat-question-box.ppm；同时检查框顶那一行下面确实是框，
;;; 正文没有压在框上。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-question-box-probe/")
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
  path)

(defvar *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "question box probe")
(loop repeat 120
      until (and *eikonal* (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
      do (sleep 0.5))
(sleep 2)

(let* ((frame *eikonal*)
       (session (eikonal.chat:make-chat-session))
       (pane (eikonal.editor.base::frame-chat-buffer-pane frame))
       (question (list :id "q1" :question "这条要怎么处理？"
                       :options (vector (list :label "合并" :description "合成一条")
                                        (list :label "分开" :description "各自保留"))))
       (request (list :questions (vector question)))
       (pending (eikonal.editor.base::%make-pending-question request)))
  (loop for i below 12
        do (eikonal.chat:chat-append-message
            session (if (evenp i) :user :assistant)
            (format nil "第 ~d 条消息，用来把面板填到需要滚动一小段的长度。" i)
            :kind :text :final-p (oddp i)))
  (eikonal.editor.base::show-chat-session frame session)
  (sleep 1)
  (eikonal.editor.base::chat-transcript-buffer-focus frame)
  (setf (eikonal.editor.base::pending-question-choice pending)
        (eikonal.editor.base::%make-question-choice question '("合并" "分开"))
        (eikonal.editor.base::frame-user-question frame) pending)
  (eikonal.editor.base::refresh-chat-buffer-pane frame)
  (sleep 1)
  (let* ((mirror (eikonal.clim:sheet-direct-mirror
                  (eikonal.clim:frame-top-level-sheet frame)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (format t "~&@@@ 抓图 -> ~a~%"
            (and image (write-ppm
                        image
                        (merge-pathnames "../snapshots/chat-question-box.ppm"
                                         *load-truename*))))
    (format t "~&@@@ 选择框记录存在: ~a~%"
            (not (null (gethash pane
                                eikonal.editor.base::*chat-question-choice-records*))))))
(finish-output)
(uiop:quit 0)
