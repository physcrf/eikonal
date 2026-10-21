;;; 输入框卡片边框回归：空着、有字、发出去之后、再打字，四边都得在，而且只有一条；
;;; 四个圆角也得是实打实的 0.76 灰，不能被内圈白的抗锯齿洗掉。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-input-border.lisp
;;;
;;; 用户 2026-10-19 报「输入框在有文字的时候，挨着的边界消失；现在上面边界不见」，
;;; 又报「输入框的四个角没了」。根因有三个：边框原先画在输入窗格自己的重绘里，视图每改
;;; 一行就把那一行整行宽清掉（见 view/fundamental/view.lisp 的 REPLAY-OUTPUT-RECORD），
;;; 边框被一条条吃掉；后来画到 composer 上，但 1 像素描边在分数坐标上抗锯齿会摊成两行
;;; 半透明的灰；再后来改成两个填充圆角矩形（描边色 + 白），圆角处只剩一像素宽的灰，内圈
;;; 白的抗锯齿几乎把它洗成白，四个角就看不见了。现在边框是画在 composer 留白环上的**两个
;;; 填充圆角矩形**（描边色 + 白）加**四段按设备像素补的圆角弧**（见 chat.lisp 的
;;; CHAT-COMPOSER-RING-DEVICE-RECT 与 CHAT-DRAW-COMPOSER-CORNER-RING）。
;;;
;;; 这里真的开一个离屏窗口、合成按键：打完字 / 发出去 / 再打，逐张抓图数四条边的像素。
;;; 最后留一张 `dev/snapshots/input-border.ppm` 给人看（入库的是同名 `.png`）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-input-border/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "input border probe")

(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-input *eikonal*))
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

(defun border-gray-p (pixel)
  (let ((r (ldb (byte 8 16) pixel))
        (g (ldb (byte 8 8) pixel))
        (b (ldb (byte 8 0) pixel)))
    (and (<= 180 r 215) (<= (abs (- r g)) 2) (<= (abs (- g b)) 2))))

(defun row-border-pixels (array y x1 x2)
  (loop for x from x1 below x2
        count (border-gray-p (aref array y x))))

(defun col-border-pixels (array x y1 y2)
  (loop for y from y1 below y2
        count (border-gray-p (aref array y x))))

(defun composer-of (frame)
  "输入窗格 → viewport → scroller → composer（见 MAKE-CHAT-RACK 的挂法）。"
  (let* ((input (eikonal.editor.base::frame-chat-input frame))
         (viewport (eikonal.clim:sheet-parent input))
         (scroller (eikonal.clim:sheet-parent viewport)))
    (eikonal.clim:sheet-parent scroller)))

(defun corner-gray-count (array x1 y1 size)
  "左上角为 (X1, Y1) 的 SIZE×SIZE 方框里有多少个边框灰像素。"
  (loop for y from y1 below (+ y1 size)
        sum (loop for x from x1 below (+ x1 size)
                  count (border-gray-p (aref array y x)))))

(defun shot-and-check (frame label)
  "抓一帧，核四条边：各恰好一条、各有足够多的 0.76 灰像素；再核四个圆角都有实灰。"
  (let* ((image (mirror-image frame))
         (array (and image (climi::pattern-array image)))
         (rect (pane-rect (eikonal.editor.base::frame-chat-input frame)))
         (x1 (first rect)) (y1 (second rect))
         (x2 (third rect)) (y2 (fourth rect))
         (top-rows '()) (bottom-rows '()) (left-cols '()) (right-cols '()))
    (when array
      ;; 上沿：预期在输入可见区上方 1~4 行（现在固定是上边两行）。
      (loop for y from (- y1 4) below y1
            do (let ((n (row-border-pixels array y (- x1 2) (+ x2 2))))
                 (when (> n (* 3/4 (- x2 x1))) (push (cons y n) top-rows))))
      ;; 下沿：输入可见区下边的 0~3 行。
      (loop for y from y2 below (+ y2 4)
            do (let ((n (row-border-pixels array y (- x1 2) (+ x2 2))))
                 (when (> n (* 3/4 (- x2 x1))) (push (cons y n) bottom-rows))))
      ;; 左沿：输入可见区左边 1~3 列。
      (loop for x from (- x1 3) below x1
            do (let ((n (col-border-pixels array x (- y1 2) y2)))
                 (when (> n (* 2/3 (- y2 y1))) (push (cons x n) left-cols))))
      ;; 右沿：输入可见区右边 0~3 列。
      (loop for x from x2 below (+ x2 4)
            do (let ((n (col-border-pixels array x (- y1 2) y2)))
                 (when (> n (* 2/3 (- y2 y1))) (push (cons x n) right-cols))))
      ;; 四个圆角：各取外沿那个 RADIUS+2 见方的角，数边框灰像素。直边只伸进这个方框
      ;; 两三像素，所以「圆角被洗掉」时这里只剩两三个；弧画对了有一圈十来个。
      (let* ((composer (composer-of frame))
             (ring (and composer
                        (multiple-value-list
                         (eikonal.editor.base::chat-composer-ring-device-rect composer)))))
        (when (and ring (first ring))
          (destructuring-bind (outer-l outer-t outer-r outer-b &rest inner)
              ring
            (declare (ignore inner))
            ;; 卡片两条竖边要和**对话正文的页区**对齐：页区左沿 = 16，右沿 =
            ;; 面板宽 - 16 - 墨余量 8。用户 2026-10-19 要的「输入框的边界和面板文字的
            ;; 边界对齐」；这里每抓一帧都量一次（空着 / 有字 / 发出后 / 窄面板都算）。
            (let* ((transcript (eikonal.editor.base::frame-chat-transcript frame))
                   (t-rect (pane-rect transcript))
                   (tx (first t-rect))
                   (tw (- (third t-rect) (first t-rect)))
                   (page-left (+ tx eikonal.editor.base::+chat-transcript-side-margin+))
                   (page-right (- (+ tx tw)
                                  eikonal.editor.base::+chat-transcript-side-margin+
                                  eikonal.editor.base::+chat-transcript-right-ink-slack+)))
              (check (format nil "~a：卡片两条竖边与对话页区边界对齐" label)
                     (and (= outer-l page-left) (= outer-r page-right))
                     (format nil "卡片 ~a..~a，页区 ~a..~a"
                             outer-l outer-r page-left page-right)))
            (let* ((radius eikonal.editor.base::+chat-composer-radius+)
                   (size (+ radius 2))
                   (corners (list (list "左上" outer-l outer-t)
                                  (list "右上" (- outer-r size) outer-t)
                                  (list "左下" outer-l (- outer-b size))
                                  (list "右下" (- outer-r size) (- outer-b size)))))
              (dolist (corner corners)
                (destructuring-bind (name cx cy) corner
                  (let ((count (corner-gray-count array cx cy size)))
                    (check (format nil "~a：~a圆角是实灰" label name)
                           (>= count radius)
                           (format nil "~d×~d 方框里 ~d 个灰像素（半径 ~d）"
                                   size size count radius))))))))))
    (check (format nil "~a：上沿在、而且只有一条" label) (= 1 (length top-rows))
           (format nil "~s" top-rows))
    (check (format nil "~a：下沿在、而且只有一条" label) (= 1 (length bottom-rows))
           (format nil "~s" bottom-rows))
    (check (format nil "~a：左沿在、而且只有一条" label) (= 1 (length left-cols))
           (format nil "~s" left-cols))
    (check (format nil "~a：右沿在、而且只有一条" label) (= 1 (length right-cols))
           (format nil "~s" right-cols))
    image))

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *eikonal*)
                  :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(let* ((frame *eikonal*)
       (buffer (eikonal.editor.base::frame-chat-input-buffer frame)))
  (eikonal.editor.base::chat-input-focus frame)
  (sleep 0.5)
  (shot-and-check frame "空着")

  (dolist (c (coerce "hello world" 'list))
    (push-key c) (sleep 0.1))
  (sleep 0.8)
  (check "字真的进了输入框"
         (string= "hello world" (eikonal.base:buffer-text buffer))
         (format nil "~s" (eikonal.base:buffer-text buffer)))
  (shot-and-check frame "有字")

  (push-key #\Return)
  (sleep 1.5)
  (shot-and-check frame "发出去之后")

  (dolist (c (coerce "again" 'list))
    (push-key c) (sleep 0.1))
  (sleep 0.8)
  (shot-and-check frame "再次打字")

  ;; C-x e 把编辑区开出来：面板收窄到 560，输入框与卡片整体重排。边框按 viewport 的
  ;; 设备像素定位，重排后也得四条边都在、各一条（窄面板里最容易看出旧的残留线）。
  (push-key #\x eikonal.clim:+control-key+)
  (sleep 0.3)
  (push-key #\e)
  (sleep 1.5)
  (if (eikonal.editor.base::frame-editor-visible-p frame)
      (progn
        (shot-and-check frame "编辑区开着（窄面板）")
        (push-key #\x eikonal.clim:+control-key+)
        (sleep 0.3)
        (push-key #\e)
        (sleep 1.5)
        (check "C-x e 再把编辑区收起来"
               (not (eikonal.editor.base::frame-editor-visible-p frame)))
        (let ((image (shot-and-check frame "收尾")))
          (when image
            (write-ppm image
                       (merge-pathnames "../snapshots/input-border.ppm"
                                        *load-truename*)))))
      ;; C-x e 的合成键偶尔会被命令循环吃掉（见 probe-chat-panel 里的说明）：没开成
      ;; 就跳过窄面板那一段，别把边框探针变成按键探针。
      (format t "~&@@@ 跳过：C-x e 没有打开编辑区~%")))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
