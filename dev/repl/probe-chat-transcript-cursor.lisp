;;; 输出面板上的光标：真开一个离屏窗口，聚焦面板、上下移动、Tab 翻折叠框、Escape 回输入框。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-transcript-cursor.lisp
;;;
;;; 用户 2026-10-19 要的：「目前光标只能在输入框，我希望光标能放到输出面板上移动；当光标
;;; 移动到折叠框的时候可以按 Tab 展开。」
;;;
;;; 这条路上只有真窗口能证明的事：
;;;
;;;   1. 焦点确实交给面板：CHAT-TRANSCRIPT-ACTIVE 为真、输入框不再收字、适用的命令表换成
;;;      CHAT-TRANSCRIPT-TABLE（输入框直接亮着的那块光标也要灭），左边距里真画出一根蓝条；
;;;   2. 每画完一项都记下了区间（KEY ITEM Y1 Y2），上下键是**按行**走，y 真的变大/变小；
;;;   3. Tab 用光标 y 撞 *CHAT-FOLDED-REGIONS*：停在折叠行上时那一项展开（区间变高），
;;;      再按一次收回；
;;;   4. Escape 回输入框（焦点、命令表、光标都交回去）。
;;;
;;; 状态与摘要那套的无窗审计在 dev/audits/check-chat-fold.lisp；鼠标点框那套在
;;; dev/repl/probe-chat-panel.lisp。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-transcript-cursor-probe/")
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

(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "transcript cursor probe")
(check "编辑器窗口起来了"
       (wait-until (lambda ()
                     (and (typep *climacs* 'eikonal.clim:application-frame)
                          (eikonal.clim.base::frame-chat-transcript *climacs*)))
                   :seconds 30))
(sleep 3)

(defparameter *transcript* (eikonal.clim.base::frame-chat-transcript *climacs*))
(defparameter *input* (eikonal.clim.base::frame-chat-input *climacs*))

(defun push-key-name (name &optional (modifier-state 0))
  "合成一次只有键名的按键（箭头键走这条）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *climacs*)
                  :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name name
                  :key-character nil)))

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *climacs*)
                  :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun click-pane (pane x y)
  "在 PANE 的 (X, Y)（**窗格坐标**）上合成一次左键按下（同 probe-chat-panel）。"
  (multiple-value-bind (nx ny)
      (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation pane) x y)
    (eikonal.clim:handle-event
     pane (make-instance 'eikonal.clim:pointer-button-press-event
                         :sheet pane :x (round nx) :y (round ny) :modifier-state 0
                         :pointer (eikonal.clim:port-pointer (eikonal.clim:find-port))
                         :button eikonal.clim:+pointer-left-button+))))

(defun cursor ()
  "面板光标的 (消息正文 KEY 行号 列号 X Y 行高)；调试输出里不打印整个消息对象。"
  (multiple-value-bind (x y h)
      (eikonal.clim.base::chat-transcript-cursor-position *transcript* *climacs*)
    (let ((key (eikonal.clim.base::frame-chat-transcript-cursor-key *climacs*)))
      (list (and key (ignore-errors (eikonal.chat:chat-message-text key)))
            (eikonal.clim.base::frame-chat-transcript-cursor-key *climacs*)
            (eikonal.clim.base::frame-chat-transcript-cursor-line *climacs*)
            (eikonal.clim.base::frame-chat-transcript-cursor-column *climacs*)
            x y h))))

(defun cursor-key () (second (cursor)))
(defun cursor-line () (third (cursor)))
(defun cursor-column () (fourth (cursor)))
(defun cursor-x () (fifth (cursor)))
(defun cursor-y () (sixth (cursor)))

;;; ---------------------------------------------------------------------------
;;; 面板左边距里那根蓝色光标（看像素）
;;; ---------------------------------------------------------------------------

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.mcclim.render:image-mirror-image mirror))))

(defun pane-rect (pane)
  "PANE 在窗口坐标里的矩形 (x1 y1 x2 y2)。"
  (multiple-value-bind (x y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) 0 0)
    (list (round x) (round y)
          (round (+ x (eikonal.clim:bounding-rectangle-width pane)))
          (round (+ y (eikonal.clim:bounding-rectangle-height pane))))))

(defun blue-pixels-in (x1 y1 x2 y2)
  "窗口坐标那块矩形里的**深蓝**像素个数（光标色 0.28/0.47/1.00；浅蓝填充不算）。"
  (let* ((image (mirror-image *climacs*))
         (array (and image (climi::pattern-array image)))
         (w (and image (climi::pattern-width image)))
         (h (and image (climi::pattern-height image)))
         (count 0))
    (when array
      (loop for y from (max 0 y1) below (min h y2)
            do (loop for x from (max 0 x1) below (min w x2)
                     do (let ((pixel (aref array y x)))
                          (when (and (> (ldb (byte 8 0) pixel) 200)
                                     (> (- (ldb (byte 8 0) pixel)
                                           (ldb (byte 8 16) pixel))
                                        100))
                            (incf count))))))
    count))

(defun transcript-blue ()
  "对话区里的**深蓝**像素数（光标色 0.28/0.47/1.00；浅蓝填充不算）。

2026-10-19 之前光标画在页区左边的 16 像素留白里，这条数的是左边距；现在光标落在正文
的字与字之间（用户要的「不要只能在行首」），所以数整块对话区 —— 别处没有这个深蓝
（用户消息的浅蓝底、链接的 +BLUE+ 与它都不同色）。"
  (destructuring-bind (x1 y1 x2 y2) (pane-rect *transcript*)
    (blue-pixels-in x1 y1 x2 y2)))

(defun blue-near-cursor ()
  "光标那根竖条附近（左右各 6 像素、整行高）的深蓝像素数 —— 证明光标真画在算出来的 x 上。"
  (destructuring-bind (x y h) (multiple-value-list
                               (eikonal.clim.base::chat-transcript-cursor-position
                                *transcript* *climacs*))
    (destructuring-bind (px py px2 py2) (pane-rect *transcript*)
      (declare (ignore px2 py2))
      (blue-pixels-in (+ px (round x) -6) (+ py (round y))
                      (+ px (round x) 7) (+ py (round y) (round h))))))

;;; ---------------------------------------------------------------------------
;;; 造一段有折叠框的对话（会话不登记、不落盘）
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.clim.base::frame-chat-session *climacs*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (setf (eikonal.chat::%chat-message-list session) nil)
  (flet ((add (role text &rest args)
           (apply #'eikonal.chat:chat-append-message session role text args)))
    (add :assistant "第一步：读文件~%第二步：改标题~%第三步：跑审计" :kind :reasoning)
    (add :assistant "中间一条正文，把两条过程分开。" :kind :text :final-p nil)
    (add :assistant "再想一段：这次要记得验证。" :kind :reasoning)
    (add :assistant "最后一条正文，不是正式回答。" :kind :text :final-p nil)))
(eikonal.clim.base::refresh-chat-transcript *climacs*)
(sleep 1)

(defparameter *regions* (eikonal.clim.base::chat-transcript-regions *transcript*))
(check "整段重放之后每一项都记下了区间"
       (and *regions* (>= (length *regions*) 4))
       (format nil "~d 项" (length *regions*)))

(defparameter *blue-before* (transcript-blue))
(check "聚焦之前面板里没有那根蓝光标" (zerop *blue-before*)
       (format nil "~d 个深蓝像素" *blue-before*))

;;; ---------------------------------------------------------------------------
;;; 1) 聚焦面板
;;; ---------------------------------------------------------------------------

;; 键盘入口也走一遍：输入框里 Shift-Tab 应该把焦点交上去（Tab 在输入框里做补全/缩进，
;; 不动它）。顺手验「面板里 Escape 回输入框」这条回路。
(eikonal.clim.base::chat-input-focus *climacs*)
(sleep 0.6)
(push-key-name :backtab)
(sleep 0.8)
(check "输入框里 Shift-Tab 把焦点交给面板"
       (eikonal.clim.base::frame-chat-transcript-active *climacs*))
(push-key #\Escape)
(sleep 0.8)
(check "面板里 Escape 交回输入框"
       (and (eikonal.clim.base::frame-chat-input-active *climacs*)
            (not (eikonal.clim.base::frame-chat-transcript-active *climacs*))))

;; C-c C-p 是文档里写的键盘入口；合成前缀键偶尔会被命令循环吞掉一拍，试三次。
(check "输入框里 C-c C-p 也能把焦点交给面板"
       (loop repeat 3
             do (eikonal.clim.base::chat-input-focus *climacs*)
                (sleep 0.4)
                (push-key #\c eikonal.clim:+control-key+)
                (sleep 0.2)
                (push-key #\p eikonal.clim:+control-key+)
                (sleep 0.8)
             when (eikonal.clim.base::frame-chat-transcript-active *climacs*)
               return t))
(push-key #\Escape)
(sleep 0.8)

(eikonal.clim:execute-frame-command *climacs*
                                   '(eikonal.clim.base::com-chat-focus-transcript))
(sleep 1)
(check "焦点交给输出面板（CHAT-TRANSCRIPT-ACTIVE 为真）"
       (eikonal.clim.base::frame-chat-transcript-active *climacs*))
(check "输入框不再是焦点（CHAT-INPUT-ACTIVE 为假）"
       (not (eikonal.clim.base::frame-chat-input-active *climacs*)))
(check "输入框那块文本光标不再画（CARET-SHOWN-P 为假）"
       (not (eikonal.clim.base::caret-shown-p *input*)))
(check "适用的命令表换成 CHAT-TRANSCRIPT-TABLE"
       (eq (eikonal.esclados.frame:find-applicable-command-table *climacs*)
           (eikonal.clim:find-command-table 'eikonal.clim.base::chat-transcript-table)))
(check "面板上真画出了那根蓝光标（面板里的深蓝像素）"
       (> (transcript-blue) 20)
       (format nil "~d 个深蓝像素" (transcript-blue)))
(check "光标有 x / y / 行高"
       (and (cursor-key) (numberp (cursor-x)) (numberp (cursor-y))
            (plusp (seventh (cursor))))
       (format nil "~s" (cursor)))

;; 用户 2026-10-19 报「面板光标只能在行首」：光标现在落在**正文的字上**（页区左边那条
;; 16 像素留白之外），而且右/左方向键能在同一行里按字走。
(check "光标不在页区左边留白里（落在正文的字上）"
       (> (cursor-x) 16)
       (format nil "x=~a" (cursor-x)))
(check "光标那根竖条真画在算出来的 x 上（附近有深蓝像素）"
       (> (blue-near-cursor) 10)
       (format nil "x=~a 附近 ~d 个深蓝像素" (cursor-x) (blue-near-cursor)))

(let ((before (cursor)))
  (push-key-name :right)
  (sleep 0.8)
  (let ((after (cursor)))
    (check "按右方向键：同一行里往右走一个字（行不变、列 +1、x 变大）"
           (and (= (third before) (cursor-line))
                (= (1+ (fourth before)) (cursor-column))
                (> (cursor-x) (fifth before)))
           (format nil "~s -> ~s" before after))))

(let ((before (cursor)))
  (push-key-name :left)
  (sleep 0.8)
  (let ((after (cursor)))
    (check "按左方向键：同一行里往左走一个字（列 -1、x 变小）"
           (and (= (third before) (cursor-line))
                (= (1- (fourth before)) (cursor-column))
                (< (cursor-x) (fifth before)))
           (format nil "~s -> ~s" before after))))

(let ((before (cursor)))
  (push-key-name :up)
  (sleep 0.8)
  (let ((after (cursor)))
    (check "按一上方向键：光标往上走了一行（y 变小）"
           (and (cursor-y) (sixth before) (< (cursor-y) (sixth before)))
           (format nil "~s -> ~s" before after))))

;;; 命令本身也直接走一遍：把「键没送到」与「命令没执行」分开。
(let ((before (cursor)))
  (eikonal.clim:execute-frame-command
   *climacs* '(eikonal.clim.base::com-chat-transcript-previous))
  (sleep 0.8)
  (let ((after (cursor)))
    (check "直接执行上移命令也移动光标"
           (and (cursor-y) (sixth before) (< (cursor-y) (sixth before)))
           (format nil "~s -> ~s" before after))))

;;; ---------------------------------------------------------------------------
;;; 2) Tab：停在折叠框上就展开 / 收回
;;; ---------------------------------------------------------------------------

(defun first-fold-region ()
  (first (eikonal.clim.base::chat-transcript-folded-regions *transcript*)))

(let* ((region (first-fold-region))
       (message (first region)))
  (check "找到一个折叠框（思考过程）" (not (null region))
         (format nil "~s" (rest region)))
  ;; 把光标放到这个框的第一行上（与鼠标点它走同一个换算）。
  (eikonal.clim.base::chat-transcript-place-cursor-at-y
   *climacs* (+ (second region) 2))
  (eikonal.clim.base::refresh-chat-transcript *climacs*)
  (sleep 0.6)
  (check "光标停在折叠框上（y 落在框的区间里）"
         (let ((y (cursor-y)))
           (and y (<= (second region) y) (< y (third region))))
         (format nil "框 ~s，光标 ~s" (rest region) (cursor)))
  (let ((height-before (- (third region) (second region))))
    (push-key #\Tab)
    (sleep 1)
    (check "Tab 展开光标下面的折叠框"
           (eikonal.clim.base::chat-reasoning-expanded-p message))
    (let* ((after (find message
                        (eikonal.clim.base::chat-transcript-folded-regions *transcript*)
                        :key #'first))
           (height-after (and after (- (third after) (second after)))))
      (check "展开之后框变高了（正文真画出来）"
             (and height-after (> height-after height-before))
             (format nil "略缩 ~a，展开 ~a" height-before height-after)))
    ;; 光标还在同一项上；再按一次 Tab 收回。
    (push-key #\Tab)
    (sleep 1)
    (check "再按一次 Tab 收回（展开状态按消息记）"
           (not (eikonal.clim.base::chat-reasoning-expanded-p message)))))

;;; ---------------------------------------------------------------------------
;;; 3) Escape 回输入框
;;; ---------------------------------------------------------------------------

(push-key #\Escape)
(sleep 1)
(check "Escape 之后面板不再是焦点"
       (not (eikonal.clim.base::frame-chat-transcript-active *climacs*)))
(check "Escape 之后字交回输入框"
       (eikonal.clim.base::frame-chat-input-active *climacs*))
(check "适用的命令表回到输入框那张"
       (eq (eikonal.esclados.frame:find-applicable-command-table *climacs*)
           (eikonal.clim:find-command-table 'eikonal.clim.base::chat-input-table)))
(check "交回输入框之后那根蓝光标灭了"
       (zerop (transcript-blue))
       (format nil "~d 个深蓝像素" (transcript-blue)))

;;; ---------------------------------------------------------------------------
;;; 4) 鼠标入口：点对话区（点正文，不碰折叠框）也把焦点与光标拿过来
;;; ---------------------------------------------------------------------------

(let* ((regions (eikonal.clim.base::chat-transcript-regions *transcript*))
       (region (and regions (find-if (lambda (r) (not (eikonal.clim.base::chat-fold-item-p
                                                          (second r))))
                                     regions)))
       (y (and region (round (+ (third region) (fourth region)) 2))))
  (check "找得到一条不折的正文项" (not (null region)))
  (when region
    (click-pane *transcript* 20 y)
    (sleep 0.8)
    (check "点对话区把焦点拿过来"
           (eikonal.clim.base::frame-chat-transcript-active *climacs*))
    (check "光标停在点中的那一项上"
           (eq (eikonal.clim.base::frame-chat-transcript-cursor-key *climacs*)
               (first region))
           (format nil "点 y=~a，项 ~s" y (rest region)))
    ;; 点在正文中间（x=200）：光标该落在那个字附近，不是行首 —— 「只能在行首」的反面。
    (click-pane *transcript* 200 y)
    (sleep 0.8)
    (check "点一行的中间：光标落在点中的那个字上（列 > 0）"
           (and (> (cursor-column) 0)
                (> (cursor-x) 150)
                (<= (abs (- (cursor-x) 200)) 30))
           (format nil "点 x=200，光标 ~s" (cursor)))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
