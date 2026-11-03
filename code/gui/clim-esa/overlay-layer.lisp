;;; 聊天区的正式浮层层：z-order、modal、关闭时焦点回退。
;;;
;;; CH1-E 之前 M-x（smex 的 sheet）、补全（当前 pane 的 display）、提问框（transcript
;;; document 里的卡片）各管各的：谁先画、谁盖谁、关掉之后焦点回哪去，都没有一处
;;; 统一记录。这个文件提供一个**逻辑浮层栈**（不是重画引擎）：OPEN-OVERLAY /
;;; CLOSE-OVERLAY 维护最上层在前的栈，保存打开前的焦点 KIND，模态浮层关闭时回退。
;;;
;;; 真正的 sheet 仍由各自拥有者创建/raise（smex 用 SHEET-OVERLAY-MIXIN，补全/提问
;;; 画在自己的 surface 上）；浮层栈负责的是「同时出现时的确定顺序」与「焦点回退」，
;;; 以及给 FOCUS-TARGET 一个统一的 OVERLAYS 视图。栈的读写与 CHAT-UI-LOCK 同一把锁。
(cl:in-package #:eikonal.editor.base)

(defun overlay-z-order (frame)
  "FRAME 的浮层 KIND 表，最上层在前。"
  (when (typep frame 'eikonal)
    (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
      (mapcar (lambda (entry) (getf entry :kind))
              (frame-chat-overlays frame)))))

(defun overlay-top (frame)
  "最上层浮层的 plist；没有给 NIL。"
  (when (typep frame 'eikonal)
    (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
      (first (frame-chat-overlays frame)))))

(defun overlay-active-p (frame kind)
  "KIND 这个浮层是否开着。"
  (member kind (overlay-z-order frame) :test #'eq))

(defun open-overlay (frame kind &key pane modal command-table raise)
  "打开一个逻辑浮层，返回 KIND。

PANE 是它实际占用的 sheet（补全/提问可能没有独立 sheet）；MODAL 为真时关闭会
把焦点回退到打开前的 KIND；COMMAND-TABLE 非空时 FOCUS-TARGET 优先用它；RAISE
为真且有 PANE 时 raise 那个 sheet（smex 自己也会 raise，幂等）。

重复打开同 KIND 会先把旧项移除再压到最上层 —— 补全会在同一轮里反复重开，
这样 z-order 始终反映最近一次打开。"
  (when (typep frame 'eikonal)
    (let ((focus-kind (ignore-errors (focus-target-kind (focus-target frame)))))
      (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
        (setf (frame-chat-overlays frame)
              (cons (list :kind kind :pane pane :modal modal
                          :command-table command-table :focus-kind focus-kind)
                    (remove kind (frame-chat-overlays frame)
                            :key (lambda (entry) (getf entry :kind))))))
      (when (and pane raise)
        (ignore-errors (eikonal.clim:raise-sheet pane)))
      (when pane
        (ignore-errors
          (eikonal.clim:redisplay-frame-pane
           frame pane :force-p t))))
    kind))

(defun close-overlay (frame kind &key (restore-focus t))
  "关掉 KIND 浮层；是模态且在最上层时把焦点回退到打开前的 KIND。返回真的关了没有。"
  (when (typep frame 'eikonal)
    (let ((entry nil)
          (top-p nil))
      (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
        (setf top-p (eq (getf (first (frame-chat-overlays frame)) :kind) kind)
              entry (find kind (frame-chat-overlays frame)
                          :key (lambda (item) (getf item :kind))))
        (when entry
          (setf (frame-chat-overlays frame)
                (remove kind (frame-chat-overlays frame)
                        :key (lambda (item) (getf item :kind))))))
      (when entry
        (when (and restore-focus top-p
                   (getf entry :modal)
                   (getf entry :focus-kind))
          (setf (focus-target frame) (getf entry :focus-kind)))
        (let ((pane (getf entry :pane)))
          (when pane
            (ignore-errors
              (eikonal.clim:redisplay-frame-pane
               frame pane :force-p t))))
        t))))

(defun close-all-overlays (frame)
  "关窗/换会话时清空浮层栈（不逐项重画）。"
  (when (typep frame 'eikonal)
    (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
      (setf (frame-chat-overlays frame) '())))
  frame)

;;; ---------------------------------------------------------------------------
;;; 浮层的重画顺序
;;; ---------------------------------------------------------------------------

(defvar *redisplaying-overlays* nil
  "正在重画浮层：防止「重画浮层 → 触发 frame 重画 → 又去重画浮层」的自递归。")

(defun overlay-pane-p (frame pane)
  "PANE 是不是 FRAME 当前登记的浮层。"
  (and (typep frame 'eikonal)
       (some (lambda (entry) (eq (getf entry :pane) pane))
             (frame-chat-overlays frame))))

(defun redisplay-frame-overlays (frame)
  "按栈序把 FRAME 打开的浮层重画一遍（栈顶最后画）。

浮层和它下面的窗格共用同一块镜像，没有自己的 mirror：底下任何一个窗格重画（聊天
输入框的光标闪烁、流式回复刷新）都会把浮层那块像素盖掉，看上去就是「候选框停在
输入框后面」。所以浮层必须在**别人重画之后**再画一次。"
  (when (and (typep frame 'eikonal) (not *redisplaying-overlays*))
    (let ((*redisplaying-overlays* t)
          (panes (mapcar (lambda (entry) (getf entry :pane))
                         (frame-chat-overlays frame))))
      ;; 栈是「最上层在前」，倒过来画，最上层最后落笔。
      (dolist (pane (reverse panes))
        (when pane
          (ignore-errors
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))))
