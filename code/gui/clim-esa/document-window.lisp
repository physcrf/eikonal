;;; 一个独立的、只读的 document 窗口：把 buffer（或 document）按节点画出来。
;;;
;;; 这是 Phase 3 想要的第二种「surface」：编辑区仍然按 buffer 行画（它要光标、要
;;; 逐字编辑），这个窗口把同一个东西交给 `DRAW-DOCUMENT` —— 节点 + 注解，走
;;; `NODE-METRICS` / `RENDER-NODE`。两处看到的是同一份正文：窗口里**没有**缓冲区的
;;; 副本，每次重画都通过 `DOCUMENT-NODES` 现读（缓冲区就是 document 的只读投影）。
;;;
;;; 用法：`M-x show-document-window` 给当前缓冲区开一个窗口。插件列表、帮助、聊天
;;; 转录都是缓冲区，所以它们也能用这个窗口按 document 显示（各自还是自己的 buffer
;;; 视图，这一步只是先让 document 视图真的存在并被使用）。
;;;
;;; 还没做：选择/光标/搜索；源是缓冲区时不会自动跟随（按 `g` 重画）。builder 源
;;; （插件列表、聊天会话 document）会周期性重画，所以流式回答能自己长出来。
;;; 滚动是逐行像素偏移，按 `n`/`p` 或上下键。
(cl:in-package #:eikonal.editor.base)

(defparameter +document-window-inset+ 12
  "窗口内容距离左/上边的留白（像素）。")

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defclass document-window-pane (eikonal.clim:application-pane)
  ((scroll :initform 0 :accessor document-window-pane-scroll)
   (content-height :initform 0 :accessor document-window-pane-content-height)
   (text-boxes :initform nil :accessor document-window-pane-text-boxes)
   (typeset-layout :initform nil :accessor document-window-pane-typeset-layout)
   (typeset-metrics :initform nil :accessor document-window-pane-typeset-metrics)
   ;; 这一屏真正画到的动画行内对象：(OBJECT X1 Y1 X2 Y2 TOKEN)。
   (animation-objects :initform nil :accessor document-window-pane-animation-objects)
   (animation-pending-p :initform nil
                        :accessor document-window-pane-animation-pending-p)
   (animation-generation :initform 0
                         :accessor document-window-pane-animation-generation))
  (:default-initargs
   :display-time t
   :background eikonal.clim:+white+
   :width 800
   :height 640))

(defun document-window-current-source (frame)
  "FRAME 当前要显示的源：有 builder 就现造（插件列表那种会变的源），否则用 source。"
  (let ((builder (document-window-builder frame)))
    (if builder
        (funcall builder)
        (document-window-source frame))))

(defun document-window-display (frame pane)
  "窗口的 display function：把 FRAME 的源画在 PANE 上（滚动量见窗格槽）。"
  (let* ((source (document-window-current-source frame))
         (pane-width (with-noted-errors ("document-window-display:52")
                      (round (eikonal.clim:bounding-rectangle-width pane))))
         (wrap-width (and pane-width
                          (> pane-width (* 2 +document-window-inset+))
                          (- pane-width (* 2 +document-window-inset+)))))
    (when source
      (multiple-value-bind (width height block-boxes text-boxes)
          (let* ((metrics (or (document-window-pane-typeset-metrics pane)
                              (setf (document-window-pane-typeset-metrics pane)
                                    (eikonal.editor.base:make-clim-metrics pane))))
                 (layout (eikonal.typesetting:typeset-document
                          source metrics :width (or wrap-width 800))))
            (let ((scroll (document-window-pane-scroll pane))
                  (pane-height (or (with-noted-errors ("document-window-display:65")
                                     (round (eikonal.clim:bounding-rectangle-height
                                             pane)))
                                   0)))
             (let ((animated '())
                   (eikonal.editor.base::*presentation-document* source))
               (eikonal.editor.base:paint-typeset-layout
                layout pane
                :x +document-window-inset+
                :y (- +document-window-inset+ scroll)
                :clip-y0 scroll
                :clip-y1 (+ scroll pane-height)
                :object-sink
                (lambda (object x1 y1 x2 y2)
                  (when (eikonal.editor.base:animated-inline-object-p object)
                    (push (list object x1 y1 x2 y2
                                (eikonal.editor.base:animated-inline-object-frame-token
                                 object))
                          animated))))
               (setf (document-window-pane-animation-objects pane)
                     (nreverse animated)))
            (setf (document-window-pane-typeset-layout pane) layout)
            (values (eikonal.typesetting:layout-width layout)
                    (eikonal.typesetting:layout-height layout)
                    nil nil)))
        (declare (ignore width block-boxes))
        (setf (document-window-pane-content-height pane) height
              (document-window-pane-text-boxes pane) text-boxes)
        ;; 跟随底部：画完知道内容多高了，把滚动量放到最大；下一拍（builder 源每
        ;; 0.5 秒重画）就停在底部。静态源没有下一拍，按 G 或滚轮仍可手动滚。
        (when (document-window-follow-bottom-p frame)
          (let* ((pane-height (or (with-noted-errors ("document-window-display:95")
                                   (round (eikonal.clim:bounding-rectangle-height
                                           pane)))
                                 0))
                 (limit (max 0 (- (+ height (* 2 +document-window-inset+))
                                  pane-height))))
            (setf (document-window-pane-scroll pane) limit)))
        (schedule-document-window-animation-tick pane)))))

;;; ---------------------------------------------------------------------------
;;; Frame
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-application-frame document-window
    (eikonal.clim:standard-application-frame)
  ((source :initarg :source :initform nil :accessor document-window-source)
   ;; A function of no arguments that builds the current source on every draw.
   ;; The package list uses this: it is generated from the registry, not stored
   ;; anywhere, and `g` must see a load/unload that happened since the last draw.
   (builder :initarg :builder :initform nil :accessor document-window-builder)
   ;; 新的内容长出来时是否自动贴到底部（聊天 document 用）。
   (follow-bottom-p :initarg :follow-bottom :initform nil
                    :accessor document-window-follow-bottom-p)
   ;; 源在最后一次自动重画时的 document edit-epoch；缓冲区源只有它前进才重画
   ;; （见 tick 的 handle-event）。用 epoch 而不是 revision：命令事务里的编辑在
   ;; 提交前 revision 不动，但版面已经变了；空的定时器仍然不会白画。
   (source-epoch :initform nil :accessor document-window-source-epoch)
   ;; 帮助 document 窗口里的链接游标；别的源不用。
   (help-link-index :initform 0 :accessor document-window-help-link-index)
   (document-pane :initform nil :accessor document-window-document-pane))
  (:panes
   (document
    (let ((pane (eikonal.clim:make-pane 'document-window-pane
                                        :display-function 'document-window-display)))
      (setf (document-window-document-pane eikonal.clim:*application-frame*) pane)
      pane)))
  (:layouts
   (default document)))

(defun document-window-scroll-limit (frame)
  (let* ((pane (document-window-document-pane frame))
         (pane-height (or (with-noted-errors ("document-window-scroll-limit:136")
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0)))
    (max 0 (- (+ (document-window-pane-content-height pane)
                 (* 2 +document-window-inset+))
              pane-height))))

(defun document-window-scroll-to (frame position)
  "把窗口内容滚到绝对位置 POSITION（像素），并重画。"
  (let* ((pane (document-window-document-pane frame))
         (limit (document-window-scroll-limit frame))
         (new-scroll (max 0 (min limit position))))
    (setf (document-window-pane-scroll pane) new-scroll)
    ;; 手动滚到别处就停止跟随；滚回底部又恢复跟随。
    (setf (document-window-follow-bottom-p frame) (>= new-scroll limit))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun document-window-scroll (frame delta)
  "把窗口内容向上/下滚 DELTA 像素，并重画。"
  (document-window-scroll-to frame
                             (+ (document-window-pane-scroll
                                 (document-window-document-pane frame))
                                delta)))

(defmethod eikonal.clim:handle-event
    ((pane document-window-pane)
     (event eikonal.clim.extensions:pointer-scroll-event))
  "滚轮滚动：每格三行左右。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (button (eikonal.clim:pointer-event-button event))
         (delta (cond ;; 滚轮上滚 = 看更早的内容 = 滚动量变小；下滚相反。
                      ((= button eikonal.clim:+pointer-wheel-up+) -45)
                      ((= button eikonal.clim:+pointer-wheel-down+) 45)
                      (t 0))))
    (when (/= delta 0)
      (document-window-scroll frame delta))
    t))

(defparameter +document-window-refresh-interval+ 0.5
  "窗口多久检查一次源变化（秒）。")

(defclass document-window-tick-event (eikonal.clim:timer-event) ())

(defun schedule-document-window-tick (frame)
  (with-noted-errors ("schedule-document-window-tick:180")
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'document-window-tick-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     +document-window-refresh-interval+)))

(defmethod eikonal.clim:enable-frame :after ((frame document-window))
  ;; 和 AI 状态栏一样，等 frame 真的 enable/graft 之后再起第一拍；在 OPEN 里立刻
  ;; schedule 时 sheet 还没 graft，事件会被丢掉（实测一次都不触发）。
  (schedule-document-window-tick frame))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event document-window-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors ("eikonal.clim:handle-event:195") (eikonal.clim:pane-frame sheet))))
    (when (and (typep frame 'document-window)
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (let* ((builder (document-window-builder frame))
             (source (and (null builder) (document-window-source frame)))
             (epoch (and source
                         (with-noted-errors ("eikonal.clim:handle-event:201")
                          (eikonal.document:document-edit-epoch source)))))
        ;; Builder 源每次现造、内容可能变；缓冲区/document 源只在 edit-epoch
        ;; 前进时重画（事务内编辑也算），空的定时器不会白画。
        (when (or builder
                  (not (eql epoch (document-window-source-epoch frame))))
          (setf (document-window-source-epoch frame) epoch)
          (let ((pane (document-window-document-pane frame)))
            (when pane
              (with-noted-errors ("eikonal.clim:handle-event:210")
               (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))
      (schedule-document-window-tick frame))))

;;; ---------------------------------------------------------------------------
;;; 动画时钟（document 窗口）
;;; ---------------------------------------------------------------------------

(defparameter +document-window-animation-tick-interval+ 0.05
  "document 窗口的动画定时器间隔上限（20fps）。")

(defclass document-window-animation-tick-event (eikonal.clim:timer-event)
  ((pane :initarg :pane :reader document-window-animation-tick-pane)
   (generation :initarg :generation
               :reader document-window-animation-tick-generation)))

(defun schedule-document-window-animation-tick (pane)
  "给窗口的 PANE 排下一帧；没有动画/已有事件就不排。"
  (when (and pane
             (not (document-window-pane-animation-pending-p pane))
             (eikonal.clim:sheet-grafted-p pane))
    (let* ((entries (document-window-pane-animation-objects pane))
           (delays
             (remove nil
                     (mapcar (lambda (entry)
                               (with-noted-errors ("schedule-document-window-animation-tick:235")
                                 (eikonal.editor.base:animated-inline-object-next-delay
                                  (first entry))))
                             entries)))
           (delay (and delays
                       (max 0.01
                            (min +document-window-animation-tick-interval+
                                 (reduce #'min delays))))))
      (when delay
        (let* ((frame (with-noted-errors
                          ("schedule-document-window-animation-tick:244")
                        (eikonal.clim:pane-frame pane)))
               (top-level (and frame
                               (with-noted-errors ("schedule-document-window-animation-tick:246")
                                 (eikonal.clim:frame-top-level-sheet frame)))))
          (when top-level
            (setf (document-window-pane-animation-pending-p pane) t)
            (handler-case
                (eikonal.clim.extensions:schedule-event
                 top-level
                 (make-instance 'document-window-animation-tick-event
                                :sheet top-level
                                :pane pane
                                :generation
                                (document-window-pane-animation-generation pane))
                 delay)
              (error ()
                (setf (document-window-pane-animation-pending-p pane) nil)))))))))

(defmethod eikonal.clim:handle-event
    ((sheet eikonal.clim:sheet) (event document-window-animation-tick-event))
  (declare (ignore sheet))
  (let* ((pane (document-window-animation-tick-pane event))
         (frame (and pane (with-noted-errors ("eikonal.clim:handle-event:266") (eikonal.clim:pane-frame pane)))))
    (when (and pane frame
               (eikonal.clim:sheet-grafted-p pane)
               (eql (document-window-animation-tick-generation event)
                    (document-window-pane-animation-generation pane))
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (setf (document-window-pane-animation-pending-p pane) nil)
      (let ((changed '()))
        (dolist (entry (document-window-pane-animation-objects pane))
          (destructuring-bind (object x1 y1 x2 y2 token) entry
            (let ((current (with-noted-errors ("eikonal.clim:handle-event:276")
                             (eikonal.editor.base:animated-inline-object-frame-token
                              object))))
              (unless (eql current token)
                (push (eikonal.clim:make-rectangle* x1 y1 x2 y2) changed)))))
        (when changed
          (apply #'repaint-pane-rects pane #'document-window-display changed)))
      (schedule-document-window-animation-tick pane))))

(defvar *document-window-cache* '()
  "缓冲区/document 源 → 仍活着的 document 窗口。OPEN-DOCUMENT-WINDOW 复用它，
免得同一个缓冲区按几次 C-c v 就开出一堆一样的窗口。")

(defun forget-document-window (frame)
  "把 FRAME 从缓存里摘掉；关窗时调用，避免 source/document/死 frame 永久驻留。"
  (setf *document-window-cache*
        (remove frame *document-window-cache* :key #'cdr :test #'eq))
  frame)

(defmethod eikonal.clim:disown-frame :after
    ((manager eikonal.clim:frame-manager) (frame document-window))
  (declare (ignore manager))
  (forget-document-window frame))

(defmethod eikonal.clim:disable-frame :after ((frame document-window))
  (forget-document-window frame))

(defun live-document-window (source)
  (let ((frame (cdr (assoc source *document-window-cache* :test #'eq))))
    (when (and frame
               (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      frame)))

(defun open-document-window (source &key builder title follow-bottom)
  "给 SOURCE（一个 document 或一个缓冲区）开一个只读 document 窗口。

BUILDER 给了的话，每次重画都调用它来取源（插件列表用它：源是从注册表现生成的，
不存放在任何地方）；这时 SOURCE 可以省略。没有 BUILDER 时，同一个 SOURCE 的活窗口
会被复用（标题更新并重画），不会开出第二个一样的窗口。

FRAME 自己跑在自己的进程里（和主窗口一样），所以源缓冲区还能在编辑区里被编辑；
窗口按 `g` 重画时读到的是那时候的内容。"
  (let* ((title (or title
                    (with-noted-errors ("open-document-window:319") (utils:name source))
                    "Document"))
         (reused (and source (null builder) (live-document-window source))))
    (when reused
      (setf (eikonal.clim:frame-pretty-name reused) title
            (document-window-follow-bottom-p reused) follow-bottom)
      (let ((pane (document-window-document-pane reused)))
        (when pane
          (incf (document-window-pane-animation-generation pane))
          (setf (document-window-pane-animation-pending-p pane) nil
                (document-window-pane-animation-objects pane) nil)))
      (with-noted-errors ("open-document-window:330") (eikonal.clim:raise-frame reused))
      (with-noted-errors ("open-document-window:331")
       (eikonal.clim:redisplay-frame-pane
        reused (document-window-document-pane reused) :force-p t))
      (return-from open-document-window reused))
    (let ((frame (eikonal.clim:make-application-frame 'document-window
                                                       :source source
                                                       :builder builder
                                                       :follow-bottom follow-bottom)))
      (setf (eikonal.clim:frame-pretty-name frame) title)
      (when (and source (null builder))
        (push (cons source frame) *document-window-cache*))
      (eikonal.clim.sys:make-process
       (lambda ()
         (eikonal.clim:run-frame-top-level frame))
       :name "eikonal document window")
      frame)))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun document-window-current ()
  eikonal.clim:*application-frame*)

(eikonal.clim:define-command (com-document-window-quit :name "Quit document window"
                                                       :command-table document-window)
    ()
  (eikonal.clim:frame-exit (document-window-current)))

(eikonal.clim:define-command (com-document-window-scroll-down :name "Scroll document down"
                                                              :command-table document-window)
    ()
  (document-window-scroll (document-window-current) 32))

(eikonal.clim:define-command (com-document-window-scroll-up :name "Scroll document up"
                                                            :command-table document-window)
    ()
  (document-window-scroll (document-window-current) -32))

(eikonal.clim:define-command (com-document-window-scroll-page-down :name "Scroll document page down"
                                                                   :command-table document-window)
    ()
  (document-window-scroll (document-window-current) 480))

(eikonal.clim:define-command (com-document-window-scroll-page-up :name "Scroll document page up"
                                                                 :command-table document-window)
    ()
  (document-window-scroll (document-window-current) -480))

(eikonal.clim:define-command (com-document-window-scroll-top :name "Scroll document to top"
                                                              :command-table document-window)
    ()
  (document-window-scroll-to (document-window-current) 0))

(eikonal.clim:define-command (com-document-window-scroll-bottom :name "Scroll document to bottom"
                                                                :command-table document-window)
    ()
  (document-window-scroll-to (document-window-current) most-positive-fixnum))

(eikonal.clim:define-command (com-document-window-refresh :name "Redraw document window"
                                                          :command-table document-window)
    ()
  (eikonal.clim:redisplay-frame-pane (document-window-current)
                                     (document-window-document-pane
                                      (document-window-current))
                                     :force-p t))

(bind-key 'document-window '(#\q) 'com-document-window-quit)
(bind-key 'document-window '(#\n) 'com-document-window-scroll-down)
(bind-key 'document-window '(#\p) 'com-document-window-scroll-up)
(bind-key 'document-window '(:down) 'com-document-window-scroll-down)
(bind-key 'document-window '(:up) 'com-document-window-scroll-up)
;; 同 document-surface-table：SDL2 报 :PAGE-DOWN / :PAGE-UP，CLIM II 报 :NEXT / :PRIOR，
;; 两个名字都绑，真键盘和标准写法都能翻页。
(bind-key 'document-window '(:page-down) 'com-document-window-scroll-page-down)
(bind-key 'document-window '(:page-up) 'com-document-window-scroll-page-up)
(bind-key 'document-window '(:next) 'com-document-window-scroll-page-down)
(bind-key 'document-window '(:prior) 'com-document-window-scroll-page-up)
(bind-key 'document-window '(#\g) 'com-document-window-refresh)
(bind-key 'document-window '(#\Space) 'com-document-window-scroll-page-down)
(bind-key 'document-window '(#\Backspace) 'com-document-window-scroll-page-up)
(bind-key 'document-window '(#\v :control) 'com-document-window-scroll-page-down)
(bind-key 'document-window '(#\v :meta) 'com-document-window-scroll-page-up)
(bind-key 'document-window '(#\< :meta) 'com-document-window-scroll-top)
(bind-key 'document-window '(#\> :meta) 'com-document-window-scroll-bottom)

;;; ---------------------------------------------------------------------------
;;; 从编辑器打开
;;; ---------------------------------------------------------------------------

(define-internal-command (com-show-document-window :name "Show document window"
                                          :command-table global-table) ()
  "把当前缓冲区按 document 视图开到一个独立窗口里。"
  (handler-case
      (let ((buffer (current-buffer)))
        (if (null buffer)
            (mini:display-message "当前没有缓冲区")
            (progn
              (open-document-window buffer)
              (mini:display-message "Document 窗口已打开：~a" (utils:name buffer)))))
    (error (condition)
      (mini:display-message "打开 document 窗口失败：~a" condition))))

(define-user-command (show-document-window :from com-show-document-window :name "Show document window"
                                           :command-table global-table) ()
  "用户入口：把当前缓冲区按 document 视图开到一个独立窗口。")

(tbl:set-key 'show-document-window 'global-table
             '((#\c :control) (#\v :control)))

(defun document-window-open-link (link)
  "兼容包装：document 窗口的链接交给统一的 OPEN-LINK。"
  (open-link link))

(defun document-window-link-at (pane x y)
  "The link under (X, Y) in PANE: text box :LINK or a link object via layout."
  (let* ((frame (with-noted-errors ("document-window-link-at:447") (eikonal.clim:pane-frame pane)))
         (source (and frame
                      (typep frame 'document-window)
                      (document-window-current-source frame)))
         (layout (document-window-pane-typeset-layout pane))
         (content-y (- y (- +document-window-inset+
                            (document-window-pane-scroll pane)))))
    (and source layout
         (eikonal.editor.base::%typeset-link-at
          source layout
          (- x +document-window-inset+) content-y))))

(defmethod eikonal.clim:handle-event
    ((pane document-window-pane)
     (event eikonal.clim:pointer-button-press-event))
  "Click a link: copy it to the kill ring (there is no browser integration here)."
  (let ((link (document-window-link-at
               pane (eikonal.clim:pointer-event-x event)
               (eikonal.clim:pointer-event-y event))))
    (when link
      (document-window-open-link link)
      t)))
