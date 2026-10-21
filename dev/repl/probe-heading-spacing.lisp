;;; Markdown 标题上下留白：Markdown 里没写空行时，标题也不要贴住上一段/下一段（照 dsh web 的 margin）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-heading-spacing.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-heading-spacing-probe/")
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
  (merge-pathnames "../snapshots/panel-heading.ppm" *load-truename*))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "heading spacing probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "# 大标题~%正文紧接大标题，没有空行。~%上一段正文。~%## 小标题~%下一段正文。")
   :kind :text :final-p t))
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

(defun find-record (needle records)
  (find-if (lambda (record) (search needle (first record))) records))

(let* ((records (text-records))
       (h1 (find-record "大标题" records))
       (after-h1 (find-record "正文紧接" records))
       (before-h2 (find-record "上一段正文" records))
       (h2 (find-record "小标题" records))
       (after-h2 (find-record "下一段正文" records))
       (gap-after-h1 (and h1 after-h1
                          (- (second (second after-h1)) (fourth (second h1)))))
       (gap-before-h2 (and before-h2 h2
                           (- (second (second h2)) (fourth (second before-h2)))))
       (gap-after-h2 (and h2 after-h2
                          (- (second (second after-h2)) (fourth (second h2))))))
  (check "H1 与紧随的正文之间留出了一档（没有贴住）"
         (and gap-after-h1 (>= gap-after-h1 20))
         (format nil "gap=~a" gap-after-h1))
  (check "H2 与上一段之间留出了一档"
         (and gap-before-h2 (>= gap-before-h2 20))
         (format nil "gap=~a" gap-before-h2))
  (check "H2 与下一段之间留出了一档"
         (and gap-after-h2 (>= gap-after-h2 20))
         (format nil "gap=~a" gap-after-h2)))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%" (and image (write-ppm image *out*))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
