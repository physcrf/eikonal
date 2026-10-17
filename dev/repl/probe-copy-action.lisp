;;; 助手正式回答下面的「复制」小按钮：文字画出来、点击区间能找到整条正文。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-copy-action.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-copy-action-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.render" :silent t))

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
  (merge-pathnames "../snapshots/panel-copy-action.ppm" *load-truename*))

(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "copy action probe")
(loop repeat 80
      until (and *climacs* (eikonal.clim.base::frame-chat-transcript *climacs*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.clim.base::frame-chat-transcript *climacs*))
(let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (eikonal.chat:chat-append-message
   session :assistant "复制我这段回答。" :kind :text :final-p t))
(eikonal.clim.base::refresh-chat-transcript *climacs*)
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
       (action (find-if (lambda (record) (search "复制" (first record))) records)))
  (check "助手回答下面画了「复制」小按钮" (and action)
         (format nil "~s" (and action (first action))))
  (when action
    (destructuring-bind (x1 y1 x2 y2) (second action)
      (let ((text (eikonal.clim.base::chat-copy-region-at
                   *pane* (/ (+ x1 x2) 2) (/ (+ y1 y2) 2))))
        (check "点「复制」区间能拿到整条回答正文"
               (equal text "复制我这段回答。")
               (format nil "~s" text))))))

(ignore-errors (eikonal.clim.extensions:publish-selection *pane* :clipboard "copy-test" 'string))
(let ((clipboard (ignore-errors
                   (eikonal.clim.extensions:request-selection
                    *pane* :clipboard 'string :timeout 1))))
  (check "内部剪贴板往返（publish → request）"
         (equal clipboard "copy-test")
         (format nil "~s" clipboard)))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *climacs*)))
       (image (and mirror (eikonal.mcclim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%" (and image (write-ppm image *out*))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
