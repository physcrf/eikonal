;;; Markdown 表格：表头加粗、竖线、表头横线，列内容按像素对齐，单元格行内 run 保留。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-table.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-table-probe/")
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
  (merge-pathnames "../snapshots/panel-table.ppm" *load-truename*))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "table probe")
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
   (format nil "~a~%~a~%~a~%~a"
           "| 名称 | 数量 | 说明 |"
           "| :--- | ---: | :---: |"
           "| **foo** | 12 | `code` |"
           "| 中文 | 3 | [链接](https://example.com) |")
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

(defun record-for (needle records)
  (find-if (lambda (record) (search needle (first record))) records))

(defun bbox (record) (second record))

(let* ((records (text-records))
       (joined (format nil "~{~a~}" (mapcar #'first records)))
       (right (eikonal.editor.base::chat-page-right-edge *pane*))
       (max-x (reduce #'max records :key (lambda (record) (third (bbox record)))
                      :initial-value 0))
       (name (record-for "名称" records))
       (foo (record-for "foo" records))
       (zh (record-for "中文" records))
       (count-head (record-for "数量" records))
       (twelve (record-for "12" records))
       (three (record-for "3" records))
       (note-head (record-for "说明" records))
       (code (record-for "code" records))
       (link (record-for "链接" records)))
  (format t "~&@@@ TABLE ~s~%"
          (mapcar (lambda (record) (list (first record) (mapcar #'round (bbox record))))
                  records))
  (check "表头文字画出来了" (and name count-head note-head))
  (check "表体文字画出来了（粗体 / 行内代码 / 链接）"
         (and foo code link)
         (format nil "foo=~s code=~s link=~s"
                 (and foo t) (and code t) (and link t)))
  (check "表头下面那条 `─` 横线画出来了" (search "──" joined))
  (check "表格没探出页区右沿"
         (<= max-x right)
         (format nil "最右 x=~a / 页右沿 ~a" max-x right))
  (check "三列之间画了竖线 `│`"
         (plusp (length (remove-if-not (lambda (record) (search "│" (first record)))
                                       records))))
  (check "第一列左对齐：表头 / 粗体 / 中文 左沿一致"
         (and name foo zh
              (<= (abs (- (first (bbox name)) (first (bbox foo)))) 2)
              (<= (abs (- (first (bbox name)) (first (bbox zh)))) 2))
         (format nil "x1: ~a / ~a / ~a"
                 (and name (round (first (bbox name))))
                 (and foo (round (first (bbox foo))))
                 (and zh (round (first (bbox zh))))))
  (check "第二列右对齐：表头 / 12 / 3 右沿一致"
         (and count-head twelve three
              (<= (abs (- (third (bbox count-head)) (third (bbox twelve)))) 2)
              (<= (abs (- (third (bbox count-head)) (third (bbox three)))) 2))
         (format nil "x2: ~a / ~a / ~a"
                 (and count-head (round (third (bbox count-head))))
                 (and twelve (round (third (bbox twelve))))
                 (and three (round (third (bbox three))))))
  (check "第三列居中：表头 / code / 链接 中心一致"
         (and note-head code link
              (<= (abs (- (/ (+ (first (bbox note-head)) (third (bbox note-head))) 2)
                          (/ (+ (first (bbox code)) (third (bbox code))) 2)))
                  2)
              (<= (abs (- (/ (+ (first (bbox note-head)) (third (bbox note-head))) 2)
                          (/ (+ (first (bbox link)) (third (bbox link))) 2)))
                  2))
         (format nil "中心: ~a / ~a / ~a"
                 (and note-head (round (/ (+ (first (bbox note-head))
                                             (third (bbox note-head))) 2)))
                 (and code (round (/ (+ (first (bbox code)) (third (bbox code))) 2)))
                 (and link (round (/ (+ (first (bbox link)) (third (bbox link))) 2)))))
  ;; 表头那一行应该铺一层浅灰底（0.965 灰 ≈ 246）。
  (let* ((mirror (eikonal.clim:sheet-direct-mirror
                  (eikonal.clim:frame-top-level-sheet *eikonal*)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (climi::pattern-array image)))
         (header-rect (and note-head (bbox note-head)))
         (gray 0))
    (when (and array header-rect)
      (loop for y from (second header-rect) below (fourth header-rect)
            do (loop for x from (first header-rect)
                     below (+ (third (bbox note-head)) 24)
                     do (let ((pixel (aref array y x)))
                          (let ((r (ldb (byte 8 16) pixel))
                                (g (ldb (byte 8 8) pixel))
                                (b (ldb (byte 8 0) pixel)))
                            (when (and (<= 240 r 252)
                                       (<= (abs (- r g)) 2)
                                       (<= (abs (- g b)) 2))
                              (incf gray)))))))
    (check "表头铺了浅灰底"
           (> gray 100)
           (format nil "~a 个浅灰像素" gray))))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%" (and image (write-ppm image *out*))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
