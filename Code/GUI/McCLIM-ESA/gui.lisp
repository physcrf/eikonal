(cl:in-package #:second-climacs-clim-base)

;;; Initial window size.  The frame is sized from the layout's preferred size,
;;; i.e. the sum of the preferred sizes of the panes, so the scroller height in
;;; the :PANES form below is what really decides how tall it opens.  The
;;; display is 8192x2304, so both of these can be raised a lot.
(defparameter *window-width* 1600)
(defparameter *window-height* 1300)

;;; The info pane and the minibuffer hold a single line, so their height is one
;;; line of the current font plus a little padding - a fixed number would clip
;;; the text as soon as *FONT-SIZE* grows.
(defparameter *status-pane-height* (round (* 1.4 *font-size*)))

(defparameter *info-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass info-pane (info:info-pane)
  ()
  (:default-initargs
   :height *status-pane-height*
   :max-height *status-pane-height*
   :min-height *status-pane-height*
   :text-style *info-pane-text-style*
   :display-function 'display-info
   :incremental-redisplay t))

(defun display-info (frame info-pane)
  ;; PRESENT-WINDOW / CURRENT-BUFFER 在布局早期、或者窗格树正在重排时可能是 NIL
  ;; （frame 还没就绪）。原来这里直接往下用，会报「PRESENT-WINDOW NIL」——info pane
  ;; 是 :INCREMENTAL-REDISPLAY T，会被重画，那个错误**把重画/布局链打断**，于是窗格树
  ;; 有一部分没被摆放（实测：split rack 在 y=66，而第一块分组停在 y=29，正好压在
  ;; modeline 底下）。
  (let ((pane (frame:present-window frame)))
    (if (or (null pane) (null (frame:current-buffer)))
        (format info-pane " ")
        (let* ((clim-view (eikonal.clim:stream-default-view pane))
               (climacs-view (climacs-view clim-view)))
          (format info-pane
                  " ~a (~a)"
                  (utils:name (frame:current-buffer))
                  (base:view-name climacs-view))))))

(defparameter *minibuffer-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass minibuffer-pane (mini:minibuffer-pane)
  ()
  (:default-initargs
   :text-style *minibuffer-pane-text-style*
   :height *status-pane-height*
   :max-height *status-pane-height*
   :min-height *status-pane-height*))

(defun make-gutter-pane ()
  (eikonal.clim:make-pane 'eikonal.clim:application-pane
                  :background eikonal.clim:+gray+
                  :max-width 12
                  :width 12
                  :display-time nil))

(defun make-climacs-pane (gutter)
  (eikonal.clim:make-pane 'text-pane
                  :name 'stuff
                  :left-gutter gutter
                  :default-view eikonal.clim:+textual-view+
                  ;; 窗格的首选尺寸用 +FILL+：它要能**被分**。
                  ;;
                  ;; 以前这里是 *WINDOW-WIDTH* × *WINDOW-HEIGHT*（整窗大小），于是
                  ;; 一块窗格在 rack 里会把宽度全占掉，另一块被挤成 0——窗口分区就是
                  ;; 卡在这里（两块各 800×614 只在数字上成立，画面上仍是一块）。
                  ;; +FILL+ 让 rack 把可用空间平分给各块。
                  ;;
                  ;; 注意：scroller 的注释里说「+FILL+ 到后端会变成 10^18 像素、
                  ;; MAKE-IMAGE 不接受」——那是说 **scroller 自己**的 :HEIGHT 必须给
                  ;; 具体值（下面 :PANES 里就是这样），不是说内容窗格不能用 +FILL+：
                  ;; 布局会把算好的实际尺寸传下去。
                  :width eikonal.clim:+fill+ :height eikonal.clim:+fill+
                  ;; NOTE (incremental redisplay, unfinished): three things are
                  ;; needed and two are still missing -
                  ;;   1. :DISPLAY-TIME must not be NIL, otherwise McCLIM's
                  ;;      PANE-NEEDS-REDISPLAY skips the pane and the display
                  ;;      function is never called (silently, no error).
                  ;;   2. the pane must RECORD its output: with recording off the
                  ;;      unchanged records cannot be replayed after the
                  ;;      WINDOW-CLEAR that the incremental path performs, so
                  ;;      only the lines judged changed survive.
                  ;;   3. the cache value must compare by content (the item
                  ;;      vector needs COERCE to a string first - EQUAL is EQL
                  ;;      for arrays).
                  :display-time nil))

(defun pane-has-attached-view-p (pane)
  (typep (eikonal.clim:stream-default-view pane) 'climacs-clim-view))

(defun detach-view (pane)
  (assert (pane-has-attached-view-p pane))
  (base:hide-view (climacs-view (eikonal.clim:stream-default-view pane)))
  (setf (eikonal.clim:stream-default-view pane) eikonal.clim:+textual-view+))

(defun attach-view (pane view &key replace)
  "把 VIEW 挂到 PANE 上。REPLACE 为真时替换窗格上已有的 view。

替换必须是一次 SETF：先 DETACH-VIEW（它把窗格设回 +TEXTUAL-VIEW+）再挂，中间那一
瞬间窗格是个普通文本视图，而窗格的重画可能在别的线程上跑——它问视图要几何信息，
+textual-view+ 没有方法，于是报 "no applicable method for VIEW-POSITION-AT-PIXEL"。
所以旧 view 只在最后 HIDE 一下（那只是把 window 槽清掉）。"
  (assert (or replace (not (pane-has-attached-view-p pane))))
  (let ((previous (and replace
                       (pane-has-attached-view-p pane)
                       (climacs-view (eikonal.clim:stream-default-view pane)))))
  (base:expose-view view pane)
  (let* ((climacs-clim-view (make-climacs-clim-view view))
         (history (output-history climacs-clim-view)))
    (reinitialize-instance history :stream pane)
    (setf (eikonal.clim:stream-default-view pane) climacs-clim-view)
    (when previous (ignore-errors (base:hide-view previous)))
    ;; 挂上窗格的 view 就是这个 frame 的一个 view：frame:buffers（标签栏、modeline
    ;; 都读它）从 (BASE:VIEWS FRAME) 来。这里必须和 ADOPT-FRAME 推**同一种对象**
    ;; （它推 (CLIMACS-VIEW CLIM-VIEW)），否则列表里混两种 view，帧的两个方法
    ;; （frame:buffers 走 base:analyzer、frame:windows 走 base:window）就各自按
    ;; 自己认的那种去找方法，另一半会抛 NO-APPLICABLE-METHOD。
    ;; 问窗格要 frame，不读 eikonal.clim:*APPLICATION-FRAME*：attach-view 可能被
    ;; 不在 frame 上下文里的代码调到（REPL、脚本），那时那个变量是别的应用。
    (let ((frame (eikonal.clim:pane-frame pane))
          (entry (climacs-view climacs-clim-view)))
      (when (and frame
                 (not (member entry (base:views frame) :test #'eq)))
        (push entry (base:views frame)))))))

;;; We define our own HRACK-PANE as a subclass of the one provided by
;;; CLIM.  We do this so that we can define an :AFTER method on
;;; eikonal.clim:NOTE-SHEET-TRANSFORMATION-CHANGED, specialized to this new
;;; class.  This :AFTER method is used to detect scrolling, and we
;;; then check whether the cursor is outside the viewport, in which
;;; case we move the cursor.
(defclass hrack-pane (eikonal.clim:hrack-pane) ())

;;; 上下分区用同一个理由要有本包子类：HRACK-PANE 的 :AFTER 方法靠这个类认滚动。
(defclass vrack-pane (eikonal.clim:vrack-pane) ())

;;; 文本窗格的可视区高度。scroller 的高度必须给具体值：eikonal.clim:+FILL+ 到后端会变成
;;; 10^18 像素，MAKE-IMAGE 不接受。这个值也决定窗口开多高（见 *WINDOW-HEIGHT*）。
(defparameter *window-scroll-height*
  (- *window-height* (* 2 *status-pane-height*)))

(defun make-scrolled-window (pane)
  "把文本窗格装进它自己的 scroller，返回那个 scroller。

渲染代码（View/Fundamental/view.lisp 的 REPLAY-OUTPUT-RECORD）用
`(eikonal.clim:PANE-VIEWPORT-REGION (eikonal.clim:SHEET-PARENT stream))` 找可视区——它假定窗格的父级就是
scroller。分区之后窗格的父级是 rack，viewport 就取错了：于是只有一块窗格画得出来，
而且是哪一块会翻来覆去（量出来两块的位置其实都对）。所以每块文本窗格都自带一个
scroller，父级永远是 viewport。"
  (eikonal.clim:scrolling (:height *window-scroll-height*) pane))

(eikonal.clim:define-application-frame climacs (frame:frame-mixin
                                        eikonal.clim:standard-application-frame
                                        base:application)
  ((split-rack :accessor frame-split-rack :initform nil
               :documentation "装着文本窗格分组的 rack；窗口分区命令往里加分组。")
   (first-window-group :accessor frame-first-window-group :initform nil
                       :documentation "第一块窗格的分组，等 frame 建好再挂进 split-rack。"))
  ;; 「Buffers」菜单（每项一个缓冲区，点了切过去）+ 开/关；见 tab-bar.lisp。
  ;; 鼠标点击只有菜单栏这条路走得通——别的窗格收不到指针手势。
  (:menu-bar buffer-menu)
  (:panes
   (window
    (let ((buffer (base::make-empty-standard-buffer)))
      (setf (buf:filepath buffer) (first (directory ".")))
      (let* ((gutter (make-gutter-pane))
             (my-pane (make-climacs-pane gutter))
             ;; The scratch buffer is plain text: the fundamental view does no
             ;; syntax analysis and - unlike the Common Lisp view - does not go
             ;; through INCREMENTALIST, which is where spell checking lives, so
             ;; no word is ever spell checked here.
             (view (make-instance 'fundamental-syntax:view :buffer buffer)))
        (setf (eikonal.clim:stream-recording-p my-pane) nil)
        (setf (eikonal.clim:stream-end-of-line-action my-pane) :allow)
        (setf (frame:windows eikonal.clim:*application-frame*) (list my-pane))
        (attach-view my-pane view)
        ;; 只有窗格 rack。**modeline 不在这里**：塞进这个 VERTICALLY 的话它会被摆到
        ;; rack **上面**（实测 modeline 拿到 y=29、rack 被放到 y=66，正好把第一块窗格
        ;; 盖住），所以它是**独立的 frame pane**，由 :LAYOUTS 排在 rack 之后。
        ;;
        ;; 第一块分组在这里就挂进 rack（不延后到 ADOPT-FRAME）：延后的话 rack 在当时是
        ;; 空的，frame 的首选尺寸会缩到只有 modeline 那么高；而且挂进去之后那个分组
        ;; 的位置也不会被重算（实测它一直停在 y=29，而行就画在 modeline 底下）。
        (let ((rack (eikonal.clim:make-pane 'hrack-pane))
              (group (eikonal.clim:make-pane 'hrack-pane)))
          (eikonal.clim:sheet-adopt-child group gutter)
          (eikonal.clim:sheet-adopt-child group (make-scrolled-window my-pane))
          (eikonal.clim:sheet-adopt-child rack group)
          (setf (frame-split-rack eikonal.clim:*application-frame*) rack)
          rack))))
   (status (eikonal.clim:make-pane 'info-pane
                           :width *window-width*
                           :height *status-pane-height*))
   (minibuffer (eikonal.clim:make-pane 'minibuffer-pane :width *window-width*)))
  (:layouts
   (default (eikonal.clim:vertically ()
              window
              status
              minibuffer)))
  (:top-level (top:top-level)))

(defmethod eikonal.clim:note-sheet-transformation-changed :after
    ((pane hrack-pane))
  ;; FRAME:CURRENT-WINDOW 在布局早期可能是 NIL（frame 还没就绪，或者刚分区完窗格树
  ;; 正在重排）。原来这里直接往下传，MOVE-CURSOR-TO-VIEWPORT 会报
  ;; 「PRESENT-WINDOW NIL」—— 那个错误**把整次布局打断**，于是有一部分分组根本没被
  ;; 摆放（实测：第一块窗格的分组停在 y=29，而 rack 在 y=66，差了整整一个 modeline
  ;; 的高度，它画出来的行就压在 modeline 底下）。
  (let ((window (frame:current-window)))
    (when window
      (move-cursor-to-viewport window))))

(defmethod eikonal.clim:adopt-frame :after (frame-manager (frame climacs))
  (declare (ignore frame-manager))
  ;; 按**目标**尺寸排一次，再手工摆一次（见 WINDOWS.LISP 的 PLACE-WINDOWS：
  ;; 这个 frame 上的布局引擎摆放不一致，不能只靠它）。
  (eikonal.clim:layout-frame frame *window-width* *window-height*)
  (layout-after-change frame)
  ;; 菜单栏上每个缓冲区一个条目（浏览器式标签），启动时也要刷一次。
  (refresh-buffer-menu frame)
  (let* ((pane (eikonal.clim:find-pane-named frame 'stuff))
         (clim-view (eikonal.clim:stream-default-view pane))
         (entry (climacs-view clim-view)))
    ;; ATTACH-VIEW 挂上窗格时已经登记过这个 view 了。这里再推一次的话，同一个 view
    ;; 会在 (BASE:VIEWS FRAME) 里出现两次，于是 frame:windows 把同一个窗格数两次
    ;; （刚开一个 frame 就报「两块窗格」，窗口分区因此立刻以为已经分过区）。
    (unless (member entry (base:views frame) :test #'eq)
      (push entry (base:views frame)))))

(defmethod frame:windows ((frame climacs))
  ;; (BASE:VIEWS FRAME) 装的是语法 view（ADOPT-FRAME 就是 push 它的），而
  ;; BASE:WINDOW 只对 climacs 的 clim-view 有方法：直接调会在语法 view 上抛
  ;; NO-APPLICABLE-METHOD，于是「走命令」这条路上的重画整个挂掉（点标签、开新
  ;; 缓冲区都要走它）。没有窗口的 view 跳过就是。
  (loop for view in (base:views frame)
        for window = (ignore-errors (base:window view))
        unless (null window)
          collect window))

(defmethod frame:buffers ((frame climacs))
  ;; :FROM-END T 保留**第一次**出现，标签顺序因此是稳定的——默认保留最后一次，
  ;; 于是每切一次缓冲区，那个标签就跳到最前面（浏览器不这样）。
  (remove-duplicates (loop for view in (base:views frame)
                           for analyzer = (base:analyzer view)
                           collect (base:buffer analyzer))
                     :test #'eq :from-end t))

(defun climacs (&key new-process (process-name "Climacs"))
  (with-open-file (stream
                   (uiop:xdg-config-home "second-climacs" "init.lisp")
                   :if-does-not-exist nil)
    (unless (null stream)
      (load stream)))
  (let ((frame (eikonal.clim:make-application-frame 'climacs)))
    (flet ((run () (eikonal.clim:run-frame-top-level frame)))
      (if new-process
          (eikonal.clim.sys:make-process #'run :name process-name)
          (run)))))

(defmethod eikonal.clim:frame-standard-input ((frame climacs))
  (eikonal.clim:find-pane-named frame 'minibuffer))

(defmethod eikonal.clim:redisplay-frame-panes :after ((frame climacs) &key force-p)
  (declare (ignore force-p))
  (let* ((pane (eikonal.clim:find-pane-named eikonal.clim:*application-frame* 'stuff))
         (clim-view (eikonal.clim:stream-default-view pane)))
    (update-view pane clim-view)))

(defmethod eikonal.clim:execute-frame-command :around ((frame climacs) command)
  (handler-case
      (progn
        (call-next-method)
        ;; This is probably wrong.  All windows may be concerned.
        (let ((pane (frame:current-window)))
          (move-viewport-to-cursor pane)))
    ((or eikonal.cluffer:cluffer-error
         eikonal.text.editing:editing-condition
         base:climacs-error)
        (condition)
      (mini:display-message "~a" condition))))

(defmethod frame:find-applicable-command-table ((frame climacs))
  (let* ((pane (frame:present-window frame))
         (climacs-clim-view (eikonal.clim:stream-default-view pane))
         (climacs-view (climacs-view climacs-clim-view)))
    (command-table climacs-view)))

(defmethod eikonal.clim:frame-exit :around ((frame climacs))
  (with-current-cursor (cursor)
    (let ((buffer (eikonal.cluffer:buffer cursor)))
      (when (and (buf:needs-saving buffer)
                 (handler-case
                     (eikonal.clim:accept 'boolean
                                  :prompt (format nil "Save buffer?"))
                   (error () (progn (eikonal.clim:beep)
                                    (mini:display-message "Invalid answer")
                                    (return-from eikonal.clim:frame-exit nil)))))
        (io:save-buffer buffer))))
  (call-next-method))
