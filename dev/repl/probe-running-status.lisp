;;; 运行状态那一行：鲸鱼图标 + 蓝色「深度求索中，用时 N 秒」（照 dsh web 的 RunningWhaleTail）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-running-status.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-running-status-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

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

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "running status probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-status *eikonal*))
      do (sleep 0.5))
(sleep 2)

(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.chat::chat-session-turn-started-at session) (get-internal-real-time)
        (eikonal.chat::chat-session-turn-duration session) nil
        (eikonal.chat::chat-session-turn-usage session) nil)
  (eikonal.editor.base::refresh-chat-status *eikonal*))
(sleep 0.8)

(defun pane-rect (pane)
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (list (round x) (round y)
          (round (+ x (eikonal.clim:bounding-rectangle-width pane)))
          (round (+ y (eikonal.clim:bounding-rectangle-height pane))))))

(defun blue-pixels-in (x1 y1 x2 y2)
  (let* ((mirror (eikonal.clim:sheet-direct-mirror
                  (eikonal.clim:frame-top-level-sheet *eikonal*)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (climi::pattern-array image)))
         (count 0))
    (when array
      (loop for y from (max 0 y1) below (min (climi::pattern-height image) y2)
            do (loop for x from (max 0 x1) below (min (climi::pattern-width image) x2)
                     do (let ((pixel (aref array y x)))
                          (when (and (> (ldb (byte 8 0) pixel) 200)
                                     (< (ldb (byte 8 16) pixel) 120)
                                     (< (ldb (byte 8 8) pixel) 120))
                            (incf count))))))
    count))

(let* ((status (eikonal.editor.base::frame-chat-status *eikonal*))
       (rect (pane-rect status))
       (text (eikonal.editor.base::chat-status-text
              (eikonal.editor.base::frame-chat-session *eikonal*))))
  (check "运行行写「深度求索中，用时 N 秒」"
         (and (search "深度求索中" text) (search "用时" text))
         (format nil "~s" text))
  (check "运行行有蓝色字（整行）"
         (plusp (apply #'blue-pixels-in rect))
         (format nil "~s" rect))
  (check "运行行左边有鲸鱼图标（图标那一小条有蓝色像素）"
         (plusp (apply #'blue-pixels-in
                       (list (+ (first rect) 4) (+ (second rect) 4)
                             (+ (first rect) 32) (- (fourth rect) 4))))
         (format nil "~s" rect)))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
       (out (merge-pathnames "../snapshots/panel-running.ppm" *load-truename*)))
  (format t "~&@@@ 抓图 -> ~a~%" (and image (write-ppm image out))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
