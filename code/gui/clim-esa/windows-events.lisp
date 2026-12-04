;;; 窗口事件：缩放去抖与顶层配置事件。
;;; 尺寸计算见 WINDOWS-LAYOUT.LISP，重画见 WINDOWS-TREE.LISP。
(cl:in-package #:eikonal.editor.base)

;; D4：WINDOWS-TREE.LISP 在本文件之后加载；缩放路径只调这一个几何入口。
(declaim (ftype (function (t &key (:refresh-panes t) (:reflow-p t) (:layout t)) t)
                relayout-frame))


;;; ---------------------------------------------------------------------------
;;; 缩放去抖
;;; ---------------------------------------------------------------------------
;;;
;;; 拖窗口边缘时每动一个像素就发一条 :size-changed，而它触发的那次重画才是贵的：
;;; REFRESH-PANE-CONTENTS 调 REDISPLAY-FRAME-PANES :force-p t，聊天面板的显示函数又把
;;; 整段对话重建一遍（288 条消息实测 286ms，见 CHAT.LISP 的 DISPLAY-CHAT-TRANSCRIPT）。
;;; 于是拖动时一个像素要花几百毫秒，命令循环根本追不上。
;;;
;;; 做法：**便宜的那半同步做**（窗口与窗格跟着拖动走），重画推迟到尺寸稳定
;;; +WINDOW-RESIZE-DEBOUNCE-DELAY+ 秒之后。每条事件把代数加一、并排一个带着当代数的
;;; 定时器；代数已经过期的定时器直接丢掉，于是只有最后一个真正重画。

(defparameter +window-resize-debounce-delay+ 0.15
  "尺寸稳定多少秒之后才做推迟的那次重画。")

(defvar *window-resize-generation* (make-hash-table :test #'eq)
  "窗口 → 最近一条 :size-changed 的代数。见 ON-WINDOW-RESIZE。")

(defclass resize-debounce-event (eikonal.clim:timer-event)
  ()
  (:documentation "One-shot timer event that performs the deferred resize redraw."))

(defun on-window-resize (frame)
  "窗口被窗口管理器缩放：按新尺寸重设面板宽，再重画各窗格（见 SYNC-PANE-WIDTHS /
REFRESH-PANE-CONTENTS）。

**不走 LAYOUT-AFTER-CHANGE 那一套**：那条路会整帧重排（LAYOUT-FRAME +
PLACE-WINDOWS）再把各文本窗格重放一遍；拖动窗口时每个像素一条配置事件，追不上。
这里尺寸变了只做便宜的 SYNC-PANE-WIDTHS（它本身就会引起一次按**当前尺寸**的
ALLOCATE-SPACE），昂贵的 REFRESH-PANE-CONTENTS 交给去抖定时器。

尺寸没变就不动：窗口管理器拖动窗口时每条像素都送一个配置事件（:MOVED / :SIZE-CHANGED），
每次重排 + 重放文本会明显拖慢拖动。尺寸变了只做便宜的 SYNC-PANE-WIDTHS + PLACE-WINDOWS，
昂贵的 REFRESH-PANE-CONTENTS 交给 +WINDOW-RESIZE-DEBOUNCE-DELAY+ 之后的定时器（见上面的说明）。"
  (multiple-value-bind (width height) (frame-window-dimensions frame)
    (unless (equal (list width height) (frame-window-size frame))
      (setf (frame-window-size frame) (list width height))
      ;; 面包屑占了编辑区顶上一条：SYNC 只管尺寸要求，位置得 PLACE 再摆一次
      ;; （容器会把第 4 个孩子排到 rack 右边；而且 rack 要让出 crumb-height）。
      ;; D4：走的仍是 RELAYOUT-FRAME（唯一入口）；REFLOW-P NIL 跳过整帧重排，
      ;; 热路径只同步尺寸/摆位，昂贵的重画留给去抖定时器。
      (relayout-frame frame :reflow-p nil :refresh-panes nil)
      (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
        (if sheet
            (let ((generation (incf (gethash frame *window-resize-generation* 0))))
              (unless (with-noted-errors ()
                        (eikonal.clim.extensions:schedule-event
                         sheet
                         (make-instance 'resize-debounce-event
                                        :sheet sheet :qualifier generation)
                         +window-resize-debounce-delay+)
                        t)
                (refresh-pane-contents frame)))
            (refresh-pane-contents frame))))))
(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event resize-debounce-event))
  "Perform the deferred redraw of the last :size-changed tick.

The timer is one-shot; a later resize bumps *WINDOW-RESIZE-GENERATION*, so a
timer carrying an older generation is stale and is ignored.  The event is
delivered on the command loop, which is where drawing is allowed to happen."
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (and frame
               (typep frame 'eikonal)
               (eq sheet (eikonal.clim:frame-top-level-sheet frame))
               (eql (eikonal.clim.extensions:timer-event-qualifier event)
                    (gethash frame *window-resize-generation* 0)))
      (refresh-pane-contents frame))))

;;; ---------------------------------------------------------------------------
;;; 窗口缩放
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event :after
    ((sheet eikonal.clim:sheet) (event eikonal.clim:window-configuration-event))
  "窗口被窗口管理器缩放：按新尺寸重排内部各块（见 ON-WINDOW-RESIZE）。

**特化在最一般的 SHEET 上、再用「是不是这个 frame 的顶层 sheet」过滤**：顶层那一类
（TOP-LEVEL-SHEET-PANE）没有从 eikonal.clim 导出。顶层 sheet 的区域由这条事件更早的
方法设成新尺寸（见 COMPOSITION.LISP 的 HANDLE-EVENT），所以过滤通过之后读到的就是新宽高。

**为什么不是特化在顶层那一类上**：那样还得在 eikonal 侧引一堆没导出的符号；这里只需要
两个已导出的（HANDLE-EVENT、WINDOW-CONFIGURATION-EVENT、SHEET、PANE-FRAME）。

这一步跑在**命令循环线程**上（事件队列由命令循环里 minibuffer 的 STREAM-INPUT-WAIT 读），
所以在里面重排/重画是安全的，与分区命令那条路一致。"
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (and frame
               (typep frame 'eikonal)
               (eq sheet (eikonal.clim:frame-top-level-sheet frame)))
      (on-window-resize frame))))
