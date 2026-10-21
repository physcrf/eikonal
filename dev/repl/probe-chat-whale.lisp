;;; 运行状态那只鲸鱼：真的会动，而且只动它自己那一小块。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-whale.lisp
;;;
;;; 2026-10-20 用户报「深度求索中左边的鲸鱼尾巴应该会动，和 dsh web 对齐」：dsh web 那边
;;; 是一个 28×28、60 帧、20 fps 的 APNG 蒙版（见 CHAT-WHALE-FRAMES.LISP 的出处注释），
;;; 面板这边原来只画了它的静态回退，一动不动。现在那口钟每 50 ms 排一条
;;; COM-CHAT-ANIMATE-WHALE，删掉上一帧的鲸鱼输出记录、画下一帧，只 REPAINT-SHEET 那块
;;; 26 见方的小矩形（见 ANIMATE-CHAT-STATUS-WHALE）。
;;;
;;; 这一份验的是**只有真窗口能证明**的那一半：
;;;   1. 跑回合时鲸鱼真的挂在历史的输出记录上，而且隔几拍就换一条；
;;;   2. 前后两张抓图，图标方框里的墨真的不一样（在动，不是贴一张图）；
;;;   3. 墨量没有成倍（旧帧被删干净了，没有残影）；
;;;   4. 图标没漂（动画不带着方框走）；
;;;   5. 状态行那行字还在（动画只碰图标那块，不把正文吃掉）；
;;;   6. 整块（鲸鱼 + 字）对齐到对话区正文的左沿（+CHAT-TRANSCRIPT-SIDE-MARGIN+），
;;;      字与鲸鱼之间留 +CHAT-STATUS-ICON-GAP+（用户 2026-10-20 要「稍微右移一点」
;;;      「鲸鱼也一起」「多移动一点」）；
;;;   7. 回合收尾后记录清掉、那块方框里不再有鲸鱼的蓝墨。
;;;
;;; 帧数据本身（每帧有墨、静止帧与静态 SVG 重合、60 帧里有 40 多种形状）在
;;; dev/audits/check-chat-icons.lisp，不需要开窗。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
;; 探针会真登记会话；指到临时目录，别碰用户真实的 ~/.eikonal.d/。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-whale-probe/")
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
 :name "chat whale probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-status *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *pane* (eikonal.editor.base::frame-chat-status *eikonal*))
(defparameter *session* (eikonal.editor.base::frame-chat-session *eikonal*))
(defparameter *box* eikonal.editor.base::+chat-icon-box+)

(defun mirror-array ()
  (let* ((mirror (eikonal.clim:sheet-direct-mirror
                  (eikonal.clim:frame-top-level-sheet *eikonal*)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (and image (climi::pattern-array image))))

(defun pane-origin (pane)
  "PANE 左上角在窗口里的像素坐标（离屏窗口的镜像与它同一套坐标）。"
  (multiple-value-bind (nx ny)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (values (round nx) (round ny))))

(defun whale-origin ()
  "这一帧鲸鱼方框的左上角（窗口坐标）；没有记录时 NIL。"
  (let ((record (eikonal.editor.base::chat-status-whale-record *pane*)))
    (when record
      (multiple-value-bind (px py) (pane-origin *pane*)
        (values (+ px (eikonal.editor.base::chat-status-whale-icon-x record))
                (+ py (eikonal.editor.base::chat-status-whale-icon-y record)))))))

(defun ink (x0 y0 w h)
  "窗口镜像上 [X0, X0+W) × [Y0, Y0+H) 的墨点表 ((X . Y) …)。"
  (let ((arr (mirror-array))
        (pixels '()))
    (when arr
      (loop for y from y0 below (+ y0 h)
            do (loop for x from x0 below (+ x0 w)
                     do (let ((v (aref arr y x)))
                          ;; 蓝墨的红绿是 0，白底是 255；只看红绿就够了。
                          (when (and (< (ldb (byte 8 16) v) 128)
                                     (< (ldb (byte 8 8) v) 128))
                            (push (cons x y) pixels))))))
    pixels))

(defun box-ink (x y) (ink x y *box* *box*))

(defun blue-pixels (x0 y0 w h)
  "窗口镜像上一块区域里**蓝墨**的个数（鲸鱼是蓝的，状态行 idle 时的正文是黑/灰）。

收尾那一拍之后鲸鱼记录没了，可那行字会从图标的位置重新排（idle 的提示就从左边起），
所以不能拿「方框里一个墨点都没有」当判据 —— 蓝墨才只可能来自鲸鱼。"
  (let ((arr (mirror-array))
        (count 0))
    (when arr
      (loop for y from y0 below (+ y0 h)
            do (loop for x from x0 below (+ x0 w)
                     do (let ((v (aref arr y x)))
                          (when (and (< (ldb (byte 8 16) v) 128)   ; r
                                     (< (ldb (byte 8 8) v) 128)    ; g
                                     (> (ldb (byte 8 0) v) 200))   ; b
                            (incf count))))))
    count))

(defun run-turn ()
  "把会话摆成「回合跑着、刚开一秒」的样子，刷一次状态行。"
  (setf (eikonal.chat:chat-session-state *session*) :running
        (eikonal.chat::chat-session-turn-started-at *session*)
        (- (get-internal-real-time) internal-time-units-per-second)
        (eikonal.chat:chat-session-interrupt-requested-p *session*) nil)
  (eikonal.editor.base::refresh-chat-status *eikonal*)
  (sleep 0.3))

(run-turn)
(let ((record (eikonal.editor.base::chat-status-whale-record *pane*)))
  (multiple-value-bind (x0 y0) (whale-origin)
    (let ((first (and x0 y0 (box-ink x0 y0))))
      (check "跑回合时鲸鱼挂在输出记录上" (not (null record)))
      (check "图标方框里有墨" (> (length first) 60) (length first))
      ;; 2026-10-20「多移动一点」之后：整块状态对齐到对话区正文的左沿
      ;; （+CHAT-TRANSCRIPT-SIDE-MARGIN+），不再按固定像素缩进 —— 见显示函数的 RUN-INDENT。
      (let* ((page (ignore-errors
                    (eikonal.clim.extensions:stream-line-width *pane*)))
             (right (ignore-errors (eikonal.clim:stream-text-margin *pane*)))
             (left (and page right (- right page)))
             (margin eikonal.editor.base::+chat-transcript-side-margin+))
        (check "鲸鱼整块对齐到对话区正文的左沿"
               (and record left
                    (= (eikonal.editor.base::chat-status-whale-icon-x record)
                       (max left margin)))
               (and record
                    (list :icon-x (eikonal.editor.base::chat-status-whale-icon-x record)
                          :page-left left :margin margin))))
      ;; 让那口钟真跑起来：它会每 50 ms 排一条 COM-CHAT-ANIMATE-WHALE。
      ;; 连抓 12 拍（约 1.2 秒，超过静止段的 0.7 秒），取与第一帧差得最多的一张：
      ;; 只抓两次可能正好都落在静止段上，那会冤枉动画。
      (eikonal.editor.base::start-chat-clock *eikonal* *session*)
      (let ((max-diff 0)
            (max-ink 0))
        (loop repeat 12
              do (sleep 0.1)
                 (multiple-value-bind (x1 y1) (whale-origin)
                   (let ((pixels (and x1 y1 (box-ink x1 y1))))
                     (when pixels
                       (setf max-diff
                             (max max-diff
                                  (length (set-difference first pixels
                                                          :test #'equal))))
                       (setf max-ink (max max-ink (length pixels)))))))
        (check "隔几拍后换了一条记录（动画那一拍真在跑）"
               (let ((now (eikonal.editor.base::chat-status-whale-record *pane*)))
                 (and now (not (eq record now)))))
        (check "前后两帧的墨不一样（真的在动）"
               (>= max-diff 3)
               max-diff)
        (check "墨量没有成倍（旧帧删干净了）"
               (< max-ink 250)
               max-ink))
      (multiple-value-bind (x1 y1) (whale-origin)
        (check "图标没漂（方框位置没变）"
               (and (= x0 x1) (= y0 y1))
               (list x0 y0 x1 y1)))
      ;; 状态行那行字还在：图标右边、整行高的范围里应该有墨。
      (multiple-value-bind (px py) (pane-origin *pane*)
        (let* ((row-left (+ x0 *box*))   ; 图标方框的右边（不是页区左沿：图标还缩进 5）
               (row-width (max 1 (- (+ px (eikonal.clim:bounding-rectangle-width *pane*))
                                    row-left)))
               (row-height (eikonal.clim:bounding-rectangle-height *pane*))
               (text-ink (ink row-left py row-width row-height))
               (whale-right (if first (reduce #'max (mapcar #'car first)) 0))
               (text-left (if text-ink (reduce #'min (mapcar #'car text-ink)) 0)))
          (check "状态行的字还在" (> (length text-ink) 20) (length text-ink))
          ;; 用户 2026-10-20 要「深度求索中几个字稍微右移一点」：字不能贴着鲸鱼尾巴。
          (check "字和鲸鱼之间留出了空当"
                 (>= (- text-left whale-right)
                     (1- eikonal.editor.base::+chat-status-icon-gap+))
                 (list :whale-right whale-right :text-left text-left
                       :gap (- text-left whale-right))))))))

;; 回合收尾：那口钟补最后一拍后停，鲸鱼该消失。
(multiple-value-bind (x y) (whale-origin)
  (setf (eikonal.chat:chat-session-state *session*) :idle)
  (sleep 0.5)
  (eikonal.editor.base::refresh-chat-status *eikonal*)
  (sleep 0.4)
  (check "收尾后记录清掉了"
         (null (eikonal.editor.base::chat-status-whale-record *pane*)))
  (let ((leftover (and x y (blue-pixels x y *box* *box*))))
    (check "收尾后图标那块没有鲸鱼的蓝墨"
           (and (not (null leftover)) (zerop leftover))
           leftover)))

(format t "~&@@@ ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(finish-output)
