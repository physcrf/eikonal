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

(defun open-overlay (frame kind &key pane modal command-table raise
                                  (redisplay t))
  "打开一个逻辑浮层，返回 KIND。

PANE 是它实际占用的 sheet（补全/提问可能没有独立 sheet）；MODAL 为真时关闭会
把焦点回退到打开前的 KIND；COMMAND-TABLE 非空时 FOCUS-TARGET 优先用它；RAISE
为真且有 PANE 时 raise 那个 sheet（smex 自己也会 raise，幂等）。

REDISPLAY 为 NIL 时只登记并 raise，不立即重画 PANE；调用方在设置好颜色/焦点后
自己重画一次。浮层宿主可以借此省掉一次整卡重画（选择卡打开时尤其明显）。

重复打开同 KIND 会先把旧项移除再压到最上层 —— 补全会在同一轮里反复重开，
这样 z-order 始终反映最近一次打开。"
  (when (typep frame 'eikonal)
    (let ((focus-kind (with-noted-errors () (eikonal.editor.surface:focus-target-kind (eikonal.editor.surface:focus-target frame)))))
      (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
        (setf (frame-chat-overlays frame)
              (cons (list :kind kind :pane pane :modal modal
                          :command-table command-table :focus-kind focus-kind)
                    (remove kind (frame-chat-overlays frame)
                            :key (lambda (entry) (getf entry :kind))))))
      (when (and pane raise)
        (with-noted-errors () (eikonal.clim:raise-sheet pane)))
      (when (and pane redisplay)
        (eikonal.clim:redisplay-frame-pane
           frame pane :force-p t)))
    kind))

(defun close-overlay (frame kind &key (restore-focus t) (redisplay t))
  "关掉 KIND 浮层；是模态且在最上层时把焦点回退到打开前的 KIND。返回真的关了没有。

REDISPLAY 为 NIL 时不重画即将被调用方摘掉的 pane：CHOOSER 在 CLOSE-OVERLAY 后
立刻 SHEET-DISOWN-CHILD，先重画整张卡是白白占住 frame 线程。
"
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
          (eikonal.editor.surface:focus-frame-on frame (getf entry :focus-kind)))
        (let ((pane (getf entry :pane)))
          (when (and redisplay pane)
            (eikonal.clim:redisplay-frame-pane
               frame pane :force-p t)))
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

(defun %sheet-inside-overlay-p (sheet overlay-panes)
  "SHEET 是否是某个浮层 pane、或在浮层 pane 的子树里。"
  ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
  (loop for current = sheet then (ignore-errors (eikonal.clim:sheet-parent current))
        while current
        thereis (member current overlay-panes :test #'eq)))

(defvar *overlay-damage-collector* nil
  "一次 damage FLUSH 期间收集的 浮层 pane -> 相交区（pane 坐标）。")

(defvar *overlay-damage-frames* nil
  "本次 damage FLUSH 涉及到的 eikonal frame 列表。")

(defun %overlay-damage-hits (frame sheet region)
  "底层 SHEET 的 REGION 与各浮层相交的部分，按从底到顶排列。"
  (let ((overlay-panes
          (loop for entry in (frame-chat-overlays frame)
                for pane = (getf entry :pane)
                when pane collect pane)))
    (when (and overlay-panes
               (not (%sheet-inside-overlay-p sheet overlay-panes)))
      (let* ((root (eikonal.clim:frame-top-level-sheet frame))
             ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
             (sheet-tr (ignore-errors
                         (eikonal.clim:sheet-delta-transformation sheet root)))
             (damage (and sheet-tr
                          ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                          (ignore-errors
                            (eikonal.clim:transform-region sheet-tr region)))))
        (when damage
          (loop for pane in (reverse overlay-panes)
                ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                for pane-tr = (ignore-errors
                                (eikonal.clim:sheet-delta-transformation pane root))
                for pane-region =
                  (and pane-tr
                       ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                       (ignore-errors
                         (eikonal.clim:transform-region
                          pane-tr (eikonal.clim:sheet-region pane))))
                when (and pane-tr pane-region
                          ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                          (ignore-errors (eikonal.clim:sheet-grafted-p pane)))
                  append
                  ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                  (let* ((overlap (ignore-errors
                                    (eikonal.clim:region-intersection
                                     damage pane-region))))
                    (when (and overlap
                               (not (eikonal.clim:region-equal
                                     overlap eikonal.clim:+nowhere+)))
                      ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                      (let ((local (ignore-errors
                                     (eikonal.clim:untransform-region
                                      pane-tr overlap))))
                        (when local
                          (list (cons pane local))))))))))))

(defmethod eikonal.clim:repaint-overlay-layer :after
    ((sheet eikonal.clim:sheet) region)
  "Damage 重画底层窗格后，把被它盖到的逻辑浮层补画回来。

DAMAGE 的 FLUSH 走 REPAINT-SHEET-REGION，不经过 REDISPLAY-FRAME-PANE，
所以 REDISPLAY-FRAME-PANE :AFTER 的浮层补画钩子在这里不生效。底层窗格（例如
鼠标移动触发 presentation 高亮时重画的编辑区）一旦被重画，就会把上面共用同一
块镜像的浮层盖掉；浮层没有自己的 mirror，只能由这里在同一个 damage flush 里
立刻把相交区域从它的 output history 重放回来。
"
  ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
  (let* ((frame (ignore-errors (eikonal.clim:pane-frame sheet)))
         (hits (and (typep frame 'eikonal)
                    (%overlay-damage-hits frame sheet region))))
    (when hits
      (if *overlay-damage-collector*
          (progn
            (pushnew frame *overlay-damage-frames* :test #'eq)
            (dolist (hit hits)
              (let* ((pane (car hit))
                     (local (cdr hit))
                     (old (gethash pane *overlay-damage-collector*)))
                (setf (gethash pane *overlay-damage-collector*)
                      (if old
                          (eikonal.clim:region-union old local)
                          local)))))
          ;; 不在 FLUSH-DAMAGE 的收集范围里（例如 REPAINT-SHEET 直接调用）：
          ;; 立即按从底到顶补画，保证最上层最后落笔。
          (dolist (hit hits)
            (eikonal.clim:with-pane-paint-lock ((car hit))
              (eikonal.clim:repaint-sheet-region (car hit) (cdr hit))))))))

(defun %repaint-collected-overlays (collector frames)
  (dolist (frame frames)
    (dolist (entry (reverse (frame-chat-overlays frame)))
      (let* ((pane (getf entry :pane))
             (region (and pane (gethash pane collector))))
        (when (and pane region
                   ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                   (ignore-errors (eikonal.clim:sheet-grafted-p pane)))
          (eikonal.clim:with-pane-paint-lock (pane)
            (eikonal.clim:repaint-sheet-region pane region)))))))

(defmethod eikonal.clim:flush-damage :around ((target eikonal.clim:sheet))
  "把一次 damage flush 里发现的浮层相交区合并起来、flush 完统一补画一次。

文档面一次重画会在内部触发很多次 REPAINT-OVERLAY-LAYER；如果每次调用都立刻重放
整个选择卡，一帧要重复画几十遍。这里先收集，外层 flush 结束后每个浮层只按合并
后的区域画一次。
"
  ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
  (let ((frame (or (ignore-errors (eikonal.clim:pane-frame target))
                   ;; FRAME-TOP-LEVEL-SHEET 的 PANE-FRAME 是 NIL（它不是从
                   ;; AROUND *APPLICATION-FRAME* 的动态环境里造的）；帧线程里
                   ;; 这个动态变量总是绑在当前 frame 上。
                   (let ((current eikonal.clim:*application-frame*))
                     (and (typep current 'eikonal)
                          (eq target
                              ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
                              (ignore-errors
                                (eikonal.clim:frame-top-level-sheet current)))
                          current)))))
    (if (and (typep frame 'eikonal)
             (frame-chat-overlays frame)
             (null *overlay-damage-collector*))
        (let ((*overlay-damage-collector* (make-hash-table :test #'eq))
              (*overlay-damage-frames* nil))
          (prog1 (call-next-method)
            (%repaint-collected-overlays *overlay-damage-collector*
                                         *overlay-damage-frames*)))
        (call-next-method))))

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
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

;;; ---------------------------------------------------------------------------
;;; 外部点击：瞬态选择卡随焦点迁移取消
;;; ---------------------------------------------------------------------------

(defun %top-chooser-pane (frame)
  "FRAME 的最上层逻辑浮层是 :chooser 时返回它的 pane，否则 NIL。"
  (when (typep frame 'eikonal)
    (let ((entry (first (frame-chat-overlays frame))))
      (and (eq (getf entry :kind) :chooser)
           (getf entry :pane)))))

(defun %dismiss-chooser-on-focus-change (sheet)
  "点击别的 pane 引发焦点迁移时，取消仍然开着的瞬态选择卡。

AI 提问用的 :question / ASK-PANE 不是 :chooser，不走这里，所以不会因为点击
别处而消失。只取消当前最上层那张选择卡，卡片内部点击（包括它的子窗格）不取消。

锚在某个 pane 上的选择卡（例如顶栏身份/模式卡）不因点击那个 pane 而取消：
那正是打开它的入口。让随后的指针事件照常走到入口命令，CHOOSE-FROM-LIST 的
REQUEST-KEY 会把同一条命令的重复点击合并到现有卡片上；在这里先取消再重开
会让卡片闪一下，并把一次点击拆成「关→开」两段重画，手感就是点了没反应。"
  ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
  (let* ((frame (and sheet (ignore-errors (eikonal.clim:pane-frame sheet))))
         (top-sheet (and (typep frame 'eikonal)
                         (eikonal.clim:frame-top-level-sheet frame)))
         (chooser (and (typep frame 'eikonal)
                       (not (eq sheet top-sheet))
                       (%top-chooser-pane frame))))
    (when (and chooser
               (not (%sheet-inside-overlay-p sheet (list chooser))))
      ; swallow-ok: 浮层栈/damage/focus 的 UI 降级；正文不受影响
      (let* ((state (ignore-errors (chooser-pane-state chooser)))
             (anchor (and state (chooser-pane-state-anchor state))))
        (when (and state
                   (not (chooser-pane-state-done state))
                   (not (and anchor
                             (%sheet-inside-overlay-p sheet (list anchor)))))
          (chooser-pane-finish state :cancel t)
          t)))))

(defmethod eikonal.clim:handle-event :before
    ((sheet eikonal.clim:sheet)
     (event eikonal.clim.extensions:window-manager-focus-event))
  "指针按下先派发焦点事件；瞬态选择卡在这里取消，随后的点击照常落到目标上。

OS 切回窗口也会发 window-manager-focus-event，但那是对 top-level sheet 的；
这里按 sheet 过滤，不会因为窗口重获焦点就取消卡片。"
  (declare (ignore event))
  (%dismiss-chooser-on-focus-change sheet))
