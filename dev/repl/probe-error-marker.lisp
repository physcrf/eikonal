;;; 出错行前面的红点：照 dsh web 的 turnErrorRow（红点 + 红色「处理失败：」+ 消息）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-error-marker.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-error-marker-probe/")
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

(defparameter *out*
  (merge-pathnames "../snapshots/panel-error.ppm" *load-truename*))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "error marker probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (eikonal.chat:chat-append-message
   session :assistant "后端连接失败：connection refused。" :kind :error :final-p t)
  (eikonal.chat:chat-append-message
   session :assistant "这一回合被打断了。" :kind :interrupt :final-p t))
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1.5)

(defun text-records ()
  (let ((out '()))
    (labels ((walk (record)
               (when (eikonal.clim:text-displayed-output-record-p record)
                 (push (list (eikonal.clim:text-displayed-output-record-string record)
                             (multiple-value-list
                              (eikonal.clim:bounding-rectangle* record)))
                       out))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (map nil #'walk
           (eikonal.clim:output-record-children
            (eikonal.clim:stream-output-history *pane*))))
    (nreverse out)))

(let* ((records (text-records))
       (joined (format nil "~{~a~}" (mapcar #'first records)))
       (dot (find-if (lambda (record) (search "●" (first record))) records))
       (label (find-if (lambda (record) (search "处理失败" (first record))) records)))
  (check "出错行前面画了红点（输出历史里有 `●`）" (and dot label) (format nil "~s" (and dot (first dot))))
  (check "红点与「处理失败：」都在同一行附近"
         (and dot label
              (<= (abs (- (second (second dot)) (second (second label)))) 30))
         (format nil "dot y=~a label y=~a"
                 (and dot (round (second (second dot))))
                 (and label (round (second (second label)))))))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
       (array (and image (climi::pattern-array image)))
       (records (text-records))
       (label (find-if (lambda (record) (search "处理失败" (first record))) records))
       (rect (and label (second label)))
       (red 0))
  (when (and array rect)
    (loop for y from (second rect) below (fourth rect)
          do (loop for x from (first rect) below (third rect)
                   do (let ((pixel (aref array y x)))
                        (let ((r (ldb (byte 8 16) pixel))
                              (g (ldb (byte 8 8) pixel))
                              (b (ldb (byte 8 0) pixel)))
                          (when (and (> r 150) (< g 100) (< b 100))
                            (incf red)))))))
  (check "处理失败行真有红色墨（红点 + 红字）" (> red 50)
         (format nil "~a 个红色像素" red))
  (let ((joined (format nil "~{~a~}" (mapcar #'first (text-records)))))
    (check "打断说明照 dsh 写「已停止：」"
           (search "已停止" joined)
           (format nil "~s" (subseq joined 0 (min 100 (length joined)))))))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%" (and image (write-ppm image *out*))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
