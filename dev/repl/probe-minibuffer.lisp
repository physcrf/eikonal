;;; 底部「消息栏」（minibuffer）的垂直位置回归：真开一个离屏窗口，送一个会报
;;; cluffer 错的按键，量出那条消息落在哪、有没有被窗口下沿裁掉。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-minibuffer.lisp
;;;
;;; 用户 2026-10-19 报「最下面的消息栏，Attempt to access 这句话位置偏低」：实窗口里
;;; 那句话贴着窗口最下沿，下半截（g 的尾巴、逗号）被裁掉。
;;;
;;; 原因：26pt 那一档的行高是 39.648（见下），而 minibuffer 窗格的 COMPOSE-SPACE 认死
;;; `*STATUS-PANE-HEIGHT*` = 1.4×26 = 36 —— 比行高还矮。info 窗格没这个覆盖，被
;;; COMPOSE-SPACE 撑到 44，所以只有最底下那条被裁。现在两条都按 `*BOTTOM-BAR-HEIGHT*`
;;; （1.7×字号 = 44）算，窗口高度也按两条 44 减，消息整条落在窗口内。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-mini-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "minibuffer probe")

(loop repeat 80 until (and *eikonal* (eikonal.editor.base::frame-chat-input *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.clim.render:image-mirror-image mirror))))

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
              (write-byte (ldb (byte 8 0) pixel) out))))))
    path))

(defun pane-rect (pane)
  "PANE 在窗口坐标里的矩形 (x1 y1 x2 y2)。"
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (list (round x) (round y)
          (round (+ x (eikonal.clim:bounding-rectangle-width pane)))
          (round (+ y (eikonal.clim:bounding-rectangle-height pane))))))

(let* ((frame *eikonal*)
       (top (eikonal.clim:frame-top-level-sheet frame))
       (mini (eikonal.clim:find-pane-named frame 'eikonal.editor.base::minibuffer))
       (info (eikonal.clim:find-pane-named frame 'eikonal.editor.base::status))
       (rack (eikonal.editor.base::frame-chat-rack frame))
       (top-rect (pane-rect top))
       (info-rect (pane-rect info))
       (mini-rect (pane-rect mini))
       (rack-rect (pane-rect rack))
       (line-height (eikonal.clim:stream-line-height mini))
       (mini-height (- (fourth mini-rect) (second mini-rect))))
  (format t "~&@@@ top sheet    ~s~%" top-rect)
  (format t "~&@@@ chat rack    ~s~%" rack-rect)
  (format t "~&@@@ info pane    ~s~%" info-rect)
  (format t "~&@@@ minibuffer   ~s~%" mini-rect)
  (format t "~&@@@ 行高 ~,2f，minibuffer 高 ~d，窗口高 ~d~%"
          line-height mini-height (fourth top-rect))
  (check "minibuffer 窗格容得下一整行（高度 >= 行高）"
         (>= mini-height line-height)
         (format nil "高 ~d vs 行高 ~,2f" mini-height line-height))
  (check "minibuffer 底边不越过窗口底边"
         (= (fourth mini-rect) (fourth top-rect))
         (format nil "~s vs ~s" mini-rect top-rect))
  (check "info 行与 minibuffer 首尾相接（不留缝、不重叠）"
         (= (fourth info-rect) (second mini-rect))
         (format nil "~s / ~s" info-rect mini-rect))
  (check "聊天面板底边不压到 info 行"
         (<= (fourth rack-rect) (second info-rect))
         (format nil "~s / ~s" rack-rect info-rect))
  ;; 走真路径：往聊天输入框（开窗时它就是 PRESENT-WINDOW）送一个 C-b；光标在第 0 列
  ;; 时向后移一位会报 cluffer 的 "Attempt to access beyond the beginning of the
  ;; buffer"，命令循环的 HANDLER-CASE 把它写进 minibuffer —— 和用户看到的同一条。
  (let ((port (eikonal.clim:find-port))
        (pane (eikonal.editor.base::frame-chat-input frame)))
    (eikonal.clim:distribute-event
     port
     (make-instance 'eikonal.clim:key-press-event
                    :sheet pane :x 0 :y 0
                    :modifier-state eikonal.clim:+control-key+
                    :key-name :b :key-character #\b)))
  (loop repeat 40
        until (eikonal.esclados.minibuffer::message mini)
        do (sleep 0.05))
  (check "C-b 报的 cluffer 错误进了 minibuffer"
         (not (null (eikonal.esclados.minibuffer::message mini))))
  (sleep 0.5)
  (let* ((image (mirror-image frame))
         (array (climi::pattern-array image))
         (width (climi::pattern-width image))
         (height (climi::pattern-height image))
         (ink-rows '()))
    (loop for y from (second mini-rect) below height
          when (loop for x below width
                     thereis (< (ldb (byte 8 16) (aref array y x)) 140))
            do (push y ink-rows))
    (setf ink-rows (nreverse ink-rows))
    (format t "~&@@@ 消息文字墨迹 y=~a..~a（窗口高 ~d）~%"
            (first ink-rows) (car (last ink-rows)) height)
    (check "消息整条落在窗口内（最底下一行没有墨迹）"
           (and ink-rows (< (car (last ink-rows)) (1- height)))
           (format nil "最后墨迹行 ~a / 窗口 ~d，下方余量 ~a"
                   (car (last ink-rows)) height
                   (and ink-rows (- height 1 (car (last ink-rows))))))
    (write-ppm image "/tmp/eikonal-mini-probe.ppm"))
  (format t "~&@@@ 抓图 -> /tmp/eikonal-mini-probe.ppm~%"))
(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
