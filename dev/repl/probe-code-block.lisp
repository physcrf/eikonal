;;; 围栏代码块：助手回答里相邻的 :CODE 行画成一整张浅灰卡片（照 dsh web 的 code block）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-code-block.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-code-block-probe/")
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
 :name "code block probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (eikonal.chat:chat-append-message session :user "帮我看一下这段代码。")
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "先看这段：~%~%```lisp~%(defun foo (x)~%  (+ x 1))~%```~%~%改好了。")
   :kind :text :final-p t))
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1.5)

(defun records ()
  (let ((out '()))
    (labels ((walk (record)
               (push record out)
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (map nil #'walk
           (eikonal.clim:output-record-children
            (eikonal.clim:stream-output-history *pane*))))
    (nreverse out)))

(defun bbox (record)
  (multiple-value-list (eikonal.clim:bounding-rectangle* record)))

(let* ((all (records))
       (cards (remove-if-not
               (lambda (record)
                 (and (not (eikonal.clim:text-displayed-output-record-p record))
                      (destructuring-bind (x1 y1 x2 y2) (bbox record)
                        (and (>= (- x2 x1) 300)
                             (>= (- y2 y1) 50)))))
               all))
       (code (find-if (lambda (record)
                        (and (eikonal.clim:text-displayed-output-record-p record)
                             (search "(defun foo" (eikonal.clim:text-displayed-output-record-string record))))
                      all))
       (card (find-if (lambda (record)
                        (destructuring-bind (x1 y1 x2 y2) (bbox record)
                          (declare (ignore x1 x2))
                          (and code (<= y1 (second (bbox code)) y2))))
                      cards))
       (after (find-if (lambda (record)
                         (and (eikonal.clim:text-displayed-output-record-p record)
                              (search "改好了" (eikonal.clim:text-displayed-output-record-string record))))
                       all)))
  (check "代码块画成了一条非文本的输出记录（浅灰卡片）"
         (and card (>= (fourth (bbox card)) (+ (second (bbox card)) 50)))
         (format nil "卡片 ~s；全部候选 ~s" (and card (bbox card))
                 (mapcar #'bbox cards)))
  (check "代码行是卡片里的文本记录"
         (and code card
              (destructuring-bind (cx1 cy1 cx2 cy2) (bbox card)
                (destructuring-bind (tx1 ty1 tx2 ty2) (bbox code)
                  (declare (ignore cx2 tx2))
                  (and (>= tx1 cx1) (>= ty1 cy1) (<= ty2 cy2)))))
         (format nil "代码 ~s，卡片 ~s" (and code (bbox code)) (and card (bbox card))))
  (check "卡片下面还有后续正文（卡片没有把光标吃掉）"
         (and after card (> (second (bbox after)) (fourth (bbox card))))
         (format nil "后续 ~s" (and after (bbox after))))
  (when card
    (let* ((mirror (eikonal.clim:sheet-direct-mirror
                    (eikonal.clim:frame-top-level-sheet *eikonal*)))
           (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
           (array (and image (climi::pattern-array image)))
           (x (round (- (third (bbox card)) 6)))
           (y (round (+ (second (bbox card)) 6)))
           (pixel (and array (aref array y x))))
      (check "卡片内部真是浅灰底（不是白底）"
             (and pixel
                  (< (ldb (byte 8 16) pixel) 250)
                  (> (ldb (byte 8 16) pixel) 220)
                  (= (ldb (byte 8 16) pixel) (ldb (byte 8 8) pixel))
                  (= (ldb (byte 8 8) pixel) (ldb (byte 8 0) pixel)))
             (format nil "像素 ~s @ (~a,~a)" pixel x y)))))

(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
  (format t "~&@@@ 抓图 -> ~a~%"
          (and image (write-ppm image
                                "/home/crf/.quicklisp/local-projects/eikonal/dev/snapshots/panel-code-block.ppm"))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
