;;; 滚动/框架事件、光标可见性、编辑区几何。
;;; frame 定义见 GUI.LISP。
(cl:in-package #:eikonal.editor.base)

(defvar *frame-output-sink* nil
  "帧的 `*standard-output*` 丢弃流；见下面的 FRAME-STANDARD-OUTPUT-STREAM 方法。

一个进程只开一扇窗（见 `EIKONAL` 的构造），所以这里直接用全局流就够，不必按 frame
各存一份；真要多窗再挪进 frame 槽。")

(defmethod frame-standard-output-stream ((frame eikonal))
  "eikonal 的命令循环不往任何窗格写 `*standard-output*`。

CLIM 的 GENERATE-PANES 会把 FRAME-STANDARD-OUTPUT 设成布局里第一个
application-pane（本窗口实测是 AI 状态栏）。如果命令循环照它绑 `*standard-output*`，
帧线程上任何一句 FORMAT —— ASDF 的 `; compiling file` / `; wrote ... .fasl` 尤其多 ——
都会被这块**上屏**窗格记成输出记录画出来，铺满整幅窗口：用户 2026-11-21 报的「输入任务
之后整个界面输出成 fasl 编译信息」，以及 2026-11-20 那几轮「绑了 stream 还在冒 fasl
行」，根因都是这一格。

换成空 broadcast stream 后，帧线程的 STDOUT 没有任何地方可画。注意**不能**换成一块
没 graft 的 APPLICATION-PANE：往没 graft 的 sheet 写会直接 `Sheet ... is not grafted`
（2026-11-21 离屏实测），那比画花更糟。真正的诊断请走 `*error-output*`（终端）或
EVAL-LOG。"
  (or *frame-output-sink*
      (setf *frame-output-sink* (make-broadcast-stream))))

;;; ---------------------------------------------------------------------------
;;; 启动第一帧诊断（用户 2026-12-14「刚启动 eikonal 背景偏灰，动两下才正常」，重启后仍发灰）
;;;
;;; 窗口起来之后、**用户还没碰任何键**的时候，按 0.4s / 1.6s 各抓一次 mirror 的整窗
;;; 主色表和外接框，写进临时诊断目录的 startup-frame.txt。目的是把「灰」落到像素上：
;;; 灰的是整个窗口、某个窗格、还是窗格缝；灰是 #F5F5F5(white-smoke) 还是别的。
;;; 诊断本身不改任何显示状态。
;;; ---------------------------------------------------------------------------

(defvar *startup-frame-snapshots-p* t
  "启动后是否记录首帧像素诊断；默认开，几十毫秒一次扫描，见 `note-startup-frame-snapshots`。")

(defun startup-frame-state-file ()
  "启动首帧诊断文件：`<cache>/eikonal/logs/startup-frame.txt`。

诊断是缓存/日志，不放 `~/.eikonal.d/`（同步的用户状态）。"
  (merge-pathnames "startup-frame.txt"
                   (eikonal.chat:chat-diagnostic-directory)))

(defun startup-frame-colors (frame &optional (step 7))
  "整窗主色表 ((hex 计数 (x1 y1 x2 y2)) ...)，按计数降序；没有 mirror 时答 NIL。"
  (let* ((top (eikonal.clim:frame-top-level-sheet frame))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (when image
      (let ((array (eikonal.clim.extensions:pattern-array image))
            (width (eikonal.clim:pattern-width image))
            (height (eikonal.clim:pattern-height image))
            (boxes (make-hash-table :test 'eql)))
        (loop for y from 0 below height by step do
          (loop for x from 0 below width by step do
            (let* ((color (ldb (byte 24 0) (aref array y x)))
                   (box (gethash color boxes)))
              (if box
                  (setf (aref box 0) (min (aref box 0) x)
                        (aref box 1) (min (aref box 1) y)
                        (aref box 2) (max (aref box 2) x)
                        (aref box 3) (max (aref box 3) y)
                        (aref box 4) (1+ (aref box 4)))
                  (setf (gethash color boxes) (vector x y x y 1))))))
        (sort (loop for color being the hash-keys of boxes using (hash-value box)
                    collect (list (format nil "#~6,'0X" color) (aref box 4)
                                  (list (aref box 0) (aref box 1)
                                        (aref box 2) (aref box 3))))
              #'> :key #'second)))))

(defun note-startup-frame-snapshot (frame label)
  "把这一刻的整窗主色写一行到 `startup-frame-state-file`（终端不再打印）。"
  (let ((colors (startup-frame-colors frame)))
    (when colors
      (let* ((limit (min 4 (length colors)))
             (line (format nil "[启动首帧 ~a] ~{~a~^ | ~}"
                           label
                           (loop for (hex count box) in (subseq colors 0 limit)
                                 collect (format nil "~a x~d ~a" hex count box)))))
        (with-noted-errors ()
          ;; 状态目录可能在这次启动时才建（离屏/临时 state dir）；不先建目录会把
          ;; 「路径不存在」当错误报到终端，等于又把首帧诊断漏出来一行。
          (ensure-directories-exist (startup-frame-state-file))
          (with-open-file (out (startup-frame-state-file)
                               :direction :output :if-exists :append
                               :if-does-not-exist :create)
            (format out "~a~%" line)))))))

(defun note-startup-frame-snapshots (frame)
  "窗口刚起来时挂一个后台线程，按 0.4s / 1.6s 各记一次首帧像素。

  不能占用帧线程（用户第一次输入前它就该空闲），mirror 从别的线程读，诊断用途允许
  毫秒级的撕裂。"
  (when *startup-frame-snapshots-p*
    ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
    (ignore-errors
     (let ((delays (list 0.4 1.2)))
       (eikonal.clim.sys:make-process
        (lambda ()
          (let ((elapsed 0))
            (dolist (delay delays)
              (sleep delay)
              (incf elapsed delay)
              (with-noted-errors ()
                (note-startup-frame-snapshot frame (format nil "~dms" (round (* 1000 elapsed))))))))
        :name "startup frame snapshot")))))

;;; ---------------------------------------------------------------------------
;;; 启动期 frame 线程停顿看门狗
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-12-14「刚启动 eikonal 的时候输入框会很卡顿，打字都卡，等一会就好了」。
;;; 首帧像素那两条只能说明「什么时候画出了什么」，说明不了 frame 线程被谁占着。这里
;;; 在前 12 秒里每 50ms 往 frame 线程排一个定时事件：事件被处理时比「该到点」晚了多少，
;;; 就是那一刻 frame 线程被别人占了多久。查完就自动停，日志落在 startup-frame.txt。

(defvar *startup-stall-log* nil
  "启动期停顿记录，最近在前：(:at-ms 距启动毫秒 :late-ms 迟到毫秒)。")
(defvar *startup-stall-due* nil "下一次该被处理的时刻（internal-real-time）。")
(defvar *startup-stall-origin* nil "开始测量的时刻。")
(defvar *startup-stall-until* nil "测到这个时刻为止；NIL = 已停。")
(defparameter +startup-stall-interval+ 0.05)
(defparameter +startup-stall-threshold-ms+ 100)
(defparameter +startup-stall-window-seconds+ 12.0)

(defclass startup-stall-probe-event (eikonal.clim:timer-event) ())

(defun startup-stall-ms (from to)
  (round (* 1000 (- to from)) internal-time-units-per-second))

(defun startup-stall-schedule (sheet)
  (setf *startup-stall-due*
        (+ (get-internal-real-time)
           (round (* +startup-stall-interval+ internal-time-units-per-second))))
  (eikonal.clim.extensions:schedule-event
   sheet
   (make-instance 'startup-stall-probe-event :sheet sheet)
   +startup-stall-interval+))

;;; 只有「晚了多少」还定不了责：要知道那 1.7 秒 frame 线程**在跑什么**。这里从别的线程
;;; 每 50ms 打断它一次，在打断回调里抓自己的栈顶几帧，最后按首帧归并计数。纯诊断，
;;; 窗口结束即停。

(defvar *startup-stack-samples* nil "抓到的栈文本，最近在前。")
(defvar *startup-sample-thread* nil "要采样的线程（frame 线程）。")
(defvar *startup-sampler-process* nil)
(defparameter +startup-sample-interval+ 0.05)

(defun startup-capture-stack ()
  "抓当前线程的栈顶几帧。只在打断回调里调，跑的就是被采样的线程自己。"
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (ignore-errors
   (let ((out (make-string-output-stream)))
     (sb-debug:print-backtrace :stream out :count 14 :start 3)
     (get-output-stream-string out))))

(defun startup-sample-once ()
  (let ((thread *startup-sample-thread*))
    (when thread
      ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
      (ignore-errors
       (sb-thread:interrupt-thread
        thread
        (lambda ()
          (push (startup-capture-stack) *startup-stack-samples*)))))))

(defun startup-sampler-start ()
  (when (and *startup-sample-thread* *startup-stall-until*
             (null *startup-sampler-process*))
    (setf *startup-sampler-process*
          (eikonal.clim.sys:make-process
           (lambda ()
             (loop while (and *startup-stall-until*
                              (< (get-internal-real-time) *startup-stall-until*))
                   do (sleep +startup-sample-interval+)
                      (startup-sample-once))
             (setf *startup-sampler-process* nil))
           :name "startup stack sampler"))))

(defun startup-sample-head-line (sample)
  "一份栈文本里第一行真正的帧。

`sb-debug:print-backtrace' 的第一行是 `Backtrace for: #<THREAD ...>' 抬头 —— 上一版
只按「非空且不含 INTERRUPT/SPAWN」挑，结果 226 份样本全归到那条抬头上，归并表等于没
用。帧行是 `N: (函数 ...)'：以数字开头且含 `: ('。"
  (with-input-from-string (in sample)
    (loop for line = (read-line in nil nil)
          while line
          do (let ((text (string-trim '(#\Space #\Tab) line)))
               (when (and (> (length text) 3)
                          (digit-char-p (char text 0))
                          (search ": (" text))
                 (return text))))))

(defun startup-stack-tally ()
  "按首帧归并样本，答 ((计数 . 帧文本) ...)，计数降序。"
  (let ((table (make-hash-table :test #'equal)))
    (dolist (sample *startup-stack-samples*)
      (let ((head (and sample (startup-sample-head-line sample))))
        (when head (incf (gethash head table 0)))))
    (sort (loop for key being the hash-keys of table using (hash-value n)
                collect (cons n key))
          #'> :key #'car)))

(defun startup-stall-arm (frame)
  "开始测启动期 frame 线程停顿；窗口没有 top-level sheet 时什么都不做。"
  (let ((sheet (with-noted-errors () (eikonal.clim:frame-top-level-sheet frame))))
    (when sheet
      (setf *startup-stall-log* nil
            *startup-stack-samples* nil
            *startup-sampler-process* nil
            *startup-sample-thread* sb-thread:*current-thread*
            *startup-stall-origin* (get-internal-real-time)
            *startup-stall-until*
            (+ (get-internal-real-time)
               (round (* +startup-stall-window-seconds+ internal-time-units-per-second))))
      (with-noted-errors () (startup-stall-schedule sheet))
      (with-noted-errors () (startup-sampler-start)))))

(defun startup-stall-write-log ()
  "把停顿表和栈样本归并落到启动首帧那行文件里（追加）。"
  (when (or *startup-stall-log* *startup-stack-samples*)
    (with-noted-errors ()
      (with-open-file (out (startup-frame-state-file)
                           :direction :output :if-exists :append :if-does-not-exist :create)
        (format out "[启动停顿] ~d 次 >~dms~%" (length *startup-stall-log*)
                +startup-stall-threshold-ms+)
        (dolist (entry (reverse *startup-stall-log*))
          (format out "  启动后 ~dms 处晚了 ~dms~%"
                  (getf entry :at-ms) (getf entry :late-ms)))
        (let ((tally (startup-stack-tally)))
          (format out "[启动采样] frame 线程栈顶 ~d 份样本，最热的 ~d 个~%"
                  (length *startup-stack-samples*) (min 15 (length tally)))
          (loop for (count . line) in tally
                for i from 1 to 15
                do (format out "  ~4dx ~a~%" count line)))))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event startup-stall-probe-event))
  (declare (ignore event))
  (let* ((now (get-internal-real-time))
         (late (and *startup-stall-due* (startup-stall-ms *startup-stall-due* now))))
    (when (and late *startup-stall-origin*
               (>= late +startup-stall-threshold-ms+))
      (push (list :at-ms (startup-stall-ms *startup-stall-origin* now) :late-ms late)
            *startup-stall-log*)
      (when (> (length *startup-stall-log*) 40)
        (setf *startup-stall-log* (subseq *startup-stall-log* 0 40))))
    (cond
      ((and *startup-stall-until* (< now *startup-stall-until*))
       (with-noted-errors () (startup-stall-schedule sheet)))
      (t
       (setf *startup-stall-until* nil *startup-stall-due* nil)
       (startup-stall-write-log)))
    nil))

(defmethod eikonal.clim:adopt-frame :after (frame-manager (frame eikonal))
  (declare (ignore frame-manager))
  (note-eikonal-frame frame)
  (install-smex-gesture-hooks)
  ;; 记成「最近接管的窗口」：模型向人提问时（见 QUESTIONS.LISP）按会话找不到窗口就回落
  ;; 到它。
  (%chat-call "NOTE-CHAT-FRAME" frame)
  ;; **先把宽度要求按初始状态对齐**（编辑区默认收着）：不然 split rack 还带着
  ;; MAKE-PANE 时给的 *EDITOR-PANE-WIDTH* / 孩子最小宽，布局会把它撑到 309 宽放在
  ;; 窗口右缘外，整棵树的最小宽也跟着变大（帮助整窗时尤其明显）。
  (sync-pane-widths frame *window-width*)
  ;; 按**目标**尺寸排一次，再手工摆一次（见 WINDOWS.LISP 的 PLACE-WINDOWS：
  ;; 这个 frame 上的布局引擎摆放不一致，不能只靠它）。
  (eikonal.clim:layout-frame frame *window-width* *window-height*)
  (relayout-frame frame)
  ;; 初始化文件里可能已经 (load-theme ...)；EIKONAL_THEME 也要在开窗前读。把当前主题
  ;; 落到刚布好的窗格上，深色主题从第一帧起就是深底。
  (with-noted-errors () (apply-theme-to-frame frame))
  (let ((pane (with-noted-errors () (eikonal.clim:find-pane-named frame 'stuff))))
    (when (and (typep pane 'eikonal.editor.surface:document-surface-pane)
               (not (frame-main-surface-pane frame)))
      (setf (frame-main-surface-pane frame) pane
            (frame-main-surface-session frame)
            (eikonal.editor.surface:document-surface-session pane))))
  ;; TB1：启动窗口里的第一页也是标签（*scratch* 或 EIKONAL_OPEN_FILE 打开的页）。
  (when (fboundp 'note-current-page-tab)
    (with-noted-errors () (funcall (symbol-function 'note-current-page-tab) frame)))
  ;; UC2：主编辑焦点从开窗起就是 FM4 active path 的叶子。没有这一步时，manager
  ;; 只有注册过的 pane context、active-id 仍是 NIL，CURRENT-BINDING 也就没有叶子；
  ;; 点击/C-x o 之后才“突然”出现。放在 adopt-frame 的末尾，pane/session 已就位。
  (let ((main (frame-main-surface-pane frame)))
    (when (typep main 'eikonal.editor.surface:document-surface-pane)
      (with-noted-errors ()
        (eikonal.editor.surface:frame-focus-activate-pane frame main))))
  ;; T8d-3：语法视图层已删；窗格不再需要登记 view（TB1 的标签表来自 FRAME-TABS）。
  ;; 主题已经落到窗格上了，但**屏幕上那一帧可能还是主题之前的**：窗口在 ADOPT 之前就
  ;; 已经上一次屏，逐窗格的 `redisplay-frame-pane :force-p t` 只要有一块还没 graft（启动
  ;; 早期常见，2026-12-13 崩溃日志里就是 CHAT-TRANSCRIPT-SURFACE-PANE not grafted），
  ;; 那一块就还留着端口默认的灰底，直到下一次输入触发整帧重画 —— 用户 2026-12-14 报
  ;; 「刚启动背景偏灰色，动两下就正常了」。这里在 ADOPT 收尾处整帧强制重画一次。
  (with-noted-errors () (eikonal.clim:redisplay-frame-panes frame :force-p t))
  (note-startup-frame-snapshots frame)
  ;; 同时测「启动那几秒 frame 线程被谁占着」：首帧像素说明不了按键为什么卡。
  (with-noted-errors () (startup-stall-arm frame))
  frame)

;;; ---------------------------------------------------------------------------
;;; FM1.3：OS/frame 焦点
;;; ---------------------------------------------------------------------------
;;;
;;; `frame-focus-state` 是 EIKONAL.FOCUS 的状态源；只有 :active frame 的 binding
;;; 收键盘。SDL3 后端会发 focus-gained / focus-lost；这里保证重新获得焦点时把
;;; port focus 还给 activity pane，不把它留在 top-level sheet 上（否则 alt-tab
;;; 回来键会丢）。

(defmethod eikonal.focus:frame-focus-state ((frame eikonal))
  (frame-os-focus-state frame))

(defmethod eikonal.focus:frame-visibility ((frame eikonal))
  (slot-value frame 'visibility))

(defmethod (setf eikonal.focus:frame-visibility) (value (frame eikonal))
  (check-type value (member :visible :obscured :minimized :hidden))
  (setf (slot-value frame 'visibility) value)
  value)

(defun frame-document-surface-panes (frame)
  "FRAME 顶层树里的 DOCUMENT-SURFACE-PANE，含浮层/聊天窗格。"
  (let ((panes '()))
    (labels ((walk (sheet)
               (when sheet
                 (when (typep sheet 'eikonal.editor.surface:document-surface-pane)
                   (push sheet panes))
                 ; swallow-ok: 焦点切换的树遍历遇到半拆的窗格时跳过子树。
                 (dolist (child (ignore-errors (eikonal.clim:sheet-children sheet)))
                   (walk child)))))
      ; swallow-ok: a half-torn frame may have no top-level sheet; pane discovery yields an empty list
      (walk (ignore-errors (eikonal.clim:frame-top-level-sheet frame))))
    panes))

(defun refresh-frame-focus-chrome (frame)
  "只刷新随 OS 焦点变色的部分：文档光标/选区，以及登记过的浮层。

不调用整帧 `REDISPLAY-FRAME-PANES`：焦点状态只改这些 chrome，正文/布局不需要重排。
浮层里的问题框画在转录 surface 上（没有独立 pane），由上面的文档 surface 刷新覆盖。
"
  (dolist (pane (frame-document-surface-panes frame))
    (when (eikonal.clim:sheet-grafted-p pane)
      ; swallow-ok: 焦点切换的局部 chrome 刷新；失败不影响焦点状态。
      (with-noted-errors ()
        (eikonal.editor.surface:document-surface-refresh-chrome pane))))
  (dolist (entry (frame-chat-overlays frame))
    (let ((pane (getf entry :pane)))
      (when (and pane
                 (not (typep pane 'eikonal.editor.surface:document-surface-pane))
                 (eikonal.clim:sheet-grafted-p pane))
        ; swallow-ok: 浮层的局部重画；失败不影响焦点状态。
        (with-noted-errors ()
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defmethod eikonal.focus:handle-frame-focus ((frame eikonal) state)
  (check-type state (member :active :inactive))
  (let ((changed-p (not (eq (frame-os-focus-state frame) state))))
    (setf (frame-os-focus-state frame) state)
    ;; 光标的 active/inactive、选区/当前项的蓝/灰都从这里读；状态一变就重画，
    ;; 否则失焦后画面还停在上一帧的蓝色高亮。
    (when (and changed-p
               ; swallow-ok: 焦点/启动早期的重画降级；状态已更新，不阻断事件循环。
               (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
      ; swallow-ok: 焦点切换时的视觉刷新；失败不影响焦点状态本身。
      (with-noted-errors () (refresh-frame-focus-chrome frame))))
  state)

(defmethod eikonal.clim:handle-event :after
    ((sheet eikonal.clim.extensions:top-level-sheet-mixin)
     (event eikonal.clim.backend:window-manager-deiconify-event))
  "恢复窗口：可见性回到 :visible；真正的 :active 等 WM focus-gained。"
  (declare (ignore event))
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (setf (eikonal.focus:frame-visibility frame) :visible)
      (when (eq (eikonal.focus:frame-focus-state frame) :active)
        (eikonal.focus:handle-frame-focus frame :inactive)))))

(defmethod eikonal.clim:handle-event :after
    ((sheet eikonal.clim.extensions:top-level-sheet-mixin)
     (event eikonal.clim.backend:window-manager-iconify-event))
  "最小化：visibility :minimized + focus :inactive；保留 binding/不更新 IME。"
  (declare (ignore event))
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (setf (eikonal.focus:frame-visibility frame) :minimized)
      (eikonal.focus:handle-frame-focus frame :inactive))))

(defmethod eikonal.clim:handle-event :after
    ((sheet eikonal.clim.extensions:top-level-sheet-mixin)
     (event eikonal.clim.extensions:window-manager-focus-lost-event))
  "OS 失焦：标 :inactive；不搬 binding、不重放整帧。
CLIM/SDL3 在 focus-lost 时已经丢掉 IME preedit（NOTE-TEXT-EDITING），这里补状态。
恢复由 focus-gained 把 port focus 还给 activity pane。"
  (declare (ignore event))
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (eikonal.focus:handle-frame-focus frame :inactive)
      ;; 失焦时 IME composition 被 CLIM/SDL3 丢掉，锚点也清掉，避免报旧坐标。
      (remhash frame *frame-ime-anchors*))))

(defmethod eikonal.clim:handle-event :around
    ((sheet eikonal.clim.extensions:top-level-sheet-mixin)
     (event eikonal.clim:key-press-event))
  "非 OS-active frame 不收键盘事件（FM1.3）。"
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (if (and (typep frame 'eikonal)
             (not (eikonal.focus:frame-accepts-key-p frame)))
        nil
        (call-next-method))))

(defmethod eikonal.clim:handle-event :after
    ((sheet eikonal.clim.extensions:top-level-sheet-mixin)
     (event eikonal.clim.extensions:window-manager-focus-event))
  "OS 焦点回来时：标 :active；真正从失焦恢复时把键盘焦点还给 activity pane。

只在“之前不是 active”的恢复上接管；启动/重复 focus-gained 不抢用户焦点。
`ACTIVATE-SHEET-INPUT-FOCUS`/`DEACTIVATE-SHEET-INPUT-FOCUS` 是 CLIM 的公共入口，
所以不能靠 current == sheet 判断。"
  (declare (ignore event))
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      (let ((was-active (eq (eikonal.focus:frame-focus-state frame) :active)))
        (eikonal.focus:handle-frame-focus frame :active)
        ;; FM1.3：只有 OS-active frame 收键；其它已 adopt 的 eikonal frame 标
        ;; :inactive。frame-manager 不一定共享，所以用自己的 registry。
        (dolist (other *eikonal-frames*)
          (when (and (not (eq other frame))
                     (typep other 'eikonal)
                     ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
                     (eq (ignore-errors (eikonal.clim:frame-state other)) :enabled))
            (eikonal.focus:handle-frame-focus other :inactive)))
        (unless was-active
          (apply-focus-target-port-focus frame))))))

(defun apply-focus-target-port-focus (frame)
  "把 port 键盘焦点交给 FRAME 当前 FOCUS-TARGET 的 pane（FM1.7.5 唯一包装）。

OS focus-gained、点击换分窗都走这里；模态浮层打开时不抢焦点（浮层的 binding
自己拥有 port focus）。这里仍是 `PORT-KEYBOARD-INPUT-FOCUS` 的写点，但调用方
不再各自拼 caret-pane/`present-pane` 的 `or`。
"
  (when (typep frame 'eikonal)
    ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
    (let* ((port (ignore-errors (eikonal.clim:port frame)))
           ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
           (target (and port (ignore-errors
                               (eikonal.editor.surface:focus-target frame))))
           (pane (and target
                      ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
                      (or (ignore-errors (focus-target-caret-pane target))
                          ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
                          (ignore-errors (focus-target-present-pane target)))))
           ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
           (modal (ignore-errors
                    (find-if (lambda (entry) (getf entry :modal))
                             (frame-chat-overlays frame)))))
      (when (and port pane (null modal))
        (eikonal.clim:activate-sheet-input-focus pane)
        pane))))

(defvar *frame-ime-anchors* (make-hash-table :test #'eq)
  "frame -> 最近一次 IME 锚点 plist（:pane :rect）。")

(defun note-frame-ime-anchor (pane x y width height)
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame pane))))
    (when (typep frame 'eikonal)
      (setf (gethash frame *frame-ime-anchors*)
            (list :pane pane :rect (list x y width height))))))

(defun read-focus-gesture (focus &key timeout)
  "从 FOCUS 的 binding event-target 读一个 gesture（FM1.4）。

isearch 用这个，而不是再自己问 isearch-pane；binding 的 event-target 是唯一答案。
"
  (let ((target (and focus
                     (eikonal.focus:current-binding focus)
                     (eikonal.focus:binding-event-target
                      (eikonal.focus:current-binding focus)))))
    (if timeout
        (eikonal.clim:read-gesture :stream target :timeout timeout)
        (eikonal.clim:read-gesture :stream target))))

(defun unread-focus-gesture (focus gesture)
  "把 GESTURE 放回 FOCUS 的 binding event-target。"
  (let ((target (and focus
                     (eikonal.focus:current-binding focus)
                     (eikonal.focus:binding-event-target
                      (eikonal.focus:current-binding focus)))))
    (when target
      (eikonal.clim:unread-gesture gesture :stream target))))

(defun install-smex-gesture-hooks ()
  "smex 可能比 gui-events 晚加载；运行时再装 binding 读键钩子。"
  (let ((package (find-package "EIKONAL.SMEX")))
    (when package
      (let ((reader (find-symbol "*SMEX-FOCUS-GESTURE-READER*" package))
            (unreader (find-symbol "*SMEX-FOCUS-GESTURE-UNREADER*" package)))
        (when (and reader (boundp reader))
          (set reader #'read-focus-gesture))
        (when (and unreader (boundp unreader))
          (set unreader #'unread-focus-gesture))))))

(defun refresh-ui-scale (scale)
  "运行中改 UI scale：同步缩放基础字号，重算外观并让 surface 重新排版。"
  (let* ((old *ui-scale*)
         (ratio (if (and (numberp old) (plusp old)) (/ scale old) 1.0)))
    (setf *ui-scale* scale
          +base-font-size+ (max 8 (round (* +base-font-size+ ratio))))
    (eikonal.appearance:apply-appearance)
    (when (fboundp 'apply-font-state)
      (apply-font-state))
    (dolist (frame *eikonal-frames*)
      ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
      (when (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled)
        (let ((panes (remove-duplicates
                      ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
                      (append (ignore-errors
                                (list (eikonal.editor.base:frame-main-surface-pane frame)))
                              ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
                              (ignore-errors
                                (eikonal.editor.base:frame-main-surface-extra-panes frame)))
                      :test #'eq)))
          (dolist (pane panes)
            (when pane
              ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
              (ignore-errors
                (eikonal.editor.surface:document-surface-invalidate-layout pane))))
          ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
          (ignore-errors (eikonal.editor.base:relayout-frame frame))
          ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
          (ignore-errors
            (eikonal.clim:redisplay-frame-panes frame :force-p t))))))
  scale)

;;; ---------------------------------------------------------------------------
;;; FM1.7.6：桌面缩放轮询 + 防抖 refresh-ui-scale
;;; ---------------------------------------------------------------------------
;;;
;;; 显示缩放事件并不覆盖所有桌面环境，所以仍保留一条问桌面配置的路径。
;;; `desktop-scale-factor` 已带 2s 缓存；这里每 5s 轮询一次，**连续两次**读到
;;; 同一个新值才应用，避免 xrdb/gsettings 抖动或缩放动画中途改字号。

(defclass scale-poll-event (eikonal.clim:timer-event) ())

(defparameter +scale-poll-seconds+ 5)
(defparameter +scale-poll-stable-count+ 2)

(defvar *scale-poll-pending* nil
  "轮询中的候选缩放 (scale . count)；连续 COUNT 次相同才应用。")

(defvar *scale-poll-baseline* nil
  "上一次桌面缩放读数；NIL 表示还没建立基线。

这个值和 `*UI-SCALE*` 不是一回事：后者是布局设计比例（默认 0.7，可由
EIKONAL_UI_SCALE 显式指定），桌面缩放只是用来按比值跟随系统缩放的变化。
启动后的第一次轮询只记基线，不会把 0.7 改成桌面的 1.125；否则源码重载时
按新比例重算的常量（例如 +CHAT-ICON-BOX+、鲸鱼方框）会比正文大一圈
（用户 2026-12-15 报「聊天面板图标/鲸鱼尾巴突然变大」）。")

(defvar *scale-poll-latest* nil
  "后台探测到的最新桌面缩放；NIL 表示还没测过。

桌面缩放要起 xrdb/gsettings 子进程（本机实测一次约 120ms）。以前这段在 frame
线程的定时事件里同步跑，每 5 秒就卡一下；现在放到后台线程，定时事件只读这里。")

(defvar *scale-poll-worker-running* nil)
(defvar *scale-poll-worker-lock*
  (eikonal.clim.sys:make-lock "eikonal scale poll")
  "护 *SCALE-POLL-LATEST* 与 *SCALE-POLL-WORKER-RUNNING*。")

(defun %scale-poll-worker-run ()
  "在后台线程探测一次桌面缩放并发布结果；不碰任何 GUI/排版状态。"
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((scale (ignore-errors (desktop-scale-factor))))
    (when (and (realp scale) (plusp scale))
      (eikonal.clim.sys:with-lock-held (*scale-poll-worker-lock*)
        (setf *scale-poll-latest* scale)))))

(defun %scale-poll-kick ()
  "启动一次后台桌面缩放探测（同一时刻最多一个）；绝不阻塞 frame 线程。"
  (let ((start nil))
    (eikonal.clim.sys:with-lock-held (*scale-poll-worker-lock*)
      (unless *scale-poll-worker-running*
        (setf *scale-poll-worker-running* t
              start t)))
    (when start
      (handler-case
          (eikonal.clim.sys:make-process
           (lambda ()
             (unwind-protect
                  (%scale-poll-worker-run)
               (eikonal.clim.sys:with-lock-held (*scale-poll-worker-lock*)
                 (setf *scale-poll-worker-running* nil))))
           :name "eikonal scale poll")
        (error ()
          (eikonal.clim.sys:with-lock-held (*scale-poll-worker-lock*)
            (setf *scale-poll-worker-running* nil)))))
    nil))

(defun scale-poll-schedule (frame)
  "给 FRAME 排下一次缩放宽高轮询；重复排由调用方保证幂等（每 tick 只排一颗）。"
  (when (typep frame 'eikonal)
    ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
    (ignore-errors
      (eikonal.clim.extensions:schedule-event
       (eikonal.clim:frame-top-level-sheet frame)
       (make-instance 'scale-poll-event
                      :sheet (eikonal.clim:frame-top-level-sheet frame))
       +scale-poll-seconds+))))

(defun %scale-poll-apply (scale)
  "把一个桌面缩放读数按原有防抖规则应用到 `*UI-SCALE*`。

返回应用的 scale，没动作给 NIL。第一次调用只记录基线，不改变 `*UI-SCALE*` ——
默认的 0.7 不是桌面缩放，不该被轮询一上来就改成 1.125。"
  (when (and (realp scale) (plusp scale))
    (cond
      ((null *scale-poll-baseline*)
       (setf *scale-poll-baseline* scale)
       nil)
      ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
      ((ignore-errors (= scale *scale-poll-baseline*))
       ;; 回到/停在基线：没应用完的候选作废。
       (setf *scale-poll-pending* nil)
       nil)
      ((and *scale-poll-pending*
            ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
            (ignore-errors (= scale (car *scale-poll-pending*))))
       (let ((count (1+ (cdr *scale-poll-pending*))))
         (if (>= count +scale-poll-stable-count+)
             (let ((target (and (numberp *ui-scale*) (plusp *ui-scale*)
                                (* *ui-scale* (/ scale *scale-poll-baseline*)))))
               (setf *scale-poll-pending* nil
                     *scale-poll-baseline* scale)
               (and target (refresh-ui-scale target)))
             (progn
               (setf *scale-poll-pending* (cons scale count))
               nil))))
      (t
       (setf *scale-poll-pending* (cons scale 1))
       nil))))

(defun maybe-refresh-ui-scale ()
  "现场读一次桌面缩放并按防抖规则应用。

这是给测试/直接调用者的同步入口；运行中的 5s 轮询走后台探测
（`%SCALE-POLL-KICK`）和 `MAYBE-REFRESH-UI-SCALE-FROM-LATEST`，不在 frame 线程
起 xrdb/gsettings 子进程。"
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (%scale-poll-apply (ignore-errors (desktop-scale-factor))))

(defun maybe-refresh-ui-scale-from-latest ()
  "应用后台线程最近一次桌面缩放读数；不读桌面、不起子进程。"
  (let ((scale (eikonal.clim.sys:with-lock-held (*scale-poll-worker-lock*)
                 *scale-poll-latest*)))
    (%scale-poll-apply scale)))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event scale-poll-event))
  (declare (ignore event))
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (let ((frame (ignore-errors (eikonal.clim:pane-frame sheet))))
    (when (and (typep frame 'eikonal)
               ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
               (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
      ;; 探测在后台线程；本事件只应用上一拍的结果，避免 frame 线程每 5s 起一次
      ;; xrdb/gsettings 子进程（本机实测一次约 120ms，期间按键/鼠标都排在后面）。
      (%scale-poll-kick)
      (maybe-refresh-ui-scale-from-latest)))
  ;; 总是排下一颗：frame 暂时 :inactive 也要继续看（恢复时才有正确字号）。
  ; swallow-ok: UI 事件/焦点/缩放/启动诊断的降级路径；失败不能停命令循环，正文数据另行记录
  (scale-poll-schedule (ignore-errors (eikonal.clim:pane-frame sheet))))

(defun frame-ime-anchor (frame)
  (gethash frame *frame-ime-anchors*))

(defvar *eikonal-frames* '()
  "已 adopt 的 eikonal frame；多 frame 焦点路由用（frame manager 不一定共享）。")

(defun note-eikonal-frame (frame)
  (when (typep frame 'eikonal)
    (pushnew frame *eikonal-frames* :test #'eq)
    (scale-poll-schedule frame))
  frame)

(defmethod eikonal.clim:disable-frame :after ((frame eikonal))
  "禁用/隐藏：visibility :hidden + focus :inactive；binding 保留。"
  (setf (eikonal.focus:frame-visibility frame) :hidden)
  (eikonal.focus:handle-frame-focus frame :inactive))

(defmethod eikonal.clim:enable-frame :after ((frame eikonal))
  "从隐藏恢复：visibility :visible；真正 :active 等 WM focus-gained。"
  (setf (eikonal.focus:frame-visibility frame) :visible))

(defmethod eikonal.clim:frame-exit :after ((frame eikonal))
  "frame 退出后从多 frame 焦点 registry 摘掉。"
  (when (fboundp 'forget-frame-tab-watchers)
    ; swallow-ok: frame-exit cleanup is best-effort; the tab watchers are also dropped with the frame
    (ignore-errors (funcall (symbol-function 'forget-frame-tab-watchers) frame)))
  (setf *eikonal-frames* (remove frame *eikonal-frames* :test #'eq)))

(defun caret-shown-p (pane)
  "PANE 上该不该画光标：只有 FOCUS-TARGET 的 CARET-PANE 画一根。

光标是「字会打到这里」的那个记号，而一个缓冲区的 point 属于缓冲区，凡是显示它的窗格
都会照着它画一个。这对编辑区的分窗是对的（同一个缓冲区、同一个位置），对聊天输入框
就不对了 —— 它是一块真文本窗格，自己的 point 会亮起第二个光标，而编辑区那个还在。
所以只留焦点对象指定的那一块：分区出来的其它窗格是**被动视图**。

**焦点在对话区时，输入框/编辑区一个光标也不画**：CARET-PANE 这时就是对话区那块
surface；反过来，关掉对话区焦点，光标自然回到输入框/编辑区。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (modal (and (typep frame 'eikonal)
                     (find-if (lambda (entry) (getf entry :modal))
                              (frame-chat-overlays frame)))))
    (or (not (typep frame 'eikonal))
        ;; FM1.2：模态（问题框/M-x/ASK-PANE）隐藏底层 caret；选中行/高亮是唯一的
        ;; 视觉光标。
        (and (null modal)
             ;; surface 自己画光标（DOCUMENT-SURFACE-DISPLAY）；这里只要回答「这块
             ;; 窗格现在该不该有光标」，surface 与文本窗格同一套焦点规则。
             (eq pane (focus-target-caret-pane
                       (eikonal.editor.surface:focus-target frame)))))))

(defun editor-window (frame)
  "编辑器那一块当前窗格。

**与 PRESENT-WINDOW 分开**：字交给聊天输入框之后，PRESENT-WINDOW 指的是输入框（打字要
打到那儿），而「当前页面」「当前标签页」「往哪块分区」说的都是**编辑区** —— 它们都该看
这个。窗口分区出来的多块窗格里，「当前那一块」这棵树原本认的就是第一块（见 BUFFER-SWITCH.LISP
的 FRAME:PRESENT-BUFFER 那段说明）。"
  (first (eikonal.clim.esa.frame:windows frame)))

(defun frame-chat-column-width* (frame)
  "这帧实际要用的聊天列宽：用户拖过就用他的选择，否则用默认 *CHAT-PANEL-WIDTH*。

只对 EIKONAL frame 生效；别的 frame（文档窗口等）永远拿默认值。"
  (or (and (typep frame 'eikonal) (frame-chat-column-width frame))
      *chat-panel-width*))

(defun window-column-widths (width chat-visible editor-visible
                             &optional help-full
                               (chat-panel-width *chat-panel-width*))
  "窗口宽 WIDTH 时，左聊天列 / 中分界线 / 右编辑区各应占多宽。

**纯函数，三个调用方共用**：SYNC-PANE-WIDTHS 按它设 space requirement，
PLACE-WINDOWS 按它摆 region，PRESENT-WINDOW 按它判断编辑区是不是**真的**还有地方。
以前三处各算一遍，窗口缩到 500 时 `(- width 560 1)` 是 -61，直接传给 CLIM，最后得到
「聊天列仍 560 宽、编辑区从 x=561 起伸出窗口」的怪状态。

宽度先夹到 >= 0；编辑区藏起来时聊天列整幅，聊天列藏起来时编辑区整幅。"
  (let* ((separator (if (and chat-visible editor-visible (not help-full))
                        (ui-panel-separator-width)
                        0))
         (chat (cond ((or (not chat-visible) help-full) 0)
                     ((not editor-visible) width)
                     (t (min chat-panel-width
                             (max 0 (- width separator))))))
         (editor (if editor-visible
                     (max 0 (- width chat separator))
                     0)))
    (values chat separator editor)))

(defun editor-area-visible-p (frame)
  "编辑区这一侧**真的**还有宽度可分吗（EDITOR-VISIBLE-P 只是“想显示”）。

窗口窄到编辑区只剩 0 宽时，焦点必须落回聊天输入框：否则字会打进一块看不见的窗格，
屏幕上什么也不动。窗口拉宽之后这里自然又为真，编辑区不用重新开关。"
  (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
         (width (if (and sheet (eikonal.clim:sheet-grafted-p sheet))
                    (round (eikonal.clim:bounding-rectangle-width sheet))
                    *window-width*)))
    (multiple-value-bind (chat separator editor)
        (window-column-widths width
                              (frame-chat-visible-p frame)
                              (frame-editor-visible-p frame)
                              (frame-help-full-window-p frame)
                              (frame-chat-column-width* frame))
      (declare (ignore chat separator))
      (plusp editor))))

;;; RD6.2: presentation hit-testing reads the pane's output history before the
;;; application pointer handler runs.  Sync the deferred retained-history move
;;; at this single CLIM frame hook so clicks and hover still see screen
;;; coordinates after a pure-pixel scroll.
(defmethod eikonal.clim:frame-find-innermost-applicable-presentation :around
    ((frame eikonal) input-context stream x y &key event)
  (declare (ignore input-context x y event))
  (let ((surface
          (if (typep stream 'eikonal.editor.surface:document-surface-pane)
              stream
              ; swallow-ok: retained-history sync is display-only; missing surface skips it
              (ignore-errors
                (eikonal.editor.surface:document-surface-pane-of-frame frame)))))
    (when surface
      (eikonal.editor.surface:document-surface-sync-retained-history surface)))
  (call-next-method))

(defmethod eikonal.clim:frame-input-context-button-press-handler :around
    ((frame eikonal) stream button-press-event)
  (declare (ignore button-press-event))
  (let ((surface
          (if (typep stream 'eikonal.editor.surface:document-surface-pane)
              stream
              ; swallow-ok: retained-history sync is display-only; missing surface skips it
              (ignore-errors
                (eikonal.editor.surface:document-surface-pane-of-frame frame)))))
    (when surface
      (eikonal.editor.surface:document-surface-sync-retained-history surface)))
  (call-next-method))
