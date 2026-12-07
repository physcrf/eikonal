;;;; chat-whale-apng.lisp --- 运行状态那只鲸鱼直接用 EIKONAL.IMAGE 的 APNG 播放。
;;;;
;;;; dsh web 的 `RunningWhaleTail` 本来就是一张 28×28、60 帧、每帧 50 ms 的 APNG
;;;; （`running-whale@2x.png`，灰 + alpha 蒙版）。以前面板没有位图播放路径，才把每帧
;;;; 抽成折线数据（见 CHAT-WHALE-FRAMES.LISP）；现在 EIKONAL.IMAGE 能解码 APNG 了，
;;;; 这里直接复用它的帧，不再用那套近似。
;;;;
;;;; 依赖是**可选**的：默认 `./run.sh` 会通过包系统加载 `eikonal.image`；没有它
;;;; （例如 `EIKONAL_PACKAGES=0`）时调用方退回 CHAT-WHALE-FRAMES 的向量帧。
;;;; 本文件不在读入期引用 EIKONAL.IMAGE 的包，避免核心构建被可选包绑住。

(cl:in-package #:eikonal.editor.chat)

(defparameter +chat-whale-apng-relative-path+ "chat/assets/running-whale.png"
  "随 eikonal.editor 一起装的鲸鱼 APNG（相对 eikonal.editor 系统目录）。")

(defvar *chat-whale-apng-state* :unknown
  "APNG 后端状态：:UNKNOWN / :READY / :MISSING。只探一次。")

(defvar *chat-whale-apng-cache* '()
  "((TINT . IMAGE-ANIMATION) ...)；按染色缓存，主题换色才重新解码。")

(defun %chat-whale-image-symbol (name)
  (let ((package (find-package "EIKONAL.IMAGE")))
    (and package (find-symbol name package))))

(defun chat-whale-apng-pathname ()
  (with-noted-errors ()
    (asdf:system-relative-pathname "eikonal.editor"
                                   +chat-whale-apng-relative-path+)))

(defun chat-whale-apng-ready-p ()
  "能加载 EIKONAL.IMAGE 且资源在时真；否则退回向量帧。

**这一段跑在帧线程上**（状态行重画）。第一次进入 :RUNNING 时若 eikonal.image 还没装，
`ASDF:LOAD-SYSTEM` 会把 `; compiling file ...` 打出来；命令循环的 stdout 虽然已经不指向
窗格（见 GUI-EVENTS 的 FRAME-STANDARD-OUTPUT-STREAM），这里仍把这一趟的输出掐掉：
它是状态行的一帧，不该因为选装的包把首回合卡住或留下任何编译行。"
  (when (eq *chat-whale-apng-state* :unknown)
    (let ((path (chat-whale-apng-pathname)))
      (setf *chat-whale-apng-state*
            (if (and path
                     (probe-file path)
                     (handler-case
                         (progn
                           (let ((*standard-output* (make-broadcast-stream))
                                 (*error-output* (make-broadcast-stream))
                                 (*trace-output* (make-broadcast-stream)))
                             (asdf:load-system "eikonal.image"))
                           t)
                       (error () nil))
                     (fboundp (%chat-whale-image-symbol "DECODE-APNG-FILE")))
                :ready
                :missing))))
  (eq *chat-whale-apng-state* :ready))

(defun chat-whale-tint-for-ink (ink)
  "当前墨色 → (R G B) 0–255；认不出给黑色。"
  (handler-case
      (let ((color-rgba (find-symbol "COLOR-RGBA" "EIKONAL.CLIM.INTERNALS")))
        (if (and color-rgba (fboundp color-rgba))
            (multiple-value-bind (red green blue)
                (funcall color-rgba ink)
              (list (round (* 255 red))
                    (round (* 255 green))
                    (round (* 255 blue))))
            '(0 0 0)))
    (error () '(0 0 0))))

(defvar *chat-whale-image-error-reported-p* nil
  "T4: report a missing/undecodable image once per process, not per repaint.")

(defun chat-whale-animation (ink)
  "INK 墨色下的鲸鱼 APNG 动画；没有 image 包 / 资源 / 解码失败给 NIL。"
  (when (chat-whale-apng-ready-p)
    (let* ((tint (chat-whale-tint-for-ink ink))
           (cached (assoc tint *chat-whale-apng-cache* :test #'equal)))
      (if cached
          (cdr cached)
          (handler-case
              (multiple-value-bind (animation reason)
                  (funcall (%chat-whale-image-symbol "DECODE-APNG-FILE")
                           (chat-whale-apng-pathname)
                           :tint tint)
                (when animation
                  (push (cons tint animation) *chat-whale-apng-cache*)
                  (when (> (length *chat-whale-apng-cache*) 8)
                    (setf *chat-whale-apng-cache*
                          (subseq *chat-whale-apng-cache* 0 8)))
                  (setf *chat-whale-image-error-reported-p* nil)
                  animation))
            (error (condition)
              (setf *chat-whale-apng-state* :missing)
              (unless *chat-whale-image-error-reported-p*
                (setf *chat-whale-image-error-reported-p* t)
                (base:present-user-error
                 :image/load
                 :detail (format nil "~a：~a"
                                 (chat-whale-apng-pathname) condition)))
              nil))))))

(defun chat-draw-whale-apng (pane x y size animation frame-index)
  "把 ANIMATION 的第 FRAME-INDEX 帧画进 (X, Y) 左上、边长 SIZE 的方框。

APNG 是 28×28，状态行方框是 26×26；用 TRANSFORM-REGION 把 pattern 本身缩放
（`DRAW-PATTERN*` 的 `:transformation` 选项在 SEOS 的 pattern 路径上不生效）。
返回是否画了。"
  (handler-case
      (let* ((frames (funcall (%chat-whale-image-symbol "IMAGE-ANIMATION-FRAMES")
                              animation))
             (count (length frames)))
        (when (plusp count)
          (let* ((pattern (aref frames (mod frame-index count)))
                 (width (eikonal.clim:pattern-width pattern))
                 (height (eikonal.clim:pattern-height pattern))
                 (transformed
                   (eikonal.clim:transform-region
                    (eikonal.clim:make-scaling-transformation*
                     (/ size width) (/ size height))
                    pattern)))
            (eikonal.clim:draw-pattern* pane transformed x y)
            t)))
    (error () nil)))
