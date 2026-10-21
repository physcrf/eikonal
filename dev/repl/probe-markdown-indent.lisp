;;; Markdown 列表 / 引用的悬挂缩进：长条目续行要和第一行文字对齐，不能回到页区左沿。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-markdown-indent.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-markdown-indent-probe/")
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
  (merge-pathnames "../snapshots/panel-markdown-indent.ppm" *load-truename*))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "markdown indent probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  ;; 一条长到必须折行的列表项 + 一条短项 + 一条长引用。
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "- ~a~%- 短项~%~%> ~a"
           (make-string 180 :initial-element #\中)
           (make-string 120 :initial-element #\引))
   :kind :text :final-p t))
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1.5)

;; 先留一张图，断言失败也能看。
(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%"
          (and image (write-ppm image *out*))))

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

(defun bar-records ()
  "非文本、窄而高的输出记录：引用左边那条竖线。"
  (let ((out '()))
    (labels ((walk (record)
               (unless (eikonal.clim:text-displayed-output-record-p record)
                 (multiple-value-bind (x1 y1 x2 y2)
                     (eikonal.clim:bounding-rectangle* record)
                   (when (and (<= (- x2 x1) 10) (> (- y2 y1) 30))
                     (push (list x1 y1 x2 y2) out))))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (map nil #'walk
           (eikonal.clim:output-record-children
            (eikonal.clim:stream-output-history *pane*))))
    (nreverse out)))

(let* ((records (text-records))
       (bullet-marker (find-if (lambda (record) (string= "• " (first record)))
                               records))
       (bullet-body (find-if (lambda (record)
                               (and (search "中" (first record))
                                    (> (length (first record)) 50)))
                             records))
       (quote-bar (first (bar-records)))
       (quote-body (find-if (lambda (record)
                              (and (search "引" (first record))
                                   (> (length (first record)) 50)))
                            records)))
  (check "列表项画了行首 `•`"
         (not (null bullet-marker))
         (format nil "~s" (and bullet-marker (first bullet-marker))))
  (check "长列表项真的折成了多行（正文记录高度 > 1 行）"
         (and bullet-body
              (> (- (fourth (second bullet-body)) (second (second bullet-body))) 60))
         (format nil "正文 ~s" (and bullet-body (mapcar #'round (second bullet-body)))))
  (check "列表续行与第一行文字对齐（正文最左 x 在行首标记右边）"
         (and bullet-marker bullet-body
              (> (first (second bullet-body))
                 (+ (first (second bullet-marker)) 10)))
         (format nil "标记 x=~a；正文 x=~a"
                 (and bullet-marker (round (first (second bullet-marker))))
                 (and bullet-body (round (first (second bullet-body))))))
  (check "长引用也折成多行"
         (and quote-body
              (> (- (fourth (second quote-body)) (second (second quote-body))) 60))
         (format nil "引用 ~s" (and quote-body (mapcar #'round (second quote-body)))))
  (check "引用左边是一条连续竖线（一条窄高的非文本记录）"
         (not (null quote-bar))
         (format nil "竖线 ~s" quote-bar))
  (check "引用正文在竖线右边（续行也保持缩进）"
         (and quote-bar quote-body
              (> (first (second quote-body)) (+ (first quote-bar) 10)))
         (format nil "竖线 x=~a；正文 x=~a"
                 (and quote-bar (round (first quote-bar)))
                 (and quote-body (round (first (second quote-body)))))))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%"
          (and image (write-ppm image *out*))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
