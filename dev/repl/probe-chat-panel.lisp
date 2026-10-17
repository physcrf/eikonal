;;; 聊天面板的活窗口探针：真开一个编辑器窗口，看左侧那块面板画出来什么、按键走不走得通。
;;;
;;;   sbcl --non-interactive --load probe-chat-panel.lisp
;;;
;;; 它检查这几件事：面板在左、文本区在右（两边的宽与位置都对）、面板跟着当前标签页走
;;; （启动时接上当前缓冲区的锚点会话）、**点输入框就能直接写**（输入框是一块真文本窗格，
;;; 字进它自己的缓冲区，编辑器缓冲区一个字都不长）、回车把那句发出去并清空输入框、
;;; `Escape` 出来之后编辑器重新收键、C-M-O 打开一个目录对象再打开它子目录下的文件时
;;; **文件继承那个目录的会话**、**思考与长消息默认略缩成一行摘要**（点一下展开、再点收回，
;;; `C-x t` 全部展开/收起）。测完退出。
;;;
;;; 为什么要有它：这一整条路（面板布局、命令循环换查哪张表、打开对象后会话怎么接、回合
;;; 丢到别的线程）只有真窗口能证明，无窗审计碰不到。
(cl:in-package #:cl-user)
(load "/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
;; 探针会真的登记会话（面板启动就接上当前标签页的锚点，打开目录时还建新的）—— 把落盘
;; 指到临时目录，绝不往用户真实的 ~/.eikonal.d/（本机是个坚果云同步目录）塞垃圾会话。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-panel-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.mcclim.render:image-mirror-image mirror))))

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

(defun shoot (frame path what)
  (let ((image (mirror-image frame)))
    (if image (progn (write-ppm image path)
                     (format t "~&@@@ 抓到了 ~a -> ~a~%" what path))
        (format t "~&@@@ 抓不到 ~a 的镜像~%" what))))

(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "panel probe")
(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *climacs* 'eikonal.clim:application-frame)) :seconds 30))
(sleep 4)

(defun pane-of (frame type)
  "FRAME 里那个 TYPE 类的窗格，**跳过聊天输入框**（它也是文本窗格，见 chat.lisp）。"
  (let ((found nil)
        (input (eikonal.clim.base::frame-chat-input frame)))
    (eikonal.clim:map-over-sheets
     (lambda (sheet)
       (when (and (typep sheet type) (not (eq sheet input)))
         (setf found sheet)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defparameter *transcript* (eikonal.clim.base::frame-chat-transcript *climacs*))
(defparameter *input* (eikonal.clim.base::frame-chat-input *climacs*))
(defparameter *text* (pane-of *climacs* 'eikonal.clim.base::text-pane))

(defun current-buffer ()
  (let ((eikonal.esclados.frame:*esclados-instance* *climacs*))
    (eikonal.esclados.frame:current-buffer)))

(defun current-filepath ()
  (let ((buffer (current-buffer)))
    (and buffer (ignore-errors (eikonal.esclados.buffer:filepath buffer)))))

(defun panel-anchor ()
  (let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
    (and session (eikonal.chat:chat-session-anchor session))))

(defun same-path (a b)
  (and a b (equal (namestring a) (namestring b))))

(defun buffer-text ()
  "**编辑器**那块当前页面的正文。

看清是「编辑器那块」：字交给聊天输入框之后，`WITH-CURRENT-CURSOR` 指的是输入框
（当前窗格是它，见 GUI.LISP），照它读出来的是输入框里的字，不是页面。"
  (let ((buffer (eikonal.clim.base::editor-page-buffer *climacs*)))
    (and buffer (eikonal.base:buffer-text buffer))))

(defun pane-native-x (pane)
  "PANE 原点在窗口坐标里的 x。"
  (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation pane) 0 0))

(defun input-text ()
  "聊天输入框里的正文：读**它自己的缓冲区**（输入框是一块真文本窗格）。"
  (let ((buffer (eikonal.clim.base::frame-chat-input-buffer *climacs*)))
    (and buffer (eikonal.base:buffer-text buffer))))

(defun input-buffer ()
  (eikonal.clim.base::frame-chat-input-buffer *climacs*))

(defun input-focused-p ()
  "字现在是不是打给输入框。"
  (eikonal.clim.base::frame-chat-input-active *climacs*))

(defun blue-pixels-in (x1 y1 x2 y2)
  "窗口坐标那块矩形里的蓝像素个数 —— 光标块就是蓝的（见 DRAW-CURSOR）。"
  (let* ((image (mirror-image *climacs*))
         (array (climi::pattern-array image))
         (w (climi::pattern-width image))
         (h (climi::pattern-height image))
         (count 0))
    (loop for y from (max 0 y1) below (min h y2)
          do (loop for x from (max 0 x1) below (min w x2)
                   do (let ((pixel (aref array y x)))
                        (when (and (> (ldb (byte 8 0) pixel) 200)
                                   (< (ldb (byte 8 16) pixel) 120)
                                   (< (ldb (byte 8 8) pixel) 120))
                          (incf count)))))
    count))

(defun dark-pixels-in (x1 y1 x2 y2)
  "窗口坐标那块矩形里的暗像素个数 —— 提示符那样的字（光标是蓝的，别用这个数）。"
  (let* ((image (mirror-image *climacs*))
         (array (climi::pattern-array image))
         (w (climi::pattern-width image))
         (h (climi::pattern-height image))
         (count 0))
    (loop for y from (max 0 y1) below (min h y2)
          do (loop for x from (max 0 x1) below (min w x2)
                   do (let ((pixel (aref array y x)))
                        (when (and (< (ldb (byte 8 16) pixel) 120)
                                   (< (ldb (byte 8 8) pixel) 120)
                                   (< (ldb (byte 8 0) pixel) 120))
                          (incf count)))))
    count))

(defun inked-fraction (x1 y1 x2 y2)
  "那块矩形里**不是白底**的像素占比 —— 量「整条有色的线」用这个（暗像素那个阈值太严）。"
  (let* ((image (mirror-image *climacs*))
         (array (climi::pattern-array image))
         (w (climi::pattern-width image))
         (h (climi::pattern-height image))
         (total 0)
         (inked 0))
    (loop for y from (max 0 y1) below (min h y2)
          do (loop for x from (max 0 x1) below (min w x2)
                   do (incf total)
                      (let ((pixel (aref array y x)))
                        (unless (and (> (ldb (byte 8 16) pixel) 240)
                                     (> (ldb (byte 8 8) pixel) 240)
                                     (> (ldb (byte 8 0) pixel) 240))
                          (incf inked)))))
    (if (zerop total) 0 (/ inked total))))

(defun pane-rect (pane &key height)
  "PANE 在窗口坐标里的矩形 (x1 y1 x2 y2)；HEIGHT 只取上面那几像素（够量到左上角的光标）。"
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (let ((w (eikonal.clim:bounding-rectangle-width pane))
          (h (or height (eikonal.clim:bounding-rectangle-height pane))))
      (list (round x) (round y) (round (+ x w)) (round (+ y h))))))

(defun caret-ink-in (pane &key height)
  "PANE 上量到的光标墨迹（蓝像素个数）。"
  (apply #'blue-pixels-in (pane-rect pane :height height)))

(defun click-pane (pane x y)
  "在 PANE 的 (X, Y)（**窗格坐标**）上合成一次左键按下 —— 走的就是窗格自己的 HANDLE-EVENT。

DEVICE-EVENT 的初始化会用窗格的原生变换把 :X/:Y 反算一次（sheet-x = untransform(native,
x, y)），所以想「按窗格坐标点」必须先把窗格坐标**正算**成原生坐标再传进去 —— 原来直接
把窗格坐标当原生坐标传，等于多减了一次窗格在窗口里的原点；区间大的时候碰巧还能中，
正是那个「一个略缩框高 123 像素」的错误区间把它盖住了（2026-10-09 改）。"
  (multiple-value-bind (nx ny)
      (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation pane) x y)
    (eikonal.clim:handle-event
     pane (make-instance 'eikonal.clim:pointer-button-press-event
                         :sheet pane :x (round nx) :y (round ny) :modifier-state 0
                         :pointer (eikonal.clim:port-pointer (eikonal.clim:find-port))
                         :button eikonal.clim:+pointer-left-button+))))

(defun transcript-text ()
  "把对话区最近一帧画出来的文本按顺序拼起来（只认文本记录，别的子记录跳过）。"
  (let ((out (make-string-output-stream)))
    (labels ((walk (record)
               (when (eikonal.clim:text-displayed-output-record-p record)
                 (write-string
                  (eikonal.clim:text-displayed-output-record-string record) out))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (walk (eikonal.clim:stream-output-history *transcript*)))
    (get-output-stream-string out)))

(defun transcript-text-records ()
  "对话区最近一帧里的文本记录：((字符串 x1 y1 x2 y2) …)，按绘制顺序。

「你的消息靠右」这一条是**画在哪儿**的问题，所以要拿绘制层给的矩形来量（不是它有没有
出现在拼出来的文本里，那件事 TRANSCRIPT-TEXT 已经答过了）。"
  (let ((records '()))
    (labels ((walk (record)
               (when (eikonal.clim:text-displayed-output-record-p record)
                 (multiple-value-bind (x1 y1 x2 y2)
                     (eikonal.clim:bounding-rectangle* record)
                   (push (list (eikonal.clim:text-displayed-output-record-string record)
                               x1 y1 x2 y2)
                         records)))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (walk (eikonal.clim:stream-output-history *transcript*)))
    (nreverse records)))

;; 输入框是**面板的一部分**，不是一块编辑窗口、也不是一个标签页：它挂在标签表里（视图
;; 一挂就进去），所以这两条要把它挡住（见 GUI.LISP 的 FRAME:BUFFERS / FRAME:WINDOWS）。
(check "输入框有它自己的缓冲区"
       (typep (input-buffer) 'eikonal.base:buffer))
(check "输入框那个缓冲区不是标签页（标签栏/菜单里没有它）"
       (not (member (input-buffer) (eikonal.esclados.frame:buffers *climacs*) :test #'eq)))
(check "输入框那块窗格不算编辑窗口（C-M-1 / C-M-2 碰不到它）"
       (not (member *input* (eikonal.esclados.frame:windows *climacs*) :test #'eq)))
(defun caret-geometry (pane line column)
  "PANE 上那个视图给的光标几何 (x y ascent descent)。"
  (multiple-value-list
   (eikonal.clim.base::view-position-pixels
    (eikonal.clim:stream-default-view pane) line column)))

(defun caret-visible-p (pane)
  "光标那块矩形有没有高度 —— 空行的高度该是字体给的，不是 0（否则光标画不出来）。"
  (let ((geometry (caret-geometry pane 0 0)))
    (and (plusp (third geometry)) (plusp (fourth geometry)))))

;;; ---------------------------------------------------------------------------
;;; 开窗默认：只留聊天面板（EDITOR-VISIBLE-P 为 NIL，见 WINDOWS.LISP 与 GUI.LISP）
;;; ---------------------------------------------------------------------------
;;;
;;; 下面这一整套（光标只画在编辑区、两栏布局量 548 / 1016、字打给编辑区）量的是
;;; **编辑区可见**那套；开窗默认是藏起来的，所以先用 C-x e 把它打开。

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *climacs*)
                  :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-key-name (name &optional (modifier-state 0))
  "合成一次**只有键名**的按键。箭头键就是这样来的：SDL2 把它们报成 :UP / :DOWN，而且
不带字符（它不发 text input 事件），所以 PUSH-KEY 那条路（要一个字符）合成不出来。
键名与真实后端的写法一致（见 mcclim 的 SDL2 后端：MAKE-KEYWORD 大写成 :UP）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *climacs*)
                  :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name name
                  :key-character nil)))

(check "开窗默认只留聊天面板（编辑区藏起来）"
       (not (eikonal.clim.base::frame-editor-visible-p *climacs*)))
(check "开窗默认聊天面板铺满整幅（窗口宽 1600 那一档）"
       (>= (eikonal.clim:bounding-rectangle-width *transcript*) 1500)
       (format nil "~a" (eikonal.clim:bounding-rectangle-width *transcript*)))
(check "开窗默认字打给聊天输入框（编辑区不可见时 PRESENT-WINDOW 落到它）"
       (eq (eikonal.esclados.frame::present-window *climacs*) *input*))
(push-key #\x eikonal.clim:+control-key+)
(sleep 0.3)
(push-key #\e)
(sleep 1.5)
(check "C-x e 打开编辑区（EDITOR-VISIBLE-P 为真）"
       (eikonal.clim.base::frame-editor-visible-p *climacs*))

;; 空缓冲区里光标就该看得见：行一个 item 都没有，可它占的高度是字体给的。这一条原来
;; 是坏的 —— 空行的 ascent/descent 算成 0，光标块跟着高 0（见 view/fundamental/view.lisp
;; 的 COMPUTE-LINE-LAYOUT）。
(check "空的编辑缓冲区里光标有高度（不是 0）"
       (caret-visible-p *text*)
       (format nil "~s" (caret-geometry *text* 0 0)))
;; **光标只画一块**：字打给谁就画在谁那儿。启动时字打给编辑区，输入框那块不该也亮着
;; （它是一块真文本窗格，不拦的话它会给自己的光标位置画一个）。
(check "启动时只有编辑区亮着光标（输入框里没有）"
       (and (plusp (caret-ink-in *text* :height 200))
            (zerop (caret-ink-in *input*)))
       (format nil "编辑区 ~a 个、输入框 ~a 个"
               (caret-ink-in *text* :height 200) (caret-ink-in *input*)))
(check "提示符设在视图上（输入框有，编辑区没有）"
       (let ((input-view (eikonal.clim:stream-default-view *input*)))
         (and (string= (eikonal.clim.base:view-prompt input-view) "❯")
              (null (eikonal.clim.base:view-prompt
                     (eikonal.clim:stream-default-view *text*)))))
       (format nil "输入框 ~s，编辑区 ~s"
               (eikonal.clim.base:view-prompt
                (eikonal.clim:stream-default-view *input*))
               (eikonal.clim.base:view-prompt
                (eikonal.clim:stream-default-view *text*))))
;; 提示符占了左边一圈，正文与光标跟着右让：x 应当大于光那一条内边距（6）。
(check "提示符把正文与光标往右让开（x > 内边距）"
       (> (first (caret-geometry *input* 0 0)) 8)
       (format nil "输入框里光标 x=~a（编辑区里是 ~a）"
               (first (caret-geometry *input* 0 0))
               (first (caret-geometry *text* 0 0))))
;; 提示符得真画出来：光标左边那一小条上要有墨迹（它不是蓝的，所以单独数）。
(check "输入框左边真画着提示符（那一小条上有墨迹）"
       (let ((rect (pane-rect *input* :height 40)))
         (plusp (apply #'dark-pixels-in
                       (list (first rect) (second rect)
                             (+ (first rect) 18) (fourth rect)))))
       (format nil "提示符那一条上的暗像素 ~a 个"
               (let ((rect (pane-rect *input* :height 40)))
                 (apply #'dark-pixels-in
                        (list (first rect) (second rect)
                              (+ (first rect) 18) (fourth rect))))))
;; 编辑区正文从内边距（6）起，所以只量最左边那 4 像素：那里该是干净的。
(check "编辑区没有提示符（正文左边那一条干净）"
       (let ((rect (pane-rect *text* :height 40)))
         (zerop (apply #'dark-pixels-in
                       (list (first rect) (second rect)
                             (+ (first rect) 4) (fourth rect))))))
(check "输入框的缓冲区带着 chat-input-mode（按键因此查聊天那张表）"
       (string= "chat-input-mode"
                (eikonal.base:mode-name
                 (eikonal.base:buffer-mode (input-buffer))))
       (format nil "~s" (eikonal.base:buffer-mode (input-buffer))))

(let ((tw (eikonal.clim:bounding-rectangle-width *transcript*))
      (xw (eikonal.clim:bounding-rectangle-width *text*)))
  (format t "~&@@@ 对话 ~ax~a 输入 ~ax~a 文本 ~ax~a~%"
          tw (eikonal.clim:bounding-rectangle-height *transcript*)
          (eikonal.clim:bounding-rectangle-width *input*)
          (eikonal.clim:bounding-rectangle-height *input*)
          xw (eikonal.clim:bounding-rectangle-height *text*))
  ;; 面板里的滚动条已经全关（见 MAKE-CHAT-RACK 的 `:scroll-bar nil`），所以对话区拿到的
  ;; 就是整块 560（截图抓过 548 那阵，那 12 像素是滚动条那一列）。
  (check "面板宽就是指定的 560（不再留滚动条那一列）" (= 560 tw) (format nil "~a" tw))
  (check "文本区拿到剩下的一整块（窗口宽 1600 减掉面板 560，再减 gutter 与滚动条）"
         (<= 980 xw 1040) (format nil "~a" xw))
  ;; 面板在左、文本区在右：那笔 X 偏移是 WINDOWS.LISP 的 PLACE-WINDOWS 手工设的
  ;; （面板不是它摆的），所以这里量的是两块的绝对 x，钉住「没有一块盖在另一块上」。
  (check "面板在左、文本区在右（互不重叠）"
         (and (<= (pane-native-x *transcript*) 2)
              (>= (pane-native-x *text*) 572))
         (format nil "对话 x=~a 文本 x=~a"
                 (round (pane-native-x *transcript*))
                 (round (pane-native-x *text*)))))

(shoot *climacs* "/tmp/eikonal-panel-0.ppm" "初始窗口")

;;; 0) 面板跟着当前标签页：启动时接上当前缓冲区（还没有 filepath 的临时缓冲区）的
;;;    锚点会话，锚点就是进程当前目录。
(check "启动时面板就有了会话（跟着当前标签页）" (not (null (eikonal.clim.base::frame-chat-session *climacs*))))
(check "临时缓冲区的锚点是进程当前目录"
       (same-path (panel-anchor) (uiop:getcwd))
       (format nil "~a" (panel-anchor)))

(defun type-string (string &optional (delay 0.03))
  (dolist (char (coerce string 'list)) (push-key char) (sleep delay)))

(defparameter +cm+ (logior eikonal.clim:+control-key+ eikonal.clim:+meta-key+))

(defun open-path-via-keys (path)
  "用合成按键走一遍 C-M-O 打开 PATH（C-M-O、敲路径、回车），返回标签页切过去了没有。

  合成键是**异步**的：那一下 `C-M-O` 偶尔会在命令循环还没开始读迷你缓冲时被吃掉，
  路径于是落进编辑区（实测：三条断言一起红）。所以每试一次都看结果；没成、而路径确实
  躺在编辑区里，就把它退掉再试一趟 —— 一次丢键不该把后面几节的缓冲区也搅了。"
  (loop repeat 3
        do (progn
             (push-key #\o +cm+)
             (sleep 0.8)
             (type-string path)
             (sleep 0.3)
             (push-key #\Return)
             (sleep 1.5)
             (when (same-path (current-filepath) path)
               (return t))
             (let ((text (buffer-text)))
               (when (and text
                          (>= (length text) (length path))
                          (string= path text :start2 (- (length text) (length path))))
                 (dotimes (i (length path)) (push-key #\Backspace))
                 (sleep 0.5)
                 (let ((text (buffer-text)))
                   (when (and text (plusp (length text))
                              (member (char text (1- (length text)))
                                      '(#\Return #\Newline)))
                     (push-key #\Backspace)
                     (sleep 0.3))))))
        finally (return nil)))

;;; 1) 输入框是一块真窗格：点它就直接写（不必先按 C-M-R），字进它自己的缓冲区
;;
;; 先往当前这块（还没落盘的）缓冲区里写一行标记：它是当前页面，正文该随回合带给 AI
;; （见 GUI 的 CURRENT-PAGE-CONTEXT）。第 4 节换到文件标签页之后，这一段不该再出现。
(defparameter *page-mark* "PROBE-PAGE-MARK")
(type-string *page-mark* 0.05)
(sleep 0.8)
(check "标记写进了当前缓冲区的正文" (search *page-mark* (buffer-text)))
(check "启动时字不在输入框里（打给编辑器）" (not (input-focused-p)))
;; **点一下**输入框：这是「直接输入」那一条 —— 走的是窗格自己的 HANDLE-EVENT。
(click-pane *input* 20 20)
(sleep 0.8)
(check "点输入框就把字交给它（不用先按 C-M-R）" (input-focused-p))
(check "空输入框里光标也有高度（不用先打一个字才看得见）"
       (caret-visible-p *input*)
       (format nil "~s" (caret-geometry *input* 0 0)))
(check "字交给输入框之后：光标挪过去了，编辑区那块不再亮"
       (and (plusp (caret-ink-in *input*))
            (zerop (caret-ink-in *text* :height 200)))
       (format nil "输入框 ~a 个、编辑区 ~a 个"
               (caret-ink-in *input*) (caret-ink-in *text* :height 200)))
(check "这时当前窗格就是输入框（编辑器命令因此都打在它上面）"
       (eq (eikonal.esclados.frame:present-window *climacs*) *input*))
(let ((buffer-before (buffer-text)))
  (type-string "panel hello")
  (sleep 0.8)
  (format t "~&@@@ 输入框里：~s~%@@@ 编辑器缓冲区：~s~%" (input-text) (buffer-text))
  (check "打进去的字进了输入框（不是编辑器缓冲区）"
         (string= "panel hello" (input-text))
         (format nil "~s" (input-text)))
  (check "打字期间编辑器缓冲区一个字都没长" (string= buffer-before (buffer-text)))
  (shoot *climacs* "/tmp/eikonal-panel-1.ppm" "输入框里打了字")
  ;; 退格：输入框是一个真缓冲区，走的就是编辑器自己那条删除命令
  (push-key #\Backspace)
  (sleep 0.5)
  (check "退格删掉一个字符"
         (string= "panel hell" (input-text))
         (format nil "~s" (input-text)))
  (push-key #\o)
  (sleep 0.3)
  ;; 回车发出
  (push-key #\Return)
  (sleep 2)
  (let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
         (messages (eikonal.chat:chat-session-messages session)))
    (loop for message in messages
          do (format t "~&@@@   ~a ~s~%" (eikonal.chat:chat-message-role message)
                     (eikonal.chat:chat-message-text message)))
    (check "回车把输入行上那句发了出去"
           (find "panel hello" messages
                 :key #'eikonal.chat:chat-message-text :test #'string=))
    (check "助手也回了一条"
           (find :assistant messages :key #'eikonal.chat:chat-message-role))
    (check "还没落盘的当前页面正文随回合传给了后端（echo 里看得见那段标记）"
           (let ((reply (find :assistant messages :key #'eikonal.chat:chat-message-role)))
             (and reply (search *page-mark* (eikonal.chat:chat-message-text reply)))))
    (check "回合跑完回到空闲" (eq (eikonal.chat:chat-session-state session) :idle))
    (check "发完输入框空了、人还在输入框里（编辑器那块没被动过）"
           (and (input-focused-p)
                (string= "" (input-text))
                (search *page-mark* (buffer-text)))
           (format nil "输入框 ~s，编辑器缓冲区 ~s" (input-text) (buffer-text)))))
(shoot *climacs* "/tmp/eikonal-panel-2.ppm" "发过一条之后")

;;; 2) Escape 出来，编辑器重新收键
(push-key #\Escape)
(sleep 1)
(check "Escape 之后退出了输入框（字交回编辑器）" (not (input-focused-p)))
(check "交回编辑器之后：光标回到编辑区，输入框那块不亮了"
       (and (plusp (caret-ink-in *text* :height 200))
            (zerop (caret-ink-in *input*)))
       (format nil "编辑区 ~a 个、输入框 ~a 个"
               (caret-ink-in *text* :height 200) (caret-ink-in *input*)))
(let ((before (buffer-text)))
  (type-string "abc" 0.1)
  (sleep 1)
  (let ((after (buffer-text)))
    (format t "~&@@@ 缓冲区 ~s -> ~s~%" before after)
    (check "退出之后编辑器收得到键（缓冲区长了）"
           (and before after (> (length after) (length before))))))

;;; 3) C-M-O 打开一个目录对象：面板换成那个目录的会话
(defparameter *proj* #p"/tmp/eikonal-probe-proj/")
(defparameter *sub* #p"/tmp/eikonal-probe-proj/sub/")
(defparameter *file* (merge-pathnames "note.txt" *sub*))
(defparameter *file-mark* "PROBE-FILE-MARK")
(ensure-directories-exist *sub*)
;; OPEN-OBJECT 认的是「盘上真的有这条路径」（目录靠 DIRECTORY-EXISTS-P，文件靠
;; PROBE-FILE），所以这里要有一个真文件给它开。内容是个一眼认得出来的标记：文件标签页
;; 现在会把正文读进来，后面几节靠它分辨「盘上那份」与「改过的那份」。
(with-open-file (out *file* :direction :output :if-exists :supersede :if-does-not-exist :create)
  (format out "~a~%" *file-mark*))

(unless (open-path-via-keys (namestring *proj*))
  (format t "~&@@@ 目录那一下没打开（重试也没成）~%"))
(check "打开目录对象后当前标签页的 filepath 是那个目录"
       (same-path (current-filepath) *proj*)
       (format nil "~a" (current-filepath)))
(check "面板换成那个目录的会话（锚点就是它）"
       (same-path (panel-anchor) *proj*)
       (format nil "~a" (panel-anchor)))
(defparameter *dir-session* (eikonal.clim.base::frame-chat-session *climacs*))
(shoot *climacs* "/tmp/eikonal-panel-3.ppm" "打开目录对象之后")

;;; 4) 再打开它子目录下的一个文件：继承**最上级**（那个目录）的会话；正文读进来
(unless (open-path-via-keys (namestring *file*))
  (format t "~&@@@ 文件那一下没打开（重试也没成）~%"))
(check "打开文件对象后当前标签页的 filepath 是那个文件"
       (same-path (current-filepath) *file*)
       (format nil "~a" (current-filepath)))
(check "文件继承最上级祖先（那个目录）的会话"
       (eq (eikonal.clim.base::frame-chat-session *climacs*) *dir-session*))
(check "文件会话的锚点还是那个目录"
       (same-path (panel-anchor) *proj*)
       (format nil "~a" (panel-anchor)))
(check "打开文件时正文从盘上读进来了"
       (search *file-mark* (buffer-text))
       (format nil "~s" (buffer-text)))
(check "刚读进来的文件不算有改动"
       (not (eikonal.base:buffer-modified-p (current-buffer))))
(shoot *climacs* "/tmp/eikonal-panel-4.ppm" "打开子目录里的文件之后")

;;; 4b) 换到文件标签页之后再发一条：**上一块**的正文（已经不在当前页面了）不该再传；
;;;     这一块刚落盘、没改过，AI 要读盘上那份自己读得着，也不该传。
(push-key #\r +cm+)
(sleep 1.5)
(check "文件标签页上 C-M-R 也进得了输入框" (input-focused-p))
(type-string "second question" 0.03)
(sleep 0.5)
(push-key #\Return)
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (reply (car (last (eikonal.chat:chat-session-messages session)))))
  (format t "~&@@@ 换页之后那一条的答复：~s~%"
          (and reply (eikonal.chat:chat-message-text reply)))
  (check "换了当前页面之后，上一块缓冲区的正文不再传"
         (and reply (null (search *page-mark* (eikonal.chat:chat-message-text reply)))))
  (check "没改过的文件正文也不传（盘上那份 AI 自己读得着）"
         (and reply (null (search *file-mark* (eikonal.chat:chat-message-text reply))))))
(shoot *climacs* "/tmp/eikonal-panel-4b.ppm" "换页之后再发一条")
;; 发完**仍留在输入行里**（这是设计：接着写下一句），先退出来往编辑器里打字。
(push-key #\Escape)
(sleep 0.8)

;;; 4c) 在文件缓冲区里改一笔：**改了还没保存**的正文必须随回合带给 AI —— 盘上那份是
;;;     旧的，AI 只能 cat 磁盘，不带就等于骗它。
(type-string "EDITED" 0.05)
(sleep 0.8)
(check "改过之后这块缓冲区算有改动"
       (eikonal.base:buffer-modified-p (current-buffer))
       (format nil "~s" (buffer-text)))
(push-key #\r +cm+)
(sleep 1.2)
(type-string "third question" 0.03)
(sleep 0.4)
(push-key #\Return)
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (reply (car (last (eikonal.chat:chat-session-messages session))))
       (text (and reply (eikonal.chat:chat-message-text reply))))
  (format t "~&@@@ 改过之后那一条的答复：~s~%" text)
  (check "改了还没保存的正文随回合传给了 AI"
         (and text (search "EDITED" text)))
  (check "那句话说清了这一份是还没保存的（不是盘上那份）"
         (and text (search "还没保存" text))))
(shoot *climacs* "/tmp/eikonal-panel-4c.ppm" "改了还没保存就发一条")

;;; 4d) C-x C-s 存回去：盘上真的变了，缓冲区又「不算有改动」，再发一条就不再传
(push-key #\Escape)
(sleep 0.8)
(push-key #\x eikonal.clim:+control-key+)
(sleep 0.4)
(push-key #\s eikonal.clim:+control-key+)
(sleep 1.5)
(check "C-x C-s 之后盘上那份带着刚改的内容"
       (search "EDITED" (uiop:read-file-string *file*))
       (format nil "~s" (uiop:read-file-string *file*)))
(check "存过之后不算有改动"
       (not (eikonal.base:buffer-modified-p (current-buffer))))
(push-key #\r +cm+)
(sleep 1.2)
(type-string "fourth question" 0.03)
(sleep 0.4)
(push-key #\Return)
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (reply (car (last (eikonal.chat:chat-session-messages session))))
       (text (and reply (eikonal.chat:chat-message-text reply))))
  (format t "~&@@@ 存过之后那一条的答复：~s~%" text)
  (check "存过之后正文不再随回合传（盘上就是这份）"
         (and text (null (search "EDITED" text)))))
(shoot *climacs* "/tmp/eikonal-panel-4d.ppm" "存回去之后再发一条")
;; 同 4b：发完仍留在输入行里，退出来好让第 5 节从编辑器收键开始。
(push-key #\Escape)
(sleep 0.8)

;;; 5) 汉字：没人绑过的字符走 COMMAND-FOR-UNBOUND-GESTURES，两边都该收得下
(push-key #\c +cm+)
(sleep 1)  ; C-M-C 没绑了，按下不该出错，编辑器照常
(let ((before (buffer-text)))
  (type-string "汉字" 0.2)
  (sleep 1)
  (format t "~&@@@ 缓冲区（送了两个汉字之后）：~s~%" (buffer-text))
  (check "编辑器里汉字不再「is not bound」（插进了缓冲区）"
         (and (search "汉" (buffer-text)) (search "字" (buffer-text)))
         (format nil "~s" (buffer-text)))
  (check "汉字之前的内容还在" (and before (search before (buffer-text)))))

(push-key #\r +cm+)
(sleep 1.5)
(when (input-focused-p)
  (type-string "你好" 0.2)
  (sleep 0.8)
  (format t "~&@@@ 输入框（送了两个汉字之后）：~s~%" (input-text))
  (check "聊天输入框里汉字也收得下"
         (string= "你好" (input-text))
         (format nil "~s" (input-text)))
  (shoot *climacs* "/tmp/eikonal-panel-5.ppm" "输入框里打了汉字")
  (push-key #\Escape)
  (sleep 1))

;;; 6) 思考过程的略缩框：默认略缩成一行，点那个框展开，再点一下收回
;;;
;;; 状态的算法在无窗审计里（dev/audits/check-chat-reasoning.lisp）；这里验的是真窗口上
;;; 那几件只有画出来才知道的事：**框的位置被记下来了**（量的是框自己的输出记录，不是文本
;;; 光标 —— 照光标量会得到零高度的框）、**两个框不重叠**（框画完光标真的往下走了）、
;;; 点得中，以及展开之后框真的变高。
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (message (eikonal.chat:chat-append-message
                 session :assistant
                 (format nil "第一步：读一遍代码~%第二步：改一处~%第三步：跑审计")
                 :kind :reasoning))
       ;; **中间隔一条正文**：相邻的过程内容现在会并成一个折叠框（§6c 专门验合并），
       ;; 这里要的是两个各自独立的思考框，所以拿一条正文把它们分开。
       (separator (eikonal.chat:chat-append-message
                   session :assistant "两条思考之间的一条正文" :kind :text))
       (second (eikonal.chat:chat-append-message
                session :assistant "再想一段" :kind :reasoning)))
  (declare (ignore separator))
  ;; 框后面再放一条正文：验证思考框后面照旧画得下去。
  (eikonal.chat:chat-append-message session :assistant "思考后面的正文" :kind :text)
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
  (sleep 0.8)
  (shoot *climacs* "/tmp/eikonal-panel-6.ppm" "思考框（略缩）")
  (check "思考默认是略缩的"
         (and (not (eikonal.clim.base::chat-reasoning-expanded-p message))
              (not (eikonal.clim.base::chat-reasoning-expanded-p second))))
  (let* ((regions (gethash *transcript* eikonal.clim.base::*chat-folded-regions*))
         (region (find message regions :key #'first))
         (next (find second regions :key #'first)))
    (check "重画之后两个思考框的位置都记下来了" (and region next)
           (format nil "~s" (mapcar #'rest regions)))
    (check "两个框不重叠、都在对方下面（框画完光标真的往下走了）"
           (and region next
                (plusp (- (third region) (second region)))
                (plusp (- (third next) (second next)))
                (< (third region) (second next)))
           (format nil "第一个 ~s，第二个 ~s" (rest region) (and next (rest next))))
    (when region
      (let* ((y1 (second region))
             (y2 (third region))
             (collapsed-height (- y2 y1))
             (y (round (+ y1 y2) 2)))
        (click-pane *transcript* 20 y)
        (sleep 0.5)
        (check "点一下框就展开" (eikonal.clim.base::chat-reasoning-expanded-p message))
        (let* ((after (find message
                            (gethash *transcript* eikonal.clim.base::*chat-folded-regions*)
                            :key #'first))
               (expanded-height (and after (- (third after) (second after)))))
          (check "展开之后框更高（全文真画出来了）"
                 (and expanded-height (> expanded-height collapsed-height))
                 (format nil "略缩 ~a，展开 ~a" collapsed-height expanded-height)))
        (click-pane *transcript* 20 y)
        (sleep 0.5)
        (check "再点一下收回去"
               (not (eikonal.clim.base::chat-reasoning-expanded-p message)))))))

;;; 6b) **满幅面板**（开窗默认：编辑区藏起来，面板铺满整幅）下同样成立。
;;;
;;; 这是用户默认看到的构型，也是最容易把这个 bug 露出来的地方：略缩框那条输出记录
;;; （SURROUNDING-OUTPUT-WITH-BORDER 插进来的）不推进文本光标时，下一个框会画在前一个
;;; **右边**（同一 y），记下的区间是零高度 —— 点它永远不中。窄面板里框折行到下一行，
;;; 症状被盖住了，所以上面那条在编辑区可见的布局下测不出来。这一条把编辑区先收起来再量。
(let ((was-visible (eikonal.clim.base::frame-editor-visible-p *climacs*)))
  (when was-visible
    (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-toggle-editor))
    (sleep 0.8))
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
  (sleep 0.8)
  (let* ((messages (eikonal.clim.base::reasoning-messages
                    (eikonal.clim.base::frame-chat-session *climacs*)))
         (regions (gethash *transcript* eikonal.clim.base::*chat-folded-regions*))
         (rs (remove nil (mapcar (lambda (m) (find m regions :key #'first)) messages))))
    (check "满幅面板下每个思考框的区间都不是零高度"
           (and rs (every (lambda (r) (plusp (- (third r) (second r)))) rs))
           (format nil "~s" (mapcar #'rest rs)))
    (check "满幅面板下两个框纵向不相交（真的一个在另一个下面）"
           (and (>= (length rs) 2)
                (< (third (first rs)) (second (second rs))))
           (format nil "~s" (mapcar #'rest rs)))
    (when rs
      (let ((m (first (first rs)))
            (y (round (+ (second (first rs)) (third (first rs))) 2)))
        (eikonal.clim.base::set-chat-reasoning-expanded m nil)
        (click-pane *transcript* 20 y)
        (sleep 0.5)
        (check "满幅面板下点一下框也能展开"
               (eikonal.clim.base::chat-reasoning-expanded-p m)))))
  (when was-visible
    (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-toggle-editor))
    (sleep 0.8)))

;;; 6c) 相邻的过程内容并成**一个**折叠框，框里每条还能**逐行**展开
;;;     （见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS 与 GUI 的 CHAT-DRAW-FOLDED-MEMBER）
;;;
;;; 两个回答之间夹着十几条思考 / 工具调用 / 工具结果时，一条一个框照样把面板占满。这一节
;;; 造两条**相邻**的思考（中间不隔正文），断言它们合成一个框；点整串展开之后，里面每条是
;;; **各自的**折叠行：点第一条只翻第一条，整串与第二条都不动；点整串那行总账才收回。
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (first (eikonal.chat:chat-append-message
               session :assistant "合并第一段" :kind :reasoning))
       (second (eikonal.chat:chat-append-message
                session :assistant "合并第二段" :kind :reasoning))
       (key (eikonal.clim.base::chat-fold-item-key (list first second))))
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
  (sleep 0.8)
  (labels ((regions () (gethash *transcript* eikonal.clim.base::*chat-folded-regions*))
           (region-of-group ()
             (find-if (lambda (region)
                        (let ((item (first region)))
                          (and (consp item) (member first item :test #'eq))))
                      (regions)))
           (region-of-member (message)
             (find-if (lambda (region)
                        (let ((item (first region)))
                          (and (not (consp item)) (eq item message))))
                      (regions))))
    (let ((region (region-of-group)))
      (check "相邻的两条思考并成一个折叠框（键是第一条消息）"
             (and region (eq key first))
             (format nil "区间 ~s" (and region (rest region))))
      (check "合并框只有一行摘要那么高（默认没排全文）"
             (and region (< (- (third region) (second region)) 200))
             (format nil "~s" (and region (rest region))))
      (when region
        (let ((y (round (+ (second region) (third region)) 2)))
          (click-pane *transcript* 20 y)
          (sleep 0.5)
          (check "点一下合并框就展开（状态记在串自己那一格）"
                 (eikonal.clim.base::chat-group-expanded-p first))
          (check "展开之后整串那行总账还是一行高（成员是下面的兄弟框，不套在里面）"
                 (let ((after (region-of-group)))
                   (and after (< (- (third after) (second after)) 200))))
          ;; **逐行展开**：整串开着时里面每条各有一个自己的区间，都在整串区间**下面**且
          ;; 互不重叠 —— 成员是整串框的兄弟（套在里面坐标会变成局部的，点击撞不上）。
          (let ((r1 (region-of-member first))
                (r2 (region-of-member second))
                (group (region-of-group)))
            (check "展开之后每条成员各有一个自己的区间（在整串下面、互不重叠）"
                   (and r1 r2 group
                        (plusp (- (third r1) (second r1)))
                        (plusp (- (third r2) (second r2)))
                        (<= (third group) (second r1))
                        (< (third r1) (second r2)))
                   (format nil "串 ~s；第一条 ~s；第二条 ~s"
                           (and group (rest group))
                           (and r1 (rest r1))
                           (and r2 (rest r2))))
            (when (and r1 r2)
              (let ((m1-y (round (+ (second r1) (third r1)) 2))
                    (h1 (- (third r1) (second r1))))
                (click-pane *transcript* 20 m1-y)
                (sleep 0.5)
                (check "点第一条成员：只翻第一条（整串与第二条不动）"
                       (and (eikonal.clim.base::chat-message-expanded-p first)
                            (eikonal.clim.base::chat-group-expanded-p first)
                            (not (eikonal.clim.base::chat-message-expanded-p second))))
                (let ((r1b (region-of-member first)))
                  (check "第一条展开之后它那一行更高（正文真画出来了）"
                         (and r1b (> (- (third r1b) (second r1b)) h1))
                         (format nil "~a → ~a" h1 (and r1b (- (third r1b) (second r1b))))))
                (click-pane *transcript* 20 m1-y)
                (sleep 0.5)
                (check "再点第一条成员收回（整串还开着）"
                       (and (not (eikonal.clim.base::chat-message-expanded-p first))
                            (eikonal.clim.base::chat-group-expanded-p first))))))
          ;; 点整串那行总账：整串收回。
          (click-pane *transcript* 20 y)
          (sleep 0.5)
          (check "点整串那行总账：整串收回去"
                 (not (eikonal.clim.base::chat-group-expanded-p first))))))))

;;; 6d) 一条过程行照 dsh web 的工具行露面：图标 + 标题 · 摘要
;;;
;;; 单条（不跟别的过程内容相邻）的折叠框那行应当是「[图标] 标题 · 一句话总结」，**不带
;;; 边框、也不带最右端的箭头**（用户 2026-10-15 去掉的；更早是「…▸」贴最右、外面套圆角
;;; 框）。展开的串里每条前面也画「[图标] 标题」。总结平时由登记的提供方生成（默认没有），
;;; 所以这里看到的是**本机预览** = 正文第一个非空行。这里造一条**孤立**的思考（两边各垫
;;; 一条正式回答），断言摘要行有思考那个图标与「思考 · 」，而且**后面没有箭头**，展开之后
;;; 正文真画出来。
;;;
;;; 注意：TRANSCRIPT-TEXT 把各输出记录的字符串**首尾相接**，没有换行符（实测这里
;;; `(position #\Newline …)` 是 NIL），所以「摘要之后没有箭头」靠全串搜 ▸/▾ 来判。
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*)))
  (eikonal.chat:chat-append-message session :assistant "隔离用正式回答一")
  (let ((m (eikonal.chat:chat-append-message session :assistant "隔离的思考正文"
                                             :kind :reasoning)))
    (eikonal.chat:chat-append-message session :assistant "隔离用正式回答二")
    (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
    (sleep 0.8)
    (let* ((text (transcript-text))
           (at (search "思考 · " text))
           (summary-at (search "隔离的思考正文" text))
           (summary-end (and summary-at (+ summary-at (length "隔离的思考正文")))))
      (check "孤立思考那行是「[图标] 思考 · 一句话总结」"
             (and at summary-at)
             (format nil "~s" (subseq text at (min (length text) (+ at 20)))))
      ;; 行首那个图标现在是**画**出来的 +CHAT-ICON-BOX+ 方框（见 chat-icons.lisp），不在
      ;; 文本里 —— 所以这里量像素：「思考 · 」那条文本记录左边那 16 px 里要有墨。
      (let* ((records (transcript-text-records))
             (title (find-if (lambda (record) (search "思考 · " (first record))) records)))
        ;; 行首那个图标是**画**上去的一条输出记录（见 chat-icons.lisp），不在文本里 ——
        ;; 文本记录那棵树里找不到它，于是这一条查**输出历史**：那条记录的外接矩形应当是
        ;; 方框大小、就在「思考 · 」那条文本记录的左边，而且 y 与它同一行。
        ;;
        ;; 为什么不量镜像像素：文本记录的坐标是**输出历史坐标**（滚动量算在里面），过窗格
        ;; 原生变换会再减一次滚动，量到窗口外去（2026-10-17 实测：y 量成 1330，窗口只有
        ;; 1300）。记录之间比坐标是对的，跨到镜像要另找映射 —— 不值得，这一条查结构更准。
        (let* ((box eikonal.clim.base::+chat-icon-box+)
               (records '()))
          (labels ((walk (record)
                     (push record records)
                     (map nil #'walk (eikonal.clim:output-record-children record))))
            (walk (eikonal.clim:stream-output-history *transcript*)))
          (let ((icon (and title
                           (find-if (lambda (record)
                                      (multiple-value-bind (x1 y1 x2 y2)
                                          (eikonal.clim:bounding-rectangle* record)
                                        (and (<= (- box 4) (- x2 x1) (+ box 4))
                                             (<= (- box 4) (- y2 y1) (+ box 4))
                                             (<= x2 (second title))
                                             (>= x2 (- (second title) 40))
                                             (<= y1 (fifth title))
                                             (>= y2 (third title)))))
                                    records))))
            (check "行首真画着思考那个图标（输出历史里有一条方框大小的记录，就在标题左边）"
                   (not (null icon))
                   (if icon
                       (format nil "图标记录 ~a" (type-of icon))
                       (format nil "标题 x1=~a，历史里 ~a 条记录，没找到方框大小的那条"
                               (and title (second title)) (length records)))))))
      (check "折叠行不画最右端的箭头（用户 2026-10-15 去掉的）"
             (and summary-at
                  (null (position #\▸ text :start summary-end))
                  (null (position #\▾ text :start summary-end)))
             (format nil "整串里 ▸ 在 ~a、▾ 在 ~a"
                     (position #\▸ text) (position #\▾ text)))
      (let ((region (find m (gethash *transcript* eikonal.clim.base::*chat-folded-regions*)
                          :key (lambda (r)
                                 (eikonal.clim.base::chat-fold-item-key (first r))))))
        (when region
          (click-pane *transcript* 20 (round (+ (second region) (third region)) 2))
          (sleep 0.5)
           (check "点一下展开：标题那行也在，正文真画出来"
                  (search "隔离的思考正文" (transcript-text))))))))

;;; 6e) 助手写的正文（正式回答与中间叙述）都不带「dsh：」前缀（用户 2026-10-15 要的）
;;;
;;; 两者是同一对 role/kind（助手 + `:text`），只靠 `FINAL-P` 分。前缀只留给模型提问 /
;;; 报错 / 打断 / 系统消息那几种；助手的正文一律直接铺。这里各造一条看拼出来的屏文。

(let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
  (eikonal.chat:chat-append-message session :assistant "叙述正文：这句话不带前缀"
                                     :final-p nil)
  (eikonal.chat:chat-append-message session :assistant "正式回答正文：这句也不带前缀")
  ;; 用**整段重放**那条命令：不依赖会话当时是不是 :RUNNING（增量续画只在跑着时生效）。
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh-all))
  (sleep 0.8)
  (let ((text (transcript-text)))
    (check "中间叙述前面没有「dsh：」"
           (and (search "叙述正文：这句话不带前缀" text)
                (null (search "dsh：叙述正文" text)))
           (format nil "~s"
                   (let ((at (search "叙述正文" text)))
                     (and at (subseq text (max 0 (- at 8)) (+ at 20))))))
    (check "正式回答前面也没有「dsh：」"
           (and (search "正式回答正文：这句也不带前缀" text)
                (null (search "dsh：正式回答正文" text))))))

;;; 7c) 真鼠标那一路：事件从 port 进来（坐标要经过「屏幕 → 窗格」的变换，滚动跟着换算）。
;;;
;;; 上面那两次点的是**近路**：直接调 HANDLE-EVENT，坐标原样当窗格坐标用 —— 事件分发那一层
;;; 的坐标变换、以及「这一下到底落到哪块窗格」都没经过。用户点的却是后面这条。
(defparameter *transcript-clicks* 0
  "真事件落到对话区窗格上的次数（诊断用）。")

(defmethod eikonal.clim:handle-event :around
    ((pane eikonal.clim.base::chat-transcript-pane)
     (event eikonal.clim:pointer-button-press-event))
  (incf *transcript-clicks*)
  (call-next-method))

(let* ((regions (gethash *transcript* eikonal.clim.base::*chat-folded-regions*))
       (region (first regions)))
  (when region
    (destructuring-bind (item y1 y2) region
      (let* ((x 20)
             (y (round (+ y1 y2) 2))
             (port (eikonal.clim:find-port))
             (top (eikonal.clim:frame-top-level-sheet *climacs*))
             (before *transcript-clicks*))
        ;; 先钉成收着（这一步只走那条近路），点击之后必须变展开 —— 状态按**项**记
        ;; （一串过程内容记在串自己那格，单条消息记在它自己那格，见 §6c）。
        (eikonal.clim.base::set-chat-fold-item-expanded item nil)
        (multiple-value-bind (nx ny)
            (eikonal.clim:transform-position
             (eikonal.clim:sheet-native-transformation *transcript*) x y)
          (eikonal.clim:distribute-event
           port
           (make-instance 'eikonal.clim:pointer-button-press-event
                          :sheet top :x (round nx) :y (round ny)
                          :modifier-state 0
                          :pointer (eikonal.clim:port-pointer port)
                          :button eikonal.clim:+pointer-left-button+))
          (sleep 0.8)
          (check "真鼠标那一路：事件确实落到对话区窗格上"
                 (> *transcript-clicks* before)
                 (format nil "点击计数 ~d → ~d（窗格 (~d ~d) → 窗口 (~d ~d)）"
                         before *transcript-clicks* x y (round nx) (round ny)))
          (check "真鼠标那一路点思考框也能展开"
                 (eikonal.clim.base::chat-fold-item-expanded-p item)
                 (format nil "展开=~s（框区间 ~s）"
                         (eikonal.clim.base::chat-fold-item-expanded-p item)
                         (rest region))))))))

;;; 7d) **滚动之后**再点：真鼠标的坐标要经过「屏幕 → 窗格」的变换，滚动偏移也在里面。
;;;
;;; 面板里对话一长就要往下滚，这时用户点的坐标（窗口坐标）和区间（窗格内容坐标）差着
;;; 一个滚动偏移 —— 上面那条没滚，测不出这一层。
(when (plusp (length (gethash *transcript* eikonal.clim.base::*chat-folded-regions*)))
  ;; 先保证有内容可滚：没有就再塞几条。
  (let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
    (dotimes (i 12)
      (eikonal.chat:chat-append-message session :assistant
                                         (format nil "滚一滚 ~d" i)))
    (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
    (sleep 0.8))
  ;; 滚到「最后一个折叠框落在可视区中间」再点 —— 要的是**滚动偏移非零**，不是滚到底。
  ;; 原来一路往下滚 4000 像素（超了会被夹住，等于滚到底），底部那段是最后几条回答，
  ;; 框就被顶出可视区、挑不出 candidate；2026-10-17 起正式回答前面又空一行，回答更高，
  ;; 更挑不到。按最后一个框的 y1 定偏移，随内容长短自己走。
  (let* ((viewport (eikonal.clim:sheet-parent *transcript*))
         (viewport-height (eikonal.clim:bounding-rectangle-height viewport))
         (last-region (car (last (gethash *transcript*
                                          eikonal.clim.base::*chat-folded-regions*)))))
    (ignore-errors
      (eikonal.clim:scroll-extent
       *transcript* 0
       (max 0 (- (second last-region) (round viewport-height 2))))))
  (sleep 0.8)
  (let* ((viewport (eikonal.clim:sheet-parent *transcript*))
         (offset (nth-value 1 (eikonal.clim:untransform-position
                               (eikonal.clim:sheet-transformation *transcript*) 0 0)))
         (viewport-height (eikonal.clim:bounding-rectangle-height viewport))
         (regions (gethash *transcript* eikonal.clim.base::*chat-folded-regions*))
         ;; 挑一个**现在看得见**的框（区间与可视区有交集），点它的可见部分中间。
         (candidate
           (find-if (lambda (region)
                      (destructuring-bind (message y1 y2) region
                        (declare (ignore message))
                        (and (> y2 offset) (< y1 (+ offset viewport-height)))))
                    regions)))
    (check "滚过之后画面里还有思考框可点" (not (null candidate))
           (format nil "滚动偏移 ~a，可视高 ~a，框 ~s"
                   (round offset) (round viewport-height)
                   (mapcar #'rest regions)))
    (when candidate
      (destructuring-bind (item y1 y2) candidate
        (let* ((x 20)
               (y (round (/ (+ (max y1 offset) (min y2 (+ offset viewport-height))) 2)))
               (port (eikonal.clim:find-port))
               (top (eikonal.clim:frame-top-level-sheet *climacs*)))
          (eikonal.clim.base::set-chat-fold-item-expanded item nil)
          (multiple-value-bind (nx ny)
              (eikonal.clim:transform-position
               (eikonal.clim:sheet-native-transformation *transcript*) x y)
            (eikonal.clim:distribute-event
             port
             (make-instance 'eikonal.clim:pointer-button-press-event
                            :sheet top :x (round nx) :y (round ny)
                            :modifier-state 0
                            :pointer (eikonal.clim:port-pointer port)
                            :button eikonal.clim:+pointer-left-button+))
            (sleep 0.8)
            (check "滚过之后真鼠标点思考框也能展开"
                   (eikonal.clim.base::chat-fold-item-expanded-p item)
                   (format nil "展开=~s（点的是窗格 (~d ~d) → 窗口 (~d ~d)，框区间 ~s）"
                           (eikonal.clim.base::chat-fold-item-expanded-p item)
                           x y (round nx) (round ny) (list y1 y2)))))))))

;;; 7) 面板最下面那行状态：回合跑着是耗时，跑完是 token 用量与总时间
;;;
;;; 文字怎么算在无窗审计里（dev/audits/check-chat-status.lisp）；这里验的是它**画在输出框
;;; （上面那块）的最下面一行**（紧贴对话区的下缘、在输入框上面）、而且真画出了字。
(let ((status (eikonal.clim.base::frame-chat-status *climacs*))
      (transcript *transcript*)
      (input *input*))
  (check "底下那行状态是块真窗格、也挂上了"
         (and (typep status 'eikonal.clim:application-pane)
              (eikonal.clim:sheet-grafted-p status)))
  (let* ((status-rect (pane-rect status))
         (input-rect (pane-rect input))
         ;; 对话区外面那两层：viewport 是对话区真正的可视区，scroller 套在它外面。
         ;; 状态行该紧贴 **viewport** 的下缘（「输出框的最下面一行」）。**别拿
         ;; TRANSCRIPT 自己的矩形**：那是滚动内容的外接矩形，读者翻在上面时它会伸到
         ;; viewport 外面（滚动归属那条修好之后，探针跑到这里不一定在底部）。
         (viewport (eikonal.clim:sheet-parent transcript))
         (viewport-rect (pane-rect viewport)))
    (check "它在对话区下面、输入框上面（面板最下面那行）"
           (and (>= (second status-rect) (fourth viewport-rect))
                (<= (fourth status-rect) (second input-rect)))
           (format nil "viewport ~s，状态 ~s，输入 ~s"
                   viewport-rect status-rect input-rect))
    ;; **量 viewport 的下缘，别量 scroller 的**：横滚动条是 scroller 内部的子窗格，卡在
    ;; viewport 与 scroller 下缘之间，只把 viewport 往上压 12 像素 —— scroller 自己的矩形
    ;; 下缘一动不动。量 scroller 的话，有没有横条都「贴齐」，这条断言等于白测。
    (check "它紧贴输出框（viewport）的下缘 —— 中间没有横条、没有缝"
           (= (fourth viewport-rect) (second status-rect))
           (format nil "viewport ~s，状态 ~s" viewport-rect status-rect)))
  ;; 输入框上面那条**看得见的分隔线**：一块两像素高的灰条窗格，夹在状态行与输入框之间，
  ;; 整条真的有颜色（不是一块白底）。
  (let* ((separator (eikonal.clim.base::frame-chat-separator *climacs*))
         (separator-rect (and separator (pane-rect separator)))
         (status-rect (pane-rect status))
         (input-rect (pane-rect input)))
    (check "输入框上面那条分隔线是块真窗格、也挂上了"
           (and (typep separator 'eikonal.clim:application-pane)
                (eikonal.clim:sheet-grafted-p separator)))
    (check "它夹在状态行与输入框之间"
           (and separator-rect
                (>= (second separator-rect) (fourth status-rect))
                (<= (fourth separator-rect) (second input-rect)))
           (format nil "状态 ~s，线 ~s，输入 ~s" status-rect separator-rect input-rect))
    ;; 2 像素高的灰条落在半像素坐标上时，只有**一整行**是灰的（另一行跟白底混成
    ;; 50%），这是这个软件端口的取整，不是「线没画」。所以要求「至少有一整行 ≥ 90%
    ;; 有色」，不要求两行都满 —— 实际观感就是 dsh web 那条 0.5px 细线（这里 1px）。
    (check "整条线真的画出来了（至少一整行不是白底）"
           (and separator-rect
                (loop for y from (second separator-rect) below (fourth separator-rect)
                      maximize (inked-fraction (first separator-rect) y
                                               (third separator-rect) (1+ y))
                        into best
                      finally (return (>= best 0.9))))
           (format nil "最好的一行有色像素占比 ~,2f"
                   (if separator-rect
                       (loop for y from (second separator-rect) below (fourth separator-rect)
                             maximize (inked-fraction (first separator-rect) y
                                                      (third separator-rect) (1+ y)))
                       0))))
  ;; 到这儿当前会话可能还没跑过回合（那行就是空的）：没有就发一条，等它跑完。
  (let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
    (unless (plusp (length (eikonal.clim.base::chat-status-text session)))
      (eikonal.clim.base::send-chat-message *climacs* "status probe")
      (wait-until (lambda () (eq (eikonal.chat:chat-session-state session) :idle))
                  :seconds 15))
    (sleep 0.5)
    (let ((text (eikonal.clim.base::chat-status-text session))
          (rect (pane-rect status)))
      (check "跑完的回合：那行写着用时"
             (and (stringp text) (search "用时" text))
             (format nil "~s" text))
      (check "那行真画出了字（暗像素）"
             (plusp (apply #'dark-pixels-in rect))
             (format nil "~s" rect))
      (shoot *climacs* "/tmp/eikonal-panel-7.ppm" "面板最下面那行状态")
      ;; 「深度求索中」也在这同一行（对话区顶上那句旧的已经删了）。把会话临时摆成「跑着」
      ;; 的样子刷一次那行 —— 秒数是纯函数算的（见无窗审计），这里看它真画在底下。
      (let ((state (eikonal.chat:chat-session-state session))
            (started (eikonal.chat::chat-session-turn-started-at session)))
        (setf (eikonal.chat:chat-session-state session) :running
              (eikonal.chat::chat-session-turn-started-at session) (get-internal-real-time))
        (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
        (eikonal.clim:execute-frame-command
         *climacs* '(eikonal.clim.base::com-chat-refresh-status))
        (sleep 0.8)
        (check "跑着的时候那行写「深度求索中」"
               (search "深度求索中" (eikonal.clim.base::chat-status-text session))
               (format nil "~s" (eikonal.clim.base::chat-status-text session)))
        (let ((rect (pane-rect status)))
          (check "「深度求索中」画在最下面那一行（蓝色字）"
                 (plusp (apply #'blue-pixels-in rect))
                 (format nil "~s" rect))
          (check "运行行左边画了鲸鱼图标（图标那一小条有蓝色像素）"
                 (plusp (apply #'blue-pixels-in
                               (list (+ (first rect) 4) (+ (second rect) 4)
                                     (+ (first rect) 32) (- (fourth rect) 4))))
                 (format nil "~s" rect)))
        (shoot *climacs* "/tmp/eikonal-panel-8.ppm" "跑着时的状态行")
        ;; 还原成跑完的样子，别把状态留给后面的收尾。**顺手整段重画一次**：跑着与收尾的
        ;; 折叠切法不同（跑着时每条过程各占一行、先不并串，用户 2026-10-13），不重画的话
        ;; 下一节（7b 量记录条数）会拿跑着时那次的条数去跟收尾后并起来的条数比，白红一条。
        (setf (eikonal.chat:chat-session-state session) state
              (eikonal.chat::chat-session-turn-started-at session) started)
        (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
        (eikonal.clim:execute-frame-command
         *climacs* '(eikonal.clim.base::com-chat-refresh-status))
        (sleep 0.5)))))

;;; 7b) 并发重画不该把内容画成几份
;;;
;;; 面板是**整段重放**（先清，再按会话从头画一遍）：两个线程同时刷就会各画一份，屏上的
;;; 对话成倍（实测四个线程同时刷：2.7 千像素的对话变成 1.1 万 —— 同一段画了四遍）。
;;; 回合线程以前直接 redisplay，就是这么和命令循环那次撞上的；现在它排队请 frame 线程画，
;;; 并且面板那把锁兜底（见 REFRESH-CHAT-TRANSCRIPT 与 QUEUE-CHAT-REFRESH）。
(let* ((pane *transcript*)
       (history (eikonal.clim:stream-output-history pane))
       (before (length (eikonal.clim:output-record-children history))))
  (let ((threads '()))
    (dotimes (i 4)
      (push (bt:make-thread
             (lambda ()
               (ignore-errors (eikonal.clim.base::refresh-chat-transcript *climacs*)))
             :name (format nil "probe-race-~d" i))
            threads))
    (dolist (thread threads) (bt:join-thread thread)))
  (sleep 0.5)
  (let ((after (length (eikonal.clim:output-record-children
                        (eikonal.clim:stream-output-history pane)))))
    (check "四个线程同时重画面板，内容还是一份（不会画成几份）" (= before after)
           (format nil "输出记录 ~d → ~d 条" before after))))

;;; 8) 输入框历史：上下方向键像 bash 那样翻（见 CHAT 的 HISTORY.LISP 与 GUI 的
;;;    CHAT-INPUT-HISTORY）。
;;;
;;; 语义那一层在无窗审计里（dev/audits/check-chat-history.lisp 43 项）；这里验的是只有真
;;; 窗口才知道的那一段：按键真进了输入框那张命令表（`(:up)` / `(:down)` 覆盖了编辑区那套
;;; 「按显示行移动」，而编辑区不受影响）、输入框缓冲区真被换成历史那一条、光标落在行尾、
;;; 发送与换会话时复位。
(push-key #\r +cm+)
(sleep 1.5)
(check "历史那一段：C-M-R 进得了输入框" (input-focused-p))
;; 输入框里可能还留着上一节没发出去的「你好」（Escape 只是交回编辑器，不删字）：先清
;; 干净，好让这一节发出去的两条确实就是「第一条」「第二条」。
(eikonal.clim.base::chat-input-clear (input-buffer))
(eikonal.clim.base::chat-input-refresh *climacs*)
(sleep 0.5)
(let ((session (eikonal.clim.base::frame-chat-session *climacs*))
      (users-before 0))
  (type-string "第一条" 0.15)
  (push-key #\Return)
  (sleep 2)
  (type-string "第二条" 0.15)
  (push-key #\Return)
  (sleep 2)
  (flet ((user-messages ()
           (remove-if-not (lambda (m) (eq (eikonal.chat:chat-message-role m) :user))
                          (eikonal.chat:chat-session-messages session))))
    (setf users-before (length (user-messages)))
    (check "两条都发出去了（会话里最后两条用户消息就是它们）"
           (equal (mapcar #'eikonal.chat:chat-message-text (last (user-messages) 2))
                  '("第一条" "第二条"))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text (user-messages))))
    (check "发送之后输入框复位成空的" (string= "" (input-text))
           (format nil "~s" (input-text)))
    (push-key-name :up)
    (sleep 0.5)
    (check "按上：输入框显示最新那条" (string= "第二条" (input-text))
           (format nil "~s" (input-text)))
    (push-key-name :up)
    (sleep 0.5)
    (check "再按上：前一条" (string= "第一条" (input-text))
           (format nil "~s" (input-text)))
    (push-key-name :down)
    (sleep 0.5)
    (check "按下：回到最新那条" (string= "第二条" (input-text))
           (format nil "~s" (input-text)))
    (push-key-name :down)
    (sleep 0.5)
    (check "再按下：回到 draft（空）" (string= "" (input-text))
           (format nil "~s" (input-text)))
    ;; 光标在行尾：翻出来的那条上接着打字接在后面（bash 就是这样）。
    (push-key-name :up)
    (sleep 0.5)
    (type-string "X" 0.1)
    (sleep 0.5)
    (check "翻出来的那条上接着打字接在末尾（光标在行尾）"
           (string= "第二条X" (input-text)) (format nil "~s" (input-text)))
    ;; 改动只留工作副本：翻走再翻回来还看得见，会话里那条真正的消息不变。
    (push-key-name :up)
    (sleep 0.5)
    (push-key-name :down)
    (sleep 0.5)
    (check "改过的那条翻走再翻回来还看得见改动（工作副本）"
           (string= "第二条X" (input-text)) (format nil "~s" (input-text)))
    (check "翻历史没动会话里真正的用户消息（条数与正文都没变）"
           (and (= (length (user-messages)) users-before)
                (string= "第二条"
                         (eikonal.chat:chat-message-text (car (last (user-messages))))))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text (user-messages))))
    ;; draft 里写一半再翻上去、翻回来：内容还在。
    (push-key-name :down)
    (sleep 0.5)
    (type-string "半句草稿" 0.12)
    (sleep 0.5)
    (push-key-name :up)
    (sleep 0.5)
    (check "draft 里写一半按上：翻到最新那条（改过的那一份）"
           (string= "第二条X" (input-text)) (format nil "~s" (input-text)))
    (push-key-name :down)
    (sleep 0.5)
    (check "再按回来：draft 一字不改" (string= "半句草稿" (input-text))
           (format nil "~s" (input-text)))
    (shoot *climacs* "/tmp/eikonal-panel-9.ppm" "输入框里翻历史")
    (push-key #\Escape)
    (sleep 0.8)))

;;; ---------------------------------------------------------------------------
;;; 9) 长消息默认略缩：长工具结果 / 长思考默认只画一行摘要，点一下展开；C-x t 全部展开/收起
;;; ---------------------------------------------------------------------------
;;;
;;; 起因是用户实测：那条 288 条消息、47 万字符的会话，启动慢的根因不是读盘（读回只要
;;; 0.004 秒），而是面板**逐条建输出记录**。面板每次刷新都是整段重画
;;; （DISPLAY-CHAT-TRANSCRIPT 从头 `dolist` 一遍），所以每来一条新消息都要重排全部消息 ——
;;; 折叠之后默认只画摘要行，这一笔成本必须跟着降下来。这一节造一条很长的工具结果与一段
;;; 很长的思考（两者都属要折的过程噪音），断言默认画的是摘要行（区间与内容高度都远小于
;;; 全文），并量折叠前/后整段重画的耗时与输出记录数。
;;;
;;; **中间叙述不折、也不进折叠框**（用户 2026-10-15 要的）：这里另摆一条叙述，断言它没有
;;; 略缩区间、正文整段在面板上（要折的是思考 / 工具调用 / 工具结果，不再包括它）。

(defun count-output-records (record)
  "递归数一棵输出记录树里的记录条数（叶子的文本记录也算）。

顶层 `OUTPUT-RECORD-CHILDREN` 数不出折叠的差别：折着与展开都只是**一条**消息记录，多出来
的全在它里面。要看清「默认没排全文」，得连里面的文本记录一起数。"
  (let ((children (ignore-errors (eikonal.clim:output-record-children record))))
    (if children
        (1+ (reduce #'+ children :key #'count-output-records))
        1)))

(defun transcript-record-count ()
  "面板输出历史里的输出记录总数（整段重画一次之后的读数）。"
  (count-output-records (eikonal.clim:stream-output-history *transcript*)))

(defun transcript-content-height ()
  "面板输出历史的外接矩形高度 —— 排出来的内容总高（折叠省下的就是它）。"
  (eikonal.clim:bounding-rectangle-height
   (eikonal.clim:stream-output-history *transcript*)))

(defun transcript-replay-ms ()
  "让面板整段重画一次，返回毫秒（面板每次刷新都是整段重画，这就是「每来一条新消息」那一笔）。"
  (let ((start (get-internal-real-time)))
    (eikonal.clim.base::refresh-chat-transcript *climacs*)
    (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)))

(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       ;; 相邻的要折项会并成一个框，就不再各有一个区间。所以各用一条**正式回答**隔开，
       ;; 让它们各自成一项（单独一条要折的东西仍不包成列表）。
       (sep1 (eikonal.chat:chat-append-message
              session :assistant "分隔：一条正式回答（长消息那一节之一）"))
       (long-tool (eikonal.chat:chat-append-message
                   session :assistant
                   (with-output-to-string (out)
                     (dotimes (i 300)
                       (format out "工具输出第 ~d 行：这一行是一段很长的工具结果，用来验证默认只画一行。~%" i)))
                   :kind :tool-result))
       (sep2 (eikonal.chat:chat-append-message
              session :assistant "分隔：一条正式回答（长消息那一节之二）"))
       (long-reason (eikonal.chat:chat-append-message
                     session :assistant
                     (with-output-to-string (out)
                       (dotimes (i 600)
                         (format out "思考第 ~d 行：这一行是一段很长的思考，用来验证默认只画一行。~%" i)))
                     :kind :reasoning))
       (sep3 (eikonal.chat:chat-append-message
              session :assistant "分隔：一条正式回答（长消息那一节之三）"))
       (long-text (eikonal.chat:chat-append-message
                   session :assistant
                   (with-output-to-string (out)
                     (dotimes (i 20)
                       (format out "叙述第 ~d 行：中间叙述不折、整段铺开。~%" i)))
                   :kind :text
                   ;; 中间叙述：用户 2026-10-15 要「不折叠，也不放进折叠框」。
                   :final-p nil)))
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
  (sleep 1)
  (flet ((region-of (m)
           (find m (gethash *transcript* eikonal.clim.base::*chat-folded-regions*)
                 :key #'first))
         (region-height (r) (and r (- (third r) (second r)))))
    (let ((tool-region (region-of long-tool))
          (reason-region (region-of long-reason))
          (text-region (region-of long-text)))
      (check "很长的工具结果与很长的思考默认都折（判据说折）"
             (and (eikonal.chat:chat-message-default-fold-p long-tool)
                  (eikonal.chat:chat-message-default-fold-p long-reason)))
      (check "中间叙述不折、也不进折叠框：判据说不折、面板上也真没有它的略缩框，正文整段在"
             (and (not (eikonal.chat:chat-message-default-fold-p long-text))
                  (null text-region)
                  (search "叙述第 0 行" (transcript-text))
                  (search "叙述第 19 行" (transcript-text)))
             (format nil "叙述区间 ~s" text-region))
      (check "重画之后两个要折的长消息都画成了略缩框（区间记下来了）"
             (and tool-region reason-region)
             (format nil "~s" (mapcar #'rest (remove nil (list tool-region reason-region)))))
      (check "略缩框只有一行摘要那么高（默认没排全文）"
             (and tool-region reason-region
                  (< (region-height tool-region) 200)
                  (< (region-height reason-region) 200))
             (format nil "工具 ~a 像素、思考 ~a 像素"
                     (region-height tool-region) (region-height reason-region)))
      (let ((folded-ms (transcript-replay-ms))
            (folded-records (transcript-record-count))
            (folded-height (transcript-content-height)))
        (sleep 0.3)
        ;; 点一下长工具结果那一行摘要 → 展开
        (when tool-region
          (click-pane *transcript* 20
                      (round (+ (second tool-region) (third tool-region)) 2))
          (sleep 0.6)
          (check "点一下长工具结果的摘要行就展开"
                 (eikonal.clim.base::chat-message-expanded-p long-tool))
          (let ((expanded (region-of long-tool)))
            (check "展开之后那个框高得多（全文真画出来了）"
                   (and expanded
                        (> (region-height expanded)
                           (* 5 (region-height tool-region))))
                   (format nil "略缩 ~a → 展开 ~a"
                           (region-height tool-region) (region-height expanded))))
          (click-pane *transcript* 20
                      (round (+ (second tool-region) (third tool-region)) 2))
          (sleep 0.5)
          (check "再点一下收回" (not (eikonal.clim.base::chat-message-expanded-p long-tool))))
        ;; C-x t：全部展开 / 全部收起（现在连过程串里面每一条都一起翻）
        (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-toggle-folded))
        (sleep 0.8)
        (let ((foldable (eikonal.clim.base::foldable-messages session))
              (groups (eikonal.clim.base::foldable-groups session)))
          (check "C-x t 全部展开：这一批（含思考）都展开了，过程串也一并打开"
                 (and foldable
                      (every #'eikonal.clim.base::chat-message-expanded-p foldable)
                      (every #'eikonal.clim.base::chat-group-expanded-p groups))
                 (format nil "~d 条要折的、~d 个过程串" (length foldable) (length groups)))
          (check "长工具结果与长思考都在这一批里；中间叙述不在（它本来就不折）"
                 (and (member long-tool foldable :test #'eq)
                      (member long-reason foldable :test #'eq)
                      (not (member long-text foldable :test #'eq)))))
        (let ((expanded-ms (transcript-replay-ms))
              (expanded-records (transcript-record-count))
              (expanded-height (transcript-content-height)))
          (sleep 0.3)
          (check "全部展开后整段重画的成本明显高于折着（内容高度涨一大截）"
                 (> expanded-height (* 10 folded-height))
                 (format nil "折着：高 ~a / ~a 条输出记录 / ~a ms；全展开：高 ~a / ~a 条 / ~a ms"
                         folded-height folded-records folded-ms
                         expanded-height expanded-records expanded-ms))
          (format t "~&@@@ 折叠前后整段重画实测：折着 ~a ms（~a 条输出记录、内容高 ~a）；全展开 ~a ms（~a 条、高 ~a）~%"
                  folded-ms folded-records folded-height
                  expanded-ms expanded-records expanded-height)
          (shoot *climacs* "/tmp/eikonal-panel-10.ppm" "长消息全部展开")
          ;; 收回去，给后面的收尾一个干净状态，并验「再按一下全收起」。
          (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-toggle-folded))
          (sleep 0.8)
          (check "C-x t 再按一下全部收起"
                 (and (not (some #'eikonal.clim.base::chat-message-expanded-p
                                 (eikonal.clim.base::foldable-messages session)))
                      (not (some #'eikonal.clim.base::chat-group-expanded-p
                                 (eikonal.clim.base::foldable-groups session))))))
        ;; 思考框那套的区间照旧记着：长消息接进来没把它带坏。**按项找**（相邻的两条思考
        ;; 并成一个框，所以「每条思考各有一个区间」不再成立，见 §6c）。
        (check "收起之后思考框那套的区间照旧记着（思考那套回归没被长消息带坏）"
               (let ((regions (gethash *transcript* eikonal.clim.base::*chat-folded-regions*)))
                 (every (lambda (m)
                          (find-if (lambda (region)
                                     (let ((item (first region)))
                                       (if (consp item)
                                           (member m item :test #'eq)
                                           (eq m item))))
                                   regions))
                        (eikonal.clim.base::reasoning-messages session))))))))

;;; ---------------------------------------------------------------------------
;;; 10) 开新对话：命令给当前标签页的锚点换一条干净会话（M-x 里叫 "Start a new chat"）
;;; ---------------------------------------------------------------------------

(let* ((frame *climacs*)
       (anchor (eikonal.clim.base::buffer-anchor
                (eikonal.clim.base::editor-page-buffer frame)))
       (old (eikonal.clim.base::frame-chat-session frame)))
  ;; M-x 真正查的就是这张表（见 EXTENDED-COMMAND.LISP：`(frame:applicable-command-table)`），
  ;; 先在活窗口里按它的两条找法各验一次「找得到」，再执行命令。
  (let ((table (eikonal.esclados.frame:find-applicable-command-table frame)))
    (check "M-x 的适用命令表里按显示名找得到 \"Start a new chat\""
           (eq (eikonal.clim.base::find-command-by-name "Start a new chat" table)
               'eikonal.clim.base::com-new-chat))
    (check "M-x 的适用命令表里按符号名 new-chat 也找得到"
           (eq (eikonal.clim.base::find-command-by-name "new-chat" table)
               'eikonal.clim.base::com-new-chat)))
  (eikonal.clim:execute-frame-command frame '(eikonal.clim.base::com-new-chat))
  (sleep 0.5)
  (let ((new (eikonal.clim.base::frame-chat-session frame)))
    (check "开新对话给的是另一条会话，而且是干净的（没有消息）"
           (and new (not (eq new old))
                (null (eikonal.chat:chat-session-messages new)))
           (format nil "old=~a new=~a" old new))
    (check "新会话就是这个锚点的当前会话"
           (eq new (eikonal.chat:find-chat-session anchor)))
    (check "旧会话没有被删（消息还在，照常落盘）"
           (and (member old (eikonal.chat:all-chat-sessions) :test #'eq)
                (plusp (length (eikonal.chat:chat-session-messages old)))))
    (eikonal.clim:execute-frame-command frame '(eikonal.clim.base::com-chat-refresh))))

;;; ---------------------------------------------------------------------------
;;; 11) C-c C-c 打断回合：命令在活窗口的适用表里，没有回合时执行它不报错
;;; ---------------------------------------------------------------------------
;;;
;;; 真按 C-c C-c（合成按键）与真跑一个回合时打断都要真模型或更复杂的夹具，这里只钉住
;;; 「命令找得到、活窗口里执行不炸」—— 按键解析那一段由无窗审计逐张表验（含编辑区的
;;; fundamental-table 与输入框的 chat-input-table）。

(let* ((frame *climacs*)
       (table (eikonal.esclados.frame:find-applicable-command-table frame)))
  (check "M-x 的适用命令表里按显示名找得到 \"Interrupt the running turn\""
         (eq (eikonal.clim.base::find-command-by-name "Interrupt the running turn" table)
             'eikonal.clim.base::com-chat-interrupt))
  (check "M-x 的适用命令表里按符号名 chat-interrupt 也找得到"
         (eq (eikonal.clim.base::find-command-by-name "chat-interrupt" table)
             'eikonal.clim.base::com-chat-interrupt))
  (eikonal.clim:execute-frame-command frame '(eikonal.clim.base::com-chat-interrupt))
  (sleep 0.2)
  (check "没有回合在跑时执行打断命令不报错、状态也没变"
         (eq (eikonal.chat:chat-session-state (eikonal.clim.base::frame-chat-session frame))
             :idle)
         (format nil "state=~s"
                 (eikonal.chat:chat-session-state
                  (eikonal.clim.base::frame-chat-session frame)))))

;;; ---------------------------------------------------------------------------
;;; 12) 你发的那条：靠右显示 + 发送时间在正文下面 + 外面一圈浅蓝框
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-15 要的靠右；2026-10-16 又要求**不写「你」、时间放内容下面**，再要求
;;; 「我输入的内容用浅蓝色框住」。这里直接往当前会话里追一条**时间戳固定**的用户消息与一条
;;; 助手正文（不走回合），重画之后按文本输出记录的矩形量位置：你的正文块的**右沿**贴着面板
;;; 右边（留一档边距），助手正文作对照 —— 它仍靠左。时间那行只写 `HH:MM`、按矩形 y 量在正
;;; 文**下面**，字符串里不再有「你」；浅蓝框另数像素（框是另画的，不在文本记录树里）。
;;;
;;; 为什么按矩形量：这一条问的就是「画在哪儿」，而矩形是绘制层给出的事实；只查字符串
;;; 出没出现证明不了靠右、也证明不了时间在下面。

(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (stamp (encode-universal-time 0 45 9 1 1 2024))
       (mine "靠右这一条"))
  (eikonal.chat:chat-append session
                            (eikonal.chat:make-chat-message :user mine :timestamp stamp))
  (eikonal.chat:chat-append session
                            (eikonal.chat:make-chat-message :assistant "左边那条作对照"))
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
  (sleep 0.8)
  (let* ((records (transcript-text-records))
         (width (eikonal.clim:bounding-rectangle-width *transcript*))
         (body (find-if (lambda (record) (search mine (first record))) records))
         (time-line (find-if (lambda (record) (search "09:45" (first record)))
                             records))
         (reply (find-if (lambda (record) (search "左边那条作对照" (first record)))
                         records)))
    (check "你的消息**靠右**画：右沿贴到面板右边（留一档边距）"
           (and body (>= (fourth body) (- width 80)))
           (format nil "面板宽 ~a；你的正文 x=(~a ~a)" width (second body) (fourth body)))
    (check "发送时间只写 `09:45`（不带「你」）、贴右、且在**正文下面**"
           (and time-line
                (not (search "你" (first time-line)))
                (>= (fourth time-line) (- width 80))
                ;; 「在下面」按矩形量：时间那行的顶在正文那行的顶**之下**（y 向下增），
                ;; 比按 records 的下标稳 —— 一条 format 会被拆成几段文本记录。
                (> (third time-line) (third body)))
           (format nil "~s  y: 正文 ~a / 时间 ~a；右沿 ~a/~a"
                   (and time-line (first time-line))
                   (and body (third body)) (and time-line (third time-line))
                   (and body (fourth body)) (and time-line (fourth time-line))))
    (check "助手正文仍靠左（作对照：它的右沿明显不贴面板右边）"
           (and reply
                (< (fourth reply) (- width 80))
                (> (fourth body) (fourth reply)))
           (format nil "面板宽 ~a；助手正文 x=(~a ~a)" width (second reply) (fourth reply)))))

;;; 用户 2026-10-16 又要「我输入的内容用浅蓝色框住」。框是一条**自己的顶层输出记录**
;;; （`WITH-OUTPUT-TO-OUTPUT-RECORD` + `STREAM-ADD-OUTPUT-RECORD`，见 chat.lisp 的
;;; CHAT-DRAW-USER-MESSAGE-BOX），不套在正文外面（理由见 CHAT-DRAW-USER-MESSAGE），所以在
;;; **文本**记录那棵树里看不到它 —— 但它在输出历史里（那正是它能在滚动/重放后活下来的
;;; 原因）。这里验两件事：直接数**像素**（框真画在镜像上），再验**框是输出历史里的一条
;;; 非文本顶层记录**（框能在滚动后重画，2026-10-16 用户报「没有蓝色框」的根因就是原来那条
;;; 直接 DRAW-* 的墨不进输出历史）。像素那段：+CHAT-USER-MESSAGE-BORDER-INK+ 那一档浅蓝，
;;; 那 1 像素宽的边线落在分数坐标上、跟白底各混一半，实测最常见的是 (204 226 247)
;;; （全色 (153 199 240) 与白各半）；取这段混合色，并要 G 明显高于 R 一档，把链接 / 高亮
;;; 那种纯蓝的抗锯齿过渡挡在外面。

(let* ((image (mirror-image *climacs*))
       (array (and image (climi::pattern-array image)))
       (iw (and image (climi::pattern-width image)))
       (ih (and image (climi::pattern-height image)))
       (count 0))
  (when (and array iw ih)
    (dotimes (y ih)
      (dotimes (x iw)
        (let* ((pixel (aref array y x))
               (r (ldb (byte 8 16) pixel))
               (g (ldb (byte 8 8) pixel))
               (b (ldb (byte 8 0) pixel)))
          (when (and (<= 175 r 215) (<= 210 g 235) (<= 242 b 252)
                     (>= (- g r) 8))
            (incf count))))))
  (check "你自己那条外面真画出了浅蓝框（整幅镜像里数得到那一圈浅蓝像素）"
         (>= count 50)
         (format nil "浅蓝像素 ~a 个（镜像 ~a x ~a）" count iw ih)))

;; 框是输出历史里的一条**非文本**顶层记录：不是文本记录（TEXT-DISPLAYED-OUTPUT-RECORD-P），
;; 但外接矩形是那一条消息的框（宽 ≥ 100、高 ≥ 20）。有它才算「框进了输出历史」。
(let ((box (find-if (lambda (record)
                      (and (not (eikonal.clim:text-displayed-output-record-p record))
                           (>= (eikonal.clim:bounding-rectangle-width record) 100)
                           (>= (eikonal.clim:bounding-rectangle-height record) 20)))
                    (eikonal.clim:output-record-children
                     (eikonal.clim:stream-output-history *transcript*)))))
  (check "浅蓝框是输出历史里的一条非文本顶层记录（滚动/重放后还能画回来）"
         (not (null box))
         (format nil "框记录 ~s，矩形 ~s"
                 (and box (class-name (class-of box)))
                 (and box (multiple-value-list
                           (eikonal.clim:bounding-rectangle* box))))))

;;; ---------------------------------------------------------------------------
;;; 13) 折叠行与助手正文之间空一行（用户 2026-10-16 与 2026-10-17 要的）
;;; ---------------------------------------------------------------------------
;;;
;;; 折叠行彼此之间本来就隔着一行（折叠行自身带的那道上边距），可折叠行**下面**紧接助手的
;;; 中间叙述 / 正式回答时一点缝都没有。这一节造「折叠项 → 中间叙述 → 折叠项 → 正式回答
;;; → 中间叙述 → 正式回答」，按文本输出记录的矩形量：折叠行下面那道缝至少半个行高；并且
;;; **只补这一侧** —— 正文下面接折叠行的那道间隔来自折叠行自己的上边距，不该被加成两行。
;;;
;;; 2026-10-17 补的那条（用户：「最后总结句前面也要有空格」）：**回合最后那段正文**
;;; （正式回答）前面也空一行，哪怕上一项是助手自己的中间叙述 —— 那两段都是不折的正文，
;;; 原来紧紧连着，收尾那句总结像挂在上一条说明的尾巴上。
;;;
;;; 为什么按矩形量：这是「隔了多高」的问题，字符串里看不出来（空行本身是个空文本记录）。

(let* ((session (eikonal.clim.base::frame-chat-session *climacs*)))
  (eikonal.chat:chat-append-message
   session :assistant "间隔甲：一条折叠的工具结果。" :kind :tool-result)
  (eikonal.chat:chat-append-message
   session :assistant "间隔乙：中间叙述不折。" :kind :text :final-p nil)
  (eikonal.chat:chat-append-message
   session :assistant "间隔丙：一条折叠的思考。" :kind :reasoning)
  (eikonal.chat:chat-append-message
   session :assistant "间隔丁：正式回答不折。" :kind :text :final-p t)
  (eikonal.chat:chat-append-message
   session :assistant "间隔戊：回答之后又一句中间叙述。" :kind :text :final-p nil)
  (eikonal.chat:chat-append-message
   session :assistant "间隔己：回合最后那段正文。" :kind :text :final-p t)
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh))
  (sleep 0.8)
  (let* ((records (transcript-text-records))
         (row (lambda (needle)
                (find-if (lambda (record) (search needle (first record))) records)))
         (fold-a (funcall row "间隔甲"))
         (narration (funcall row "间隔乙"))
         (fold-b (funcall row "间隔丙"))
         (final (funcall row "间隔丁"))
         (narration-2 (funcall row "间隔戊"))
         (final-2 (funcall row "间隔己"))
         (fold-to-narration (and fold-a narration
                                 (- (third narration) (fifth fold-a))))
         (narration-to-fold (and narration fold-b
                                 (- (third fold-b) (fifth narration))))
         (fold-to-final (and fold-b final
                             (- (third final) (fifth fold-b))))
         (narration-to-final (and narration-2 final-2
                                  (- (third final-2) (fifth narration-2))))
         (line-height (and narration (- (fifth narration) (third narration)))))
    (check "折叠行下面接**中间叙述**：空出了一档行高（不是粘在一起）"
           (and fold-to-narration line-height
                (> fold-to-narration (* 0.6 line-height)))
           (format nil "折叠→叙述 ~a 像素，行高 ~a" fold-to-narration line-height))
    (check "折叠行下面接**正式回答**：同样空出一档行高"
           (and fold-to-final line-height
                (> fold-to-final (* 0.6 line-height)))
           (format nil "折叠→回答 ~a 像素，行高 ~a" fold-to-final line-height))
    (check "**回合最后那段正文**（正式回答）前面也空一行，哪怕上一项是中间叙述"
           (and narration-to-final line-height
                (> narration-to-final (* 0.6 line-height)))
           (format nil "叙述→回答 ~a 像素，行高 ~a" narration-to-final line-height))
    (check "只补**折叠行 → 正文**这一侧：正文下面接折叠行那道间隔没被加成两行"
           (and fold-to-narration narration-to-fold
                (> fold-to-narration narration-to-fold))
           (format nil "折叠→叙述 ~a，叙述→折叠 ~a" fold-to-narration narration-to-fold))))

;;; ---------------------------------------------------------------------------
;;; 14) 对话显示区域离面板左右边沿各留一档
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-16 要「面板显示区域离左右边界稍微留一点距离」。做法是给对话窗格一条
;;; TEXT-MARGINS（见 +CHAT-TRANSCRIPT-SIDE-MARGIN+，左右各一档；右边另有
;;; +CHAT-TRANSCRIPT-RIGHT-INK-SLACK+ 一档墨外溢余量，见 §8 2026-10-16「正式回答撞右边」）。
;;; 这里按文本输出记录的矩形与窗格宽度量：最左的 x1 要真让开一档，**可见的**最右 x2 不许顶到
;;; 窗格右沿（右边那档 slack 是让多段 run 探出的墨吃在里面的，可见边界仍是 side-margin），
;;; 页宽正好比窗格窄「左 + 右（side + slack）」。
;;;
;;; 为什么按矩形量：这是「画在哪儿」的问题，字符串里看不出来；页宽那一条顺手钉住
;;; CHAT-PAGE-RIGHT-EDGE 取的确实是页区右沿 —— 第 12 节那些靠右的东西都拿它当基准。
;;;
;;; 用的还是前面那些消息（第 12、13 节造的都在当前帧里），不必再动会话。

(let* ((records (transcript-text-records))
       (width (eikonal.clim:bounding-rectangle-width *transcript*))
       (margin eikonal.clim.base::+chat-transcript-side-margin+)
       (slack eikonal.clim.base::+chat-transcript-right-ink-slack+)
       (left (reduce #'min records :key #'second :initial-value width))
       (right (reduce #'max records :key #'fourth :initial-value 0))
       (page (ignore-errors
              (eikonal.clim.extensions:stream-line-width *transcript*))))
  (check "对话正文左边真让开了一档（最左的文本 x1 就在边距上）"
         (>= left (- margin 4))
         (format nil "页面最左 x1=~a，边距 ~a，窗格宽 ~a" left margin width))
  (check "对话正文右边留着那一档（最右的文本 x2 没顶到窗格右沿）"
         (and (plusp right) (<= right (- width margin)))
         (format nil "页面最右 x2=~a，窗格宽 ~a，可见边距 ~a" right width margin))
  (check "页宽正好比窗格窄「左 + 右（side + slack）」（两档都生效了）"
         (and page (numberp page)
              (<= (abs (- page (- width (* 2 margin) slack))) 2))
         (format nil "页宽 ~a，窗格宽 ~a，边距 ~a，右余量 ~a" page width margin slack)))

;;; ---------------------------------------------------------------------------
;;; 15) 多段 run 的行（行内代码 / 链接）不会探出**可见的**右边距
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-16 报「正式回答和右边边界撞上了」。查下来是 CLIM 逐输出记录换行：
;;; 一行里带行内代码 / 链接这种多段 run 时，最后一段的墨会探出页区右沿约 8 像素
;;;（单段纯文本不探）。右边因此加了 +CHAT-TRANSCRIPT-RIGHT-INK-SLACK+ 一档（见 chat.lisp
;;; 上的长注释）：页区右沿提前，探出来的墨吃在余量里，**可见的最右墨**仍落在离窗格
;;; SIDE-MARGIN 以内。这一节真塞进这种内容，按记录矩形量最右的 x2 不许超过
;;; WIDTH - SIDE-MARGIN（旧行为下这条会红：实测最右到 1592，阈值 1584）。

(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (inline (concatenate 'string
                            "看看行内代码 "
                            (with-output-to-string (o)
                              (dotimes (i 40)
                                (write-string "`some/path/to/a/file.lisp` " o)))
                            "完"))
       (link (concatenate 'string
                          "见这个链接 "
                          (with-output-to-string (o)
                            (dotimes (i 10)
                              (write-string "https://example.com/a/very/long/path/no/spaces " o))))))
  (eikonal.chat:chat-append-message session :assistant inline :kind :text)
  (eikonal.chat:chat-append-message session :assistant link :kind :text)
  (eikonal.clim.base::refresh-chat-transcript *climacs*)
  (sleep 1)
  (let* ((records (transcript-text-records))
         (width (eikonal.clim:bounding-rectangle-width *transcript*))
         (margin eikonal.clim.base::+chat-transcript-side-margin+)
         (right (reduce #'max records :key #'fourth :initial-value 0)))
    (check "带行内代码/链接的多段行没探出可见的右边距（没撞到窗格右沿）"
           (and (plusp right) (<= right (- width margin)))
           (format nil "最右 x2=~a，窗格宽 ~a，可见边距 ~a" right width margin))))

;; 最后留一张整幅镜像，给「图标是不是 dsh web 那套」这种要**看**的事情用（路径放在
;; checkout 的 snapshots/ 里：本会话沙箱只允许写 checkout，写上一级的 _icon-cmp/ 会
;; 报 Read-only file system，探针就在收尾那一步挂掉、看起来像别处坏了）。
(shoot *climacs* (namestring (merge-pathnames "../snapshots/panel-final.ppm"
                                              *load-truename*))
       "最终面板")

(format t "~&@@@ 通过 ~a，失败数 = ~a~%" *checks* *failures*)
(format t "~&@@@ PROBE-DONE~%")
(finish-output)
(uiop:quit 0)
