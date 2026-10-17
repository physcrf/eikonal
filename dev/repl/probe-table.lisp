;;; Markdown 表格：表头加粗、竖线、表头横线，列内容按像素对齐。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-table.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-table-probe/")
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
  (merge-pathnames "../snapshots/panel-table.ppm" *load-truename*))

(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "table probe")
(loop repeat 80
      until (and *climacs* (eikonal.clim.base::frame-chat-transcript *climacs*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.clim.base::frame-chat-transcript *climacs*))
(let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "| 名称 | 数量 | 说明 |~%| :--- | ---: | :---: |~%| foo | 12 | 第一行 |~%| 中文 | 3 | 第二行 |")
   :kind :text :final-p t))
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

(defun seq (needle records)
  "RECORDS 里有没有含 NEEDLE 的文本记录（这里只要非空）。"
  (declare (ignore needle))
  (and records (plusp (length records))))

(let* ((records (text-records))
       (joined (format nil "~{~a~}" (mapcar #'first records)))
       (right (eikonal.clim.base::chat-page-right-edge *pane*))
       (max-x (reduce #'max records :key (lambda (record) (third (second record)))
                      :initial-value 0)))
  (check "表头文字画出来了"
         (search "名称" joined)
         (format nil "~s" (subseq joined 0 (min 80 (length joined)))))
  (check "表体文字画出来了（数字 + 中文）"
         (and (search "12" joined) (search "中文" joined)))
  (check "表头下面那条 `─` 横线画出来了"
         (search "──" joined)
         (format nil "~a 条文本记录" (length records)))
  (check "表格没探出页区右沿"
         (<= max-x right)
         (format nil "最右 x=~a / 页右沿 ~a" max-x right))
  (check "三列之间画了竖线 `│`"
         (seq "│" (remove-if-not (lambda (record) (search "│" (first record)))
                                records))))

(defun seq (needle records)
  (and records (plusp (length records))))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *climacs*)))
       (image (and mirror (eikonal.mcclim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%" (and image (write-ppm image *out*))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
