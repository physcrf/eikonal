;;; 折叠行新样子的离屏探针（用户 2026-10-15 要的三点：图标放大、不画边框、去掉行尾箭头）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-fold-style.lisp
;;;
;;; 三件事都**在像素上**量，光看代码不算数：
;;;
;;;   1. **行首图标**：量行首那团墨迹的高与宽 —— 图标 2026-10-17 起是**画**的方框
;;;      （+CHAT-ICON-BOX+，见 chat-icons.lisp），不是字，所以「它有多大、画没画出来」只能
;;;      在镜像上量。
;;;   2. **不画边框**：框记录外接矩形最外那几条（padding 那圈）本该一笔墨都没有。画了边框
;;;      的话，那里就是上下两条横线加左右两条竖线。判据取**只属于 padding 的行 / 列**：
;;;      边框落在外接矩形边上，而正文缩进 6 / 4 像素，两者不重叠。
;;;   3. **右边没有箭头**：整行右端（面板右沿那一段）不该有墨。顺带证明记录不再撑到右沿 ——
;;;      原来那圈框是拿空格顶到右边的，箭头就停在最右。
;;;
;;; 输出是 @@@ 行（数字），两张 PPM 落在 /tmp 只作留底。判读在跑完之后的像素检查里。
;;;
;;; **镜像的 y 方向不假设**：SDL2 后端那张镜像图是正着放还是上下翻，探针不知道，所以每项
;;; 都按两种方向各算一遍印出来（`正向` / `翻转`），哪个方向量得出结构就用哪个。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-fold-style-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "fold style probe")
(wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 4)

(defparameter *frame* *eikonal*)

;;; ---------------------------------------------------------------------------
;;; 像素工具（与 dev/repl/eikonal-tools.lisp 那套同一个写法；这里自带一份，不依赖常驻 REPL）
;;; ---------------------------------------------------------------------------

(defun mirror-image (&optional frame)
  (let* ((frame (or frame *frame*))
         (mirror (and frame
                      (ignore-errors
                        (eikonal.clim:sheet-direct-mirror
                         (eikonal.clim:frame-top-level-sheet frame))))))
    (and mirror (eikonal.clim.render:image-mirror-image mirror))))

(defun write-ppm (image path)
  "把 IMAGE 写成 P6 PPM（写法与 eikonal-tools.lisp 那份一致）。"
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
    (list :path (namestring path) :width w :height h)))

(defun ink-at-p (array x y)
  "这一点算不算有墨：**不是白底**（任一通道 < 240）。

不用「三通道都 < 128」那种判据：折叠行的图标与正文是**灰的**（见 chat-message-ink /
chat-fold-item-ink），折叠框原来那圈边框也是同一支墨 —— 按旧判据整行都算「没墨」，第一版
探针于是把行带量成空的、还看不出边框在不在。"
  (let ((v (aref array y x)))
    (or (< (ldb (byte 8 16) v) 240)
        (< (ldb (byte 8 8) v) 240)
        (< (ldb (byte 8 0) v) 240))))

(defun ink-rows-in (array x1 y1 x2 y2)
  "闭区间 [X1 X2] × [Y1 Y2] 里有墨的最上 / 最下一行；没有墨给 NIL。"
  (let ((top nil) (bottom nil))
    (loop for y from y1 to y2
          do (loop for x from x1 to x2
                   when (ink-at-p array x y)
                     do (setf top (if top (min top y) y)
                              bottom (if bottom (max bottom y) y))))
    (and top (list top bottom))))

(defun ink-count (array x1 y1 x2 y2)
  "闭区间 [X1 X2] × [Y1 Y2] 里非白像素的个数；越界的坐标一律不算。"
  (let ((w (array-dimension array 1))
        (h (array-dimension array 0))
        (n 0))
    (loop for y from (max 0 y1) to (min (1- h) y2)
          do (loop for x from (max 0 x1) to (min (1- w) x2)
                   when (ink-at-p array x y) do (incf n)))
    n))

(defun icon-ink-metrics (array x0 y1 y2)
  "行带 [Y1 Y2] 里从列 X0 起**最左边那团墨**（行首图标）的 (起列 止列 高 宽)；找不到给 NIL。

找法：先找最左的暗像素列，再往右吃，遇到连续 4 个空列就当成图标与后面标题的分界。高与宽
只数这一团里的像素 —— 图标与标题中间的间隔、标题本身都不算进来。"
  (let* ((w (array-dimension array 1))
         (h (array-dimension array 0))
         (y1 (max 0 y1))
         (y2 (min (1- h) y2)))
    (labels ((col-ink (x)
               (loop for y from y1 to y2 thereis (ink-at-p array x y))))
      (let ((c0 (loop for x from (max 0 x0) below w when (col-ink x) return x)))
        (when c0
          (let ((c1 c0) (gap 0) (min-y nil) (max-y nil))
            (loop for x from c0 below w
                  do (if (col-ink x)
                         (setf c1 x gap 0)
                         (when (>= (incf gap) 4) (return))))
            (loop for y from y1 to y2
                  do (loop for x from c0 to c1
                           when (ink-at-p array x y)
                             do (setf min-y (if min-y (min min-y y) y)
                                      max-y (if max-y (max max-y y) y))))
            (when min-y
              (list c0 c1 min-y max-y
                    (1+ (- max-y min-y)) (1+ (- c1 c0))))))))))

;;; ---------------------------------------------------------------------------
;;; 诊断：墨都在哪几行（先认镜像的 y 方向，再谈量得对不对）
;;; ---------------------------------------------------------------------------

(defun ink-row-ranges (array)
  "整张图里有墨的行段（(起 止) 列表，图像行号）。表长了只留前 40 段。"
  (let* ((h (array-dimension array 0))
         (w (array-dimension array 1))
         (ranges '())
         (start nil))
    (dotimes (y h)
      (let ((ink (loop for x from 0 below w thereis (ink-at-p array x y))))
        (cond (ink (unless start (setf start y)))
              (start (push (list start (1- y)) ranges)
                     (setf start nil)))))
    (when start (push (list start (1- h)) ranges))
    (let ((ranges (nreverse ranges)))
      (if (> (length ranges) 40) (subseq ranges 0 40) ranges))))

(defun print-band-detail (array label r1 r2)
  "把行带 [R1 R2] 里每一行的墨迹印出来（行号 个数 起列..止列），认方向用。"
  (let ((h (array-dimension array 0))
        (w (array-dimension array 1)))
    (format t "~&@@@ [~a] 行带 ~d..~d 的逐行墨迹：~%" label r1 r2)
    (loop for y from (max 0 r1) to (min (1- h) r2)
          for xs = (loop for x from 0 below w when (ink-at-p array x y) collect x)
          when xs
            do (format t "~&@@@    y=~d n=~d x=~d..~d~%"
                       y (length xs) (first xs) (car (last xs))))))

;;; ---------------------------------------------------------------------------
;;; 拿框记录：折叠区间那条 y 上、类名带 BORDER 的记录（与 probe-fold-margin.lisp 同一套）
;;; ---------------------------------------------------------------------------

(defun record-children (record)
  (let ((children (ignore-errors (eikonal.clim:output-record-children record))))
    (cond ((vectorp children) (coerce children 'list))
          ((listp children) children)
          (t nil))))

(defun record-tree (record)
  (cons record (loop for child in (record-children record) append (record-tree child))))

(defun fold-boxes (transcript)
  "折叠区间那条 y 上、类名带 BORDER 的记录，给一份 (x1 y1 x2 y2)。"
  (let* ((region (first (eikonal.editor.base::chat-transcript-folded-regions transcript)))
         (y (and region (/ (+ (second region) (third region)) 2))))
    (when y
      (let ((hits nil))
        (dolist (record (record-tree (eikonal.clim:stream-output-history transcript)))
          (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* record)
            (when (and (<= y1 y) (<= y y2)
                       (search "BORDER" (symbol-name (class-name (class-of record)))))
              (push (list x1 y1 x2 y2) hits))))
        hits))))

;;; ---------------------------------------------------------------------------
;;; 摆一段内容，然后把三件事量出来
;;; ---------------------------------------------------------------------------

(defun analyse-once (label)
  "重画一遍，量三件事并打印。"
  (let* ((frame *frame*)
         (transcript (eikonal.editor.base::frame-chat-transcript frame)))
    (eikonal.clim:execute-frame-command frame '(eikonal.editor.base::com-chat-refresh))
    (sleep 1.2)
    (let* ((image (mirror-image frame))
           (array (and image (climi::pattern-array image)))
           (iw (and image (climi::pattern-width image)))
           (ih (and image (climi::pattern-height image)))
           (boxes (fold-boxes transcript)))
      (format t "~&@@@ ===== ~a =====~%" label)
      (unless image
        (format t "~&@@@ 没有镜像（离屏后端没给镜像图），量不了~%")
        (return-from analyse-once nil))
      (format t "~&@@@ 镜像 ~ax~a~%" iw ih)
      (format t "~&@@@ 整图有墨的行段（图像行号）：~s~%" (ink-row-ranges array))
      (format t "~&@@@ 折叠区间（流坐标）：~s~%"
              (eikonal.editor.base::chat-transcript-folded-regions transcript))
      (multiple-value-bind (nx ny)
          (eikonal.clim:transform-position
           (eikonal.clim:sheet-native-transformation transcript) 0 0)
        (let* ((pane-w (eikonal.clim:bounding-rectangle-width
                        (eikonal.clim:sheet-region transcript)))
               (pane-right (+ nx pane-w))
               (box (first boxes)))
          (format t "~&@@@ 面板原点=(~,1f ~,1f) 宽=~,1f 右沿=~,1f~%" nx ny pane-w pane-right)
          (if (null box)
              (format t "~&@@@ 没找到框记录（折叠区间=~s）~%"
                      (eikonal.editor.base::chat-transcript-folded-regions transcript))
              (destructuring-bind (bx1 by1 bx2 by2) box
                (let ((wx1 (+ nx bx1)) (wy1 (+ ny by1))
                      (wx2 (+ nx bx2)) (wy2 (+ ny by2)))
                  (format t "~&@@@ 框记录（流坐标）x=(~,1f ~,1f) y=(~,1f ~,1f)~%" bx1 bx2 by1 by2)
                  (format t "~&@@@ 框记录（窗口坐标）x=(~,1f ~,1f) y=(~,1f ~,1f) 离右沿剩=~,1f~%"
                          wx1 wx2 wy1 wy2 (- pane-right wx2))
                  ;; 两种 y 方向各量一遍：正向 row=wy、翻转 row=(ih-1-wy)。
                  (dolist (flip '(nil t))
                    (flet ((row (wy) (if flip (round (- ih 1 wy)) (round wy))))
                      (let* ((r1 (row wy1))
                             (r2 (row wy2))
                             (rt (min r1 r2))
                             (rb (max r1 r2))
                             (_ (print-band-detail array (if flip "翻转" "正向") rt rb))
                             ;; padding 那几条：边框若画着就落在这里。
                             (ring (+ (ink-count array (round wx1) rt
                                                  (round wx2) (+ rt 3))
                                      (ink-count array (round wx1) (- rb 3)
                                                  (round wx2) rb)
                                      (ink-count array (round wx1) rt
                                                  (+ (round wx1) 3) rb)
                                      (ink-count array (- (round wx2) 3) rt
                                                  (round wx2) rb)))
                             ;; 行右端：面板右沿往里 120 像素那一段（箭头原来停在这儿）。
                             (tail (ink-count array (round (- pane-right 120)) rt
                                               (round pane-right) rb))
                             (metrics (icon-ink-metrics array (round wx1) rt rb)))
                        (declare (ignore _))
                        (format t "~&@@@ [~a] 行带=(~d ~d) 边框那圈暗像素=~d 行右端~d像素内暗像素=~d~%"
                                (if flip "翻转" "正向") rt rb ring 120 tail)
                        (if metrics
                            (destructuring-bind (c0 c1 iy1 iy2 hh ww) metrics
                              (format t "~&@@@ [~a] 行首图标：列 ~d..~d 行 ~d..~d 高=~d 宽=~d~%"
                                      (if flip "翻转" "正向") c0 c1 iy1 iy2 hh ww)
                              ;; 图标与正文的纵向中线差：只是诊断，不在这里判失败。
                              (let ((text-rows
                                      (ink-rows-in array (+ c1 8) rt
                                                   (round wx2) rb)))
                                (when text-rows
                                  (format t "~&@@@ [~a] 图标中线 ~,1f，正文中线 ~,1f，差 ~,1f~%"
                                          (if flip "翻转" "正向")
                                          (/ (+ iy1 iy2) 2.0)
                                          (/ (+ (first text-rows) (second text-rows)) 2.0)
                                          (- (/ (+ iy1 iy2) 2.0)
                                             (/ (+ (first text-rows) (second text-rows)) 2.0))))))
                            (format t "~&@@@ [~a] 行首图标：没找到墨~%"
                                    (if flip "翻转" "正向"))))))))))))))

(let* ((frame *frame*)
       (session (eikonal.editor.base::frame-chat-session frame)))
  (unless session
    (setf session (eikonal.chat:make-chat-session)
          (eikonal.editor.base::frame-chat-session frame) session))
  (eikonal.chat:chat-append-message session :assistant "正式回答一")
  (eikonal.chat:chat-append-message
   session :assistant "这是一条会被折起来的思考正文，用来量行首那个图标有多大。" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "正式回答二")
  (eikonal.clim:execute-frame-command frame '(eikonal.editor.base::com-chat-refresh))
  (sleep 1.5)
  (analyse-once "带图标的那条折叠行")
  (let ((image (mirror-image frame)))
    (when image (format t "~&@@@ PPM(带图标) -> ~s~%"
                        (write-ppm image "/tmp/eikonal-fold-icon.ppm"))))
  ;; 再摆**另一种形状**：两条相邻的思考并成一个串（那行没有图标，走 CHAT-DRAW-FOLDED 的
  ;; CONS 分支，实际用得最多的就是它）。两种形状都量一遍，免得只验了带图标那一种。
  ;; 取的是**最后一个**折叠区间（*CHAT-FOLDED-REGIONS* 是 PUSH 出来的，第一个就是最后画的
  ;; 那条，见 CHAT-DRAW-FOLDED）。
  (eikonal.chat:chat-append-message
   session :assistant "再补两条相邻的思考，让它们并成一个串。" :kind :reasoning)
  (eikonal.chat:chat-append-message
   session :assistant "第二条思考：并成串之后那一行只有总账，没有图标。" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "正式回答三")
  (eikonal.clim:execute-frame-command frame '(eikonal.editor.base::com-chat-refresh))
  (sleep 1.5)
  (analyse-once "并成串的总账行（没有图标）")
  (let ((image (mirror-image frame)))
    (when image (format t "~&@@@ PPM(并串) -> ~s~%"
                        (write-ppm image "/tmp/eikonal-fold-group.ppm")))))
(format t "~&@@@ PROBE-DONE~%")
(finish-output)
(uiop:quit 0)
