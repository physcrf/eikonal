;;; 面板的「一张标准像」+ 上下留白回归：真开一个离屏窗口，塞一段短对话，抓图并量边距。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-panel-look.lisp
;;;
;;; 为什么要有它：面板的左右边距有探针钉着（probe-chat-panel 第 14 节），上下沿用 CLIM
;;; 默认的 5 像素，于是**第一条消息贴着窗格顶边** —— 你自己那条带浅蓝框的，框的上边会被
;;; 裁掉。dsh web 的滚动区是 `padding:16px ...`（见它 ChatView 的 `.EvIC1a_scroll`），
;;; 上下也各留一档。这里把「上边距 16、下边距 16、第一项不被裁」三件事钉住，并留一张
;;; `dev/snapshots/panel-look.png` 给人看。
;;;
;;; 图是**默认状态**：一条你的消息（靠右、蓝框、时间）、一段过程（收成计数总账）、一句
;;; 中间叙述、一句正式回答。不展开、不滚动。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-panel-look/")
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

(defun pane-rect (pane)
  "PANE 在窗口坐标里的矩形 (x1 y1 x2 y2)。"
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (list (round x) (round y)
          (round (+ x (eikonal.clim:bounding-rectangle-width pane)))
          (round (+ y (eikonal.clim:bounding-rectangle-height pane))))))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "panel look probe")
(loop repeat 80
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(defparameter *transcript* (eikonal.editor.base::frame-chat-transcript *eikonal*))

;;; ---------------------------------------------------------------------------
;;; 造一段**默认状态**的短对话（会话不登记、不落盘）
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.editor.base::frame-chat-session *eikonal*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (flet ((add (role text &rest args)
           (apply #'eikonal.chat:chat-append-message session role text args))
         (add-tool (text kind tool)
           (eikonal.chat:chat-append
            session (eikonal.chat:make-chat-message :assistant text
                                                   :kind kind :tool-name tool))))
    (add :user "帮我看一下这个文件，顺手把标题改一下。")
    (add :assistant "我先看看文件内容。" :kind :reasoning)
    (add-tool "read /home/crf/project/notes.txt" :tool-call "read")
    (add-tool (format nil "标题：项目笔记~%正文……") :tool-result "read")
    (add :assistant "文件不大，我直接读完了，下面把标题改成新的。" :kind :text :final-p nil)
    (add-tool "edit /home/crf/project/notes.txt" :tool-call "edit")
    (add-tool "已更新 notes.txt。" :tool-result "edit")
    (add :assistant "已经改好了。**标题**现在是「项目笔记（新版）」，正文没有动。"
         :kind :text :final-p t)))
(eikonal.editor.base::refresh-chat-transcript *eikonal*)
(sleep 1.5)

;;; ---------------------------------------------------------------------------
;;; 边距：页区上/下各 16；第一项不被裁
;;; ---------------------------------------------------------------------------

(defun pane-rect (pane)
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (list (round x) (round y)
          (round (+ x (eikonal.clim:bounding-rectangle-width pane)))
          (round (+ y (eikonal.clim:bounding-rectangle-height pane))))))

(let* ((pane *transcript*)
       (margins (eikonal.clim.extensions:stream-text-margins pane))
       (page (eikonal.clim.extensions:stream-page-region pane))
       (pane-height (eikonal.clim:bounding-rectangle-height pane)))
  (check "页区上边距是 16（照 dsh web 滚动区那一圈）"
         (equal (getf margins :top) '(:absolute 16))
         (format nil "~s" (getf margins :top)))
  (check "页区下边距也是 16（最后一项下面不贴边）"
         (equal (getf margins :bottom) '(:relative 16))
         (format nil "~s" (getf margins :bottom)))
  (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* page)
    (check "页区真的从 y=16 开始、到窗格底边往上 16 结束"
           (and (= (round y1) 16)
                (= (round (- pane-height y2)) 16))
           (format nil "页区 (~a ~a ~a ~a)，窗格高 ~a"
                   (round x1) (round y1) (round x2) (round y2) pane-height))
    ;; 记录的外接矩形在**流坐标**里，与页区同一坐标系。
    (let ((records '())
          (boxes '()))
      (labels ((walk (record)
                 (let ((box (multiple-value-list
                             (eikonal.clim:bounding-rectangle* record))))
                   (if (eikonal.clim:text-displayed-output-record-p record)
                       (push box records)
                       ;; 你自己那条的浅蓝框是一条非文本的序列记录（正文仍是顶层文本
                       ;; 记录）。只认够大的一条，别把零碎记录当框。
                       (when (and (>= (- (third box) (first box)) 100)
                                  (>= (- (fourth box) (second box)) 20))
                         (push box boxes))))
                 (map nil #'walk (eikonal.clim:output-record-children record))))
        (map nil #'walk
             (eikonal.clim:output-record-children
              (eikonal.clim:stream-output-history pane))))
      (let ((top (reduce #'min records :key #'second)))
        (check "第一项没有贴着窗格顶边（最上面的文本记录 y1 ≥ 10）"
               (and records (>= (round top) 10))
               (format nil "最上文本记录 y1=~a，共 ~d 条文本记录"
                       (and records (round top)) (length records))))
      (let ((top (and boxes (reduce #'min boxes :key #'second))))
        (check "蓝框的上边也在窗格里面（框记录 y1 ≥ 10，不是被裁剩的半条）"
               (and boxes (>= (round top) 10))
               (format nil "框记录 y1=~a，共 ~d 条候选框记录"
                       (and top (round top)) (length boxes)))))))

;;; 像素复核：窗格顶上那 8 行该是干净的白底（框的上边与字都不该出现在那里）。
(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
       (array (and image (climi::pattern-array image)))
       (inked 0))
  (when array
    (dotimes (y 8)
      (dotimes (x (climi::pattern-width image))
        (let ((pixel (aref array y x)))
          (unless (and (> (ldb (byte 8 16) pixel) 240)
                       (> (ldb (byte 8 8) pixel) 240)
                       (> (ldb (byte 8 0) pixel) 240))
            (incf inked))))))
  (check "窗格最上面 8 行是白底（没有裁剩的框线/字头）"
         (and array (zerop inked))
         (format nil "~a 个有色像素" inked)))

;;; 输入框空着时的占位提示（dsh web 的 composer placeholder）。
(let* ((input (eikonal.editor.base::frame-chat-input *eikonal*))
       (view (eikonal.clim:stream-default-view input))
       (mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
       (array (and image (climi::pattern-array image)))
       (rect (pane-rect input))
       (gray 0))
  (check "空输入框的视图上带着占位提示（view-placeholder）"
         (string= "发消息…" (eikonal.editor.base:view-placeholder view))
         (format nil "~s" (eikonal.editor.base:view-placeholder view)))
  (when array
    (loop for y from (second rect) below (min (+ (second rect) 45)
                                              (climi::pattern-height image))
          do (loop for x from (+ (first rect) 30) below (third rect)
                   do (let ((pixel (aref array y x)))
                        (let ((r (ldb (byte 8 16) pixel))
                              (g (ldb (byte 8 8) pixel))
                              (b (ldb (byte 8 0) pixel)))
                          (when (and (<= 120 r 230)
                                     (<= (abs (- r g)) 2)
                                     (<= (abs (- g b)) 2))
                            (incf gray)))))))
  (check "占位提示真画成灰字（输入框第一行数得到灰色像素）"
         (and array (> gray 50))
         (format nil "~a 个灰色像素" gray))
  ;; 输入框外面那张卡片：8 像素留白 + 1 像素淡灰边（照 dsh web 的 composer）。
  (let* ((rack (eikonal.editor.base::frame-chat-rack *eikonal*))
         (rack-rect (pane-rect rack))
         (border 0))
    (check "输入框左边缩进 17 像素（16 留白 + 1 边框）"
           (= (- (first rect) (first rack-rect)) 17)
           (format nil "输入 x=~a，rack x=~a" (first rect) (first rack-rect)))
    (when array
      ;; 线宽 1 像素，四舍五入可能落在 input 上沿的前一两行；扫输入框上沿附近三行。
      ;; 边框现在画在输入窗格自己的可见区里（比外沿缩进 1 像素），所以要从
      ;; 输入框 y 上方 3 行扫到下方 3 行，才能数到上沿那条线和圆角。
      (loop for border-y from (- (second rect) 3) below (+ (second rect) 3)
            do (loop for x from (1- (first rect)) below (third rect)
                     do (let ((pixel (aref array border-y x)))
                          (let ((r (ldb (byte 8 16) pixel))
                                (g (ldb (byte 8 8) pixel))
                                (b (ldb (byte 8 0) pixel)))
                            (when (and (<= 185 r 238)
                                       (<= (abs (- r g)) 2)
                                       (<= (abs (- g b)) 2))
                              (incf border)))))))
    (check "输入框上沿有一圈淡灰卡片边框"
           (> border 100)
           (format nil "~a 个边框像素（输入框上沿 y=~a）" border (second rect)))
    ;; 卡片底边下面三道 0.90/0.92/0.94 的阴影线。
    (let ((shadow 0))
      (when array
        (loop for shadow-y from (fourth rect) below (+ (fourth rect) 5)
              do (loop for x from (first rect) below (third rect)
                       do (let ((pixel (aref array shadow-y x)))
                            (let ((r (ldb (byte 8 16) pixel))
                                  (g (ldb (byte 8 8) pixel))
                                  (b (ldb (byte 8 0) pixel)))
                              (when (and (<= 225 r 245)
                                         (<= (abs (- r g)) 2)
                                         (<= (abs (- g b)) 2))
                                (incf shadow)))))))
      (check "卡片底部有三道淡阴影线"
             (> shadow 100)
             (format nil "~a 个阴影像素（输入框下沿 y=~a）" shadow (fourth rect))))))

;;; 留一张图给人看。
(let* ((mirror (eikonal.clim:sheet-direct-mirror
                (eikonal.clim:frame-top-level-sheet *eikonal*)))
       (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
       (ppm (and image (write-ppm image
                                  "/home/crf/.quicklisp/local-projects/eikonal/dev/snapshots/panel-look.ppm"))))
  (format t "~&@@@ 抓图 -> ~a~%" ppm))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
