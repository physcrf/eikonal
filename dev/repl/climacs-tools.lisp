;;; climacs-2 调试常用工具。加载一次即可反复使用：
;;;   ./repl-eval.sh climacs-tools.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun on-frame-result (thunk &optional frame)
  "在 FRAME（默认 *FRAME*）的动态上下文里执行 THUNK 并返回它的值。
多窗口时把要操作的那个 frame 传进来。"
  (let ((frame (or frame *frame*))
        (result nil) (done nil) (error nil))
    (eikonal.clim.sys:make-process
     (lambda ()
       (let ((eikonal.clim:*application-frame* frame)
             (eikonal.esclados.frame:*esclados-instance* frame))
         (handler-case (setf result (funcall thunk))
           (error (c) (setf error c))))
       (setf done t)))
    (loop repeat 600 until done do (sleep 0.05))
    (cond (error (error error))
          ((not done) (error "on-frame-result 超时"))
          (t result))))

(defun insert-text (string &optional frame)
  "按字符走编辑器自己的命令路径插入 STRING。"
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (loop for ch across string
             do (eikonal.clim:execute-frame-command
                 frame `(eikonal.clim.base::com-insert-item ,ch))))
     frame)))

(defun editor-text-pane-p (sheet &optional (frame *frame*))
  "SHEET 是不是一块**编辑**文本窗格。

聊天输入框那块也是文本窗格（见 chat.lisp），但它不是编辑窗格 —— 盘点窗格、按窗格找
缓冲区这类事都该把它当外人；照 TEXT-PANE 判会把它算进来（实测：收成一块之后报「两块
文本窗格」，量出来一块是面板底下那个输入框）。"
  (and (typep sheet 'eikonal.clim.base::text-pane)
       (not (eq sheet (and frame (eikonal.clim.base::frame-chat-input frame))))))

(defun find-text-pane (&optional frame)
  "FRAME（默认 *FRAME*）里的编辑文本窗格（聊天输入框不算，见 EDITOR-TEXT-PANE-P）。"
  (let ((frame (or frame *frame*))
        (found nil))
    (eikonal.clim:map-over-sheets
     (lambda (s)
       (when (editor-text-pane-p s frame)
         (setf found s)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defun find-tab-bar (&optional frame)
  "FRAME（默认 *FRAME*）里的标签栏窗格。

按**类型**找，不按名字：窗格的名字是建它那个包里的符号，测试里写 'tab-bar 是另一个
包的同名符号，FIND-PANE-NAMED 认不出来。"
  (let ((frame (or frame *frame*))
        (found nil))
    (eikonal.clim:map-over-sheets
     (lambda (sheet)
       (when (typep sheet 'eikonal.clim.base::tab-bar-pane)
         (setf found sheet)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defun current-buffer (&optional frame)
  "FRAME（默认 *FRAME*）的文本窗格现在显示哪个缓冲区。"
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (view (eikonal.clim:stream-default-view pane)))
         (eikonal.base:buffer
          (eikonal.base:analyzer
           (eikonal.clim.base:climacs-view view)))))
     frame)))

(defun buffer-summary (&optional frame)
  "返回 (行数 各行文本的列表)。"
  (on-frame-result
   (lambda ()
     (eikonal.clim.base::with-current-cursor (cursor)
       (let* ((buf (eikonal.cluffer:buffer cursor))
              (n (eikonal.cluffer:line-count buf)))
         (list :lines n
               :text (loop for i from 0 below n
                           for line = (eikonal.cluffer:find-line buf i)
                           collect (with-output-to-string (s)
                                     (loop for item across (eikonal.cluffer:items line)
                                           do (format s "~a" item))))))))
   frame))

(defun buffer-cursor-column (&optional frame)
  (on-frame-result
   (lambda ()
     (eikonal.clim.base::with-current-cursor (cursor)
       (eikonal.cluffer:cursor-position cursor)))
   frame))

(defun abs-region (pane)
  "PANE 在**整个窗口**坐标系里的位置和大小（x y 宽 高）。

用 SHEET-NATIVE-TRANSFORMATION，不是 SHEET-TRANSFORMATION：后者是**相对父窗格**的，
对嵌套的窗格（窗口分区就是）没有意义——曾经因此得出一堆错的结论（以为新窗格的 sheet
变换没算出来，其实只是量错了坐标系）。"
  (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* (eikonal.clim:sheet-region pane))
    (let* ((tr (eikonal.clim:sheet-native-transformation pane))
           (x (nth-value 0 (eikonal.clim:transform-position tr x1 y1)))
           (y (nth-value 1 (eikonal.clim:transform-position tr x1 y1))))
      (values (round x) (round y) (round (- x2 x1)) (round (- y2 y1))))))

(defun walk-panes (pane &optional (depth 0))
  (multiple-value-bind (x y w h) (abs-region pane)
    (format t "~&@@@ ~v@a~a x=~a y=~a w=~a h=~a~%"
            (* 2 depth) "" (type-of pane) x y w h))
  (dolist (child (ignore-errors (eikonal.clim:sheet-children pane)))
    (walk-panes child (1+ depth))))

(defun mirror-image (&optional frame)
  (let* ((frame (or frame *frame*))
         (mirror (and frame
                      (ignore-errors
                        (eikonal.clim:sheet-direct-mirror
                         (eikonal.clim:frame-top-level-sheet frame))))))
    (and mirror (eikonal.mcclim.render:image-mirror-image mirror))))

(defun dark-pixels (image y)
  "该行所有三个通道都小于 128 的像素 x 坐标。"
  (let ((arr (climi::pattern-array image))
        (w (climi::pattern-width image))
        (xs '()))
    (dotimes (x w)
      (let ((v (aref arr y x)))
        (when (and (< (ldb (byte 8 16) v) 128)
                   (< (ldb (byte 8 8) v) 128)
                   (< (ldb (byte 8 0) v) 128))
          (push x xs))))
    (nreverse xs)))

(defun row-runs (image y)
  "该行暗像素的连续段长度列表 —— 虚线会表现为很多很短的段。"
  (let ((xs (dark-pixels image y)) (runs '()))
    (loop while xs
          for start = (pop xs)
          for end = start
          do (loop while (and xs (= (1+ end) (first xs)))
                    do (setf end (pop xs)))
             (push (- end start -1) runs))
    (nreverse runs)))

(defun write-ppm (image path)
  "把 IMAGE 写成 P6 PPM。自己写字节，不走 McCLIM 的 bitmap 写出器：
后者在 SDL2 后端的镜像图上会报 eikonal.clim.extensions:UNSUPPORTED-BITMAP-FORMAT。"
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

(defun push-key (char &optional (modifier-state 0) frame)
  "往 FRAME（默认 *FRAME*）的文本窗格送一个按键事件。

**推重绘要用不会报错的键**：命令一报错，frame 的那次重绘就中断，其它窗格（比如标签栏）
会停在旧图上——曾经用 C-b（backward-char）当推手，光标在第 0 列时它报
「Attempt to access beyond the beginning of the buffer」，于是标签栏一直只显示旧内容，
连带着「点标签」看起来也没反应。C-l 在这个编辑器里没有绑定，既安全又能触发重绘。

让编辑器重画要用这个，不能在别的线程里直接调 eikonal.clim:DRAWING 或
REDISPLAY-FRAME-PANE：McCLIM 的输出属于 frame 自己的事件线程，别的线程里画会被丢掉
（快照就只剩空屏）。送一个事件则是在它自己的线程里走一遍正常的重画。"
  (let ((frame (or frame *frame*)))
    (eikonal.clim:distribute-event
     (eikonal.clim:find-port)
     (make-instance 'eikonal.clim:key-press-event
                    :sheet (find-text-pane frame) :x 0 :y 0
                    :modifier-state modifier-state
                    :key-name (intern (string-upcase (string char)) :keyword)
                    :key-character char))))

(defun climacs-window-ids ()
  "屏幕上 climacs 客户区窗口的 id（只认 sbcl 那个 WM_CLASS，mutter 的边框不算）。"
  (let ((tree (ignore-errors
                (uiop:run-program (list "xwininfo" "-root" "-tree")
                                  :output :string :ignore-error-status t))))
    (when tree
      (loop for line in (uiop:split-string tree :separator '(#\Newline))
            when (and (search "\"Climacs\"" line)
                      (search "(\"sbcl\" \"sbcl\")" line))
              collect (first (uiop:split-string line))))))

(defun push-button (x y &optional frame (sheet nil) native-p)
  ;; 注意：鼠标手势只有**会读手势的窗格**才处理——CLIM 里那是跑命令循环的窗格。
  ;; 一个只做 DISPLAY-FUNCTION 的窗格（比如标签栏）收不到 presentation 的
  ;; translation，得自己在 eikonal.clim:HANDLE-EVENT 里处理 pointer-button-press-event。

  "在 SHEET（默认文本窗格）上的 (X, Y) 合成一次左键点击。

NATIVE-P 为真时把 (X, Y) 当窗格坐标，先换算成 port 的原生坐标再发——有些路径要的是
原生坐标。"
  "在 FRAME（默认 *FRAME*）上合成一次左键点击（按下+松开）。

和 PUSH-KEY 一个道理：要测「点标签」这类交互就得走事件，让 frame 自己的命令循环去
翻 presentation、执行命令——直接调命令函数既绕过了这条路径，也不在 frame 的上下文里
（那里 eikonal.clim:*APPLICATION-FRAME* 是 NIL，命令会拿窗格拿到 NIL）。"
  (let* ((frame (or frame *frame*))
         ;; 点在哪个窗格上：默认文本窗格；点标签栏要显式传 (FIND-TAB-BAR)。
         (sheet (or sheet (find-text-pane frame))))
    (when native-p
      (multiple-value-bind (nx ny)
          (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation sheet) x y)
        (setf x (round nx) y (round ny))))
    (let ((port (eikonal.clim:find-port)))
      ;; 先送一个 pointer-motion：CLIM 靠它决定「指针下现在是哪个 presentation」，
      ;; 没有它，点击没有目标，presentation 的激活不会发生。
      (eikonal.clim:distribute-event
       port
       (make-instance 'eikonal.clim:pointer-motion-event :sheet sheet :x x :y y
                                                 :pointer (eikonal.clim:port-pointer port)
                                                 :modifier-state 0))
      (dolist (class '(eikonal.clim:pointer-button-press-event
                       eikonal.clim:pointer-button-release-event))
        (eikonal.clim:distribute-event
         port
         (make-instance class :sheet sheet :x x :y y
                              :pointer (eikonal.clim:port-pointer port)
                              :button eikonal.clim:+pointer-left-button+
                              :modifier-state 0))))))

(defun push-scroll (delta-y &optional frame)
  "往 FRAME（默认 *FRAME*）的文本窗格合成一个滚轮事件。

走的是真滚轮那条路（`mouse-wheel-scroll-mixin` 的 HANDLE-EVENT → SCROLL-SHEET →
MOVE-SHEET → 重画），所以能验证「滚动时画成什么样」，不是直接改视图状态。
DELTA-Y 为 +1 向下滚、-1 向上滚；一格是 `*MOUSE-SCROLL-DISTANCE*` × `SCROLL-QUANTUM`
= 40 像素。"
  (let* ((frame (or frame *frame*))
         (port (eikonal.clim:find-port))
         (sheet (find-text-pane frame)))
    (eikonal.clim:distribute-event
     port
     ;; 滚轮事件的类定义在 CLIM-INTERNALS 里，CLIM 包没导出；扩展包导出了它。
     (make-instance 'eikonal.clim.extensions:pointer-scroll-event
                    :sheet sheet :x 0 :y 0
                    :pointer (eikonal.clim:port-pointer port)
                    :modifier-state 0
                    :button (if (plusp delta-y)
                                eikonal.clim:+pointer-wheel-down+
                                eikonal.clim:+pointer-wheel-up+)
                    :delta-x 0 :delta-y delta-y))))

(defun pane-scroll-y (&optional frame)
  "文本窗格当前被滚下去了多少像素：它的视口上沿落在窗格坐标的哪个 Y（越大越靠下）。
和 VIEW.LISP 里的 PANE-SCROLL-Y 同一个约定。"
  (let* ((frame (or frame *frame*))
         (pane (find-text-pane frame))
         (viewport (eikonal.clim:pane-viewport pane))
         (tr (eikonal.clim:sheet-delta-transformation pane viewport)))
    (multiple-value-bind (x y) (eikonal.clim:untransform-position tr 0 0)
      (declare (ignore x))
      (round y))))

(defun snapshot-frame (path &optional frame)
  "抓 FRAME（默认 *FRAME*）那一帧存成 PPM（要在 frame 上下文里调，
见 ON-FRAME-RESULT）。

先试镜像；拿不到就退回用 X 抓窗口（import -window）——有些 frame 的
sheet-direct-mirror 是 NIL，但窗口本身好端端在屏幕上。"
  (let ((image (mirror-image frame)))
    (cond
      (image (write-ppm image path))
      ((null (climacs-window-ids))
       (format t "~&@@@ 抓不到：既没有镜像，屏幕上也没有 climacs 窗口~%")
       nil)
      ((cdr (climacs-window-ids))
       (format t "~&@@@ 抓不到：没有镜像，而屏幕上有多个 climacs 窗口，认不出是哪个~%")
       nil)
      (t
       (let ((id (first (climacs-window-ids))))
         ;; import 有可能一直等下去（等窗口可读、抓 X 服务器），套一个 timeout。
         (uiop:run-program (list "timeout" "20" "import" "-window" id
                                 (namestring path))
                           :ignore-error-status t)
         (format t "~&@@@ 用 X 抓了窗口 ~a（没有镜像）~%" id)
         (list :path (namestring path)))))))

(defun report-render ()
  (let ((image (mirror-image)))
    (unless image
      (format t "~&@@@ 没有镜像（窗口未打开或已关闭）~%")
      (return-from report-render nil))
    (let* ((w (climi::pattern-width image))
           (h (climi::pattern-height image))
           (rows '()))
      (dotimes (y h)
        (let ((runs (row-runs image y)))
          (when runs
            (push (list y (reduce #'+ runs) (length runs)
                        (reduce #'max runs) (reduce #'min runs))
                  rows))))
      (setf rows (nreverse rows))
      (format t "~&@@@ 镜像 ~ax~a，含暗像素的行数 = ~a~%" w h (length rows))
      (format t "~&@@@ y / 暗像素数 / 段数 / 最长段 / 最短段~%")
      (dolist (r rows)
        (destructuring-bind (y n segs maxrun minrun) r
          (when (> segs 3)
            (format t "~&@@@   y=~4a n=~4a 段=~4a 最长=~3a 最短=~3a~%"
                    y n segs maxrun minrun)))))))

(report-render)
