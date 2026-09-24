;;; 浏览器式标签栏与缓冲区菜单：每个缓冲区在窗格顶部画成可点标签，也做成菜单栏
;;; 条目；点击、切换、新建、关闭缓冲区都经 show-buffer 换上该缓冲区的 view。
(cl:in-package #:eikonal.clim.base)

;;; 浏览器式的标签栏：窗口顶部一行标签，每个缓冲区一个，点一下就切过去。
;;;
;;; 「标签」在这里就是一次 CLIM presentation：显示时把每个缓冲区用
;;; WITH-OUTPUT-AS-PRESENTATION 摆成一个标签，点击由
;;; presentation-to-command-translator 翻成 COM-SWITCH-TO-BUFFER 命令——和菜单、
;;; 按钮走同一条路，不用自己处理指针事件，也不用自己算命中测试。
;;;
;;; 每个标签背后是一个 view（见 gui.lisp 的 ATTACH-VIEW）：切标签就是把文本窗格
;;; 的 view 换掉，所以每个缓冲区的光标位置、语法分析状态、undo 都是各留各的。
;;; frame:buffers 从 (base:views frame) 来，所以「有哪些标签」就是「有哪些 view」。

(defparameter *tab-bar-height* (round (* 1.6 *font-size*))
  "标签栏的高度：一行字加一点边距。")

(defclass tab-bar-pane (eikonal.clim:application-pane)
  ()
  (:default-initargs
   :height *tab-bar-height*
   :max-height *tab-bar-height*
   :min-height *tab-bar-height*
   :display-function 'display-tab-bar
   :incremental-redisplay t
   :text-style *info-pane-text-style*))

(defparameter *tab-padding* 7
  "标签左右各留多少像素。")

(defun tab-native-position (pane x y)
  "把窗格坐标 (X, Y) 换成 port 的原生坐标——指针事件有时要的是后者。"
  (multiple-value-bind (nx ny)
      (eikonal.clim:transform-position (eikonal.clim:sheet-native-transformation pane) x y)
    (values (round nx) (round ny))))

(defun tab-regions (pane)
  "每个标签的 (buffer x1 y1 x2 y2)，从左到右。

显示和「点哪儿算这个标签」都从这一份布局来；测试里也可以用它算出该点哪里
（真实的点击走 presentation，不需要这个函数，但坐标必须是同一套）。"
  (let* ((style (eikonal.clim:medium-text-style pane))
         (height (eikonal.clim:bounding-rectangle-height pane))
         (x 4)
         (regions '()))
    (dolist (buffer (frame:buffers (eikonal.clim:pane-frame pane)))
      (let* ((name (eikonal.esclados.utils:name buffer))
             (width (+ (eikonal.clim:stream-string-width pane name :text-style style)
                       (* 2 *tab-padding*))))
        (push (list buffer x 1 (+ x width) (1- height)) regions)
        (incf x (+ width 2))))
    (nreverse regions)))

(defun display-tab-bar (frame pane)
  "把当前 frame 的每个缓冲区画成一个标签，当前那个凸出来。"
  (declare (ignore frame))
  (let* ((current (frame:current-buffer))
         (height (eikonal.clim:bounding-rectangle-height pane))
         (baseline (round (* height 3/4))))
    (dolist (region (tab-regions pane))
      (destructuring-bind (buffer x1 y1 x2 y2) region
        ;; 当前标签用白色抬起来，别的压暗——浏览器里的样子。
        (eikonal.clim:with-output-as-presentation
            (pane buffer 'buffer :single-box t)
          (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                :filled t
                                :ink (if (eq buffer current)
                                         eikonal.clim:+white+
                                         eikonal.clim:+gray+))
          (eikonal.clim:draw-text* pane (eikonal.esclados.utils:name buffer)
                           (+ x1 *tab-padding*) baseline
                           :ink eikonal.clim:+black+))))))

;;; ---------------------------------------------------------------------------
;;; 菜单栏：浏览器式的那些「标签」做成 CLIM 菜单栏里的「Buffers」菜单
;;;
;;; 为什么不用标签栏窗格：CLIM 的指针手势由 frame 的 top-level 读，它把手势交给**当前
;;; 窗格**（文本窗格），别的窗格收不到——标签栏上的 presentation 和 HANDLE-EVENT 都
;;; 不会跑（真鼠标点上去没反应）。菜单栏不是这样：它由 frame manager 建出来
;;; （ADOPT-FRAME-PANES → MAKE-MENU-BAR），点击由菜单自己的机制处理，与 top-level
;;; 无关，所以一定可用。
;;;
;;; 每个缓冲区一项：菜单项不能带命令参数，所以用 :FUNCTION 项把 buffer 和 frame 闭包
;;; 进去（McCLIM 调用它时给 (item stream)，都忽略）。

;; 「Buffers」子菜单的表：项由 REFRESH-BUFFER-MENU 填（DEFINE-COMMAND-TABLE 不收
;; 文档字符串，参数只能成对出现）。
(eikonal.clim:define-command-table buffers-table)

(eikonal.clim:define-command-table buffer-menu
  :inherit-from (climacs)
  :menu (("Buffers" :menu buffers-table)
         ("New buffer" :command com-new-buffer)
         ("Close buffer" :command com-close-buffer)))

(defun refresh-buffer-menu (&optional (frame eikonal.clim:*application-frame*))
  "让菜单栏反映 FRAME 当前的缓冲区。

每个缓冲区是**菜单栏上直接的一个可点条目**（不是二级菜单里的），横着排一行——就是
浏览器式标签的样子。菜单栏是这套 frame 里唯一可靠的鼠标通道。

**为什么用 :ACTION 而不是 :COMMAND/:FUNCTION**：菜单栏的叶子条目在**构造时**就把激活
状态写死进槽里 ✗（`make-menu-button-from-menu-item` 里的
`:active (command-enabled command-name frame)` ✓），而 `:COMMAND` 条目查的是
**frame 的命令表** ✗ —— 我们的条目挂在 `buffer-menu` 里 ✗，`command-enabled` 因此返回
NIL ✗，条目**一造出来就是未激活** ✗：画成灰字 ✓、**点击被 McCLIM 直接忽略** ✗。
（实测：分发日志显示 press/release 都投给了 `MENU-BUTTON-LEAF-PANE` ✗，而它的
`HANDLE-EVENT` 从不执行 ✗，`GADGET-ACTIVE-P` 量出来是 NIL ✗。）
`:ACTION` 条目则固定 `:active t` ✓，激活时 `(funcall value item nil)` ✓ —— 永远可点 ✓。

改完必须**重建菜单栏** ✓：激活状态是构造时写进槽的 ✗，不重建就还是旧的灰字 ✗。"
  (when frame
    (let ((bar (eikonal.clim:find-command-table 'buffer-menu))
          (sub (eikonal.clim:find-command-table 'buffers-table)))
      (dolist (buffer (eikonal.esclados.frame:buffers frame))
        (let ((name (eikonal.esclados.utils:name buffer)))
          (dolist (table (list bar sub))
            (ignore-errors (eikonal.clim:remove-menu-item-from-command-table table name))
            (eikonal.clim:add-menu-item-to-command-table
             table name :action
             (lambda (item stream)
               (declare (ignore item stream))
               (show-buffer buffer frame))))))
      ;; 「New buffer」「Close buffer」原来声明成 :COMMAND ✗ —— 同样是灰的、点不动 ✗，
      ;; 一并换成 :ACTION ✓。
      (dolist (pair '(("New buffer" . com-new-buffer)
                      ("Close buffer" . com-close-buffer)))
        (ignore-errors (eikonal.clim:remove-menu-item-from-command-table bar (car pair)))
        (eikonal.clim:add-menu-item-to-command-table
         bar (car pair) :action
         (lambda (item stream)
           (declare (ignore item stream))
           (eikonal.clim:execute-frame-command frame (list (cdr pair))))))
      ;; 重建菜单栏，让条目换成 :ACTION 的改动生效 ✓。
      ;; **但只在菜单栏已经挂载时** ✗：ADOPT-FRAME 阶段它还没挂上 ✗，
      ;; 那时重建会报「Sheet ... is not grafted」✗ 并把 app 打崩 ✗。
      ;; 启动时的那一次由下面的 ENABLE-FRAME 钩子补上 ✓。
      (let ((bar-pane (ignore-errors (eikonal.clim.internals::frame-menu-bar-pane frame))))
        (when (and bar-pane (eikonal.clim:sheet-grafted-p bar-pane))
          (ignore-errors
            (eikonal.clim.internals::update-menu-bar bar-pane frame 'buffer-menu)))))))

;; frame 真正启用（此时窗格树已挂载 ✓）之后再刷一次菜单栏 ✓ —— 启动时那一次
;; ADOPT-FRAME 里的刷新因为菜单栏未挂载而无法重建 ✗，条目会是旧的 :COMMAND 形态 ✗
;; （灰字、点不动）✗。
(defmethod eikonal.clim:enable-frame :after ((frame climacs))
  (refresh-buffer-menu frame))

;;; ---------------------------------------------------------------------------
;;; 切、开、关
;;; ---------------------------------------------------------------------------

(defun buffer-of-pane (pane)
  "窗格现在显示哪个缓冲区，没有就 NIL。"
  (when (pane-has-attached-view-p pane)
    (base:buffer (base:analyzer (climacs-view (eikonal.clim:stream-default-view pane))))))

(defun forget-view-of (buffer frame)
  "(BASE:VIEWS FRAME) 里属于 BUFFER 的 view 都摘掉——再挂一个新的时候用。"
  (setf (base:views frame)
        (remove buffer (base:views frame)
                :key (lambda (view) (base:buffer (base:analyzer view)))
                :test #'eq)))

(defun show-buffer (buffer &optional (frame eikonal.clim:*application-frame*) (pane nil))
  "让 PANE（默认当前窗格）显示 BUFFER，也就是切到这个标签。

ATTACH-VIEW 会把新 view 登记进 (BASE:VIEWS FRAME)，所以「挂过窗格的缓冲区」就是
「有标签的缓冲区」。每个缓冲区自己的光标和文本在缓冲区里（不由 view 保存），view 只是
显示状态，所以这里直接给它换一个新 view。

注意**不要**动别的窗格的 view：一个缓冲区可以在多个窗格里各有一个 view（窗口分区就是
这样）。以前这里会先把该缓冲区的 view 全摘掉，多窗格时等于把另一个窗格正在显示的那个
view 拆了——那个窗格随即变白（而且它还被从 frame:windows 里摘掉）。"
  ;; PRESENT-WINDOW 在**菜单回调**里可能是 NIL ✗（菜单交互期间 frame 的当前窗格没有
  ;; 定下来），那时就会走到 (SETF STREAM-DEFAULT-VIEW NIL) ✗ 报
  ;; NO-APPLICABLE-METHOD ✗（实测：点菜单栏的 Close buffer 直接把 app 打崩 ✗）。
  ;; 所以再退一步，用 frame 里第一块活着的文本窗格 ✓。
  (let ((pane (or pane
                  (frame:present-window frame)
                  (find-if (lambda (w) (typep w 'eikonal.clim.base:text-pane))
                           (frame:windows frame)))))
    (when (null pane)
      (return-from show-buffer nil))
    (unless (eq (buffer-of-pane pane) buffer)
      ;; 一次换掉（:REPLACE），中间不留 +TEXTUAL-VIEW+ 的空档
      (attach-view pane (make-instance 'fundamental-syntax:view :buffer buffer)
                   :replace t))
    (refresh-buffer-menu frame)
    ;; 走框架自己的重绘路（UPDATE-VIEW）：文本窗格是 :DISPLAY-TIME NIL，
    ;; REDISPLAY-FRAME-PANES 不看它们，而只派发 REPAINT-SHEET 也不会更新分析器——
    ;; 新挂上的 view 的分析器还是空的，于是切过去一片空白。
    ;; 同上：UPDATE-VIEW 要的是 clim-view 本身，不是解出来的语法 view。
    (update-view pane (eikonal.clim:stream-default-view pane))
    pane))

(defun close-buffer-tab (buffer &optional (frame eikonal.clim:*application-frame*))
  "关掉 BUFFER 的标签；关的是当前那个就切到剩下的第一个。"
  (let* ((views (base:views frame))
         (view (find buffer views
                     :key (lambda (view) (base:buffer (base:analyzer view)))
                     :test #'eq))
         (remaining (remove view views)))
    ;; 这是「不允许」而不是「出错」：原来这里 signal 一个 plain ERROR，它不在
    ;; gui.lisp 那个 handler-case 的捕获类型里（那里接的是 CLIMACS-ERROR），于是
    ;; 逃到命令循环，而 frame 线程上报错又进不了调试器——窗口就此冻住。改成在
    ;; 迷你缓冲里说一声，缓冲区不动。
    (unless remaining
      (mini:display-message "最后一个标签不能关：先 New buffer 开一个。")
      (return-from close-buffer-tab))
    (setf (base:views frame) remaining)
    (when view (ignore-errors (base:hide-view view)))
    (refresh-buffer-menu frame)
    ;; 摘掉之后再问一次窗格：关掉的就是当前那个（或者因为别的原因窗格还停在它上面）
    ;; 就换到剩下的第一个。「先判断再摘」在某些状态下判不出来（测试里就遇到过关闭
    ;; 成功、窗格却还显示着已关的那个）。
    (let ((pane (frame:present-window frame)))
      (unless (member (buffer-of-pane pane) remaining :test #'eq)
        (show-buffer (base:buffer (base:analyzer (first remaining))) frame)))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command (com-switch-to-buffer :name "Switch buffer"
                                           :command-table climacs)
    ((buffer 'buffer :prompt "buffer"))
  "切到这个缓冲区（标签栏点击走的就是它）。"
  (show-buffer buffer))

(eikonal.clim:define-command (com-new-buffer :name "New buffer" :command-table climacs) ()
  "开一个新缓冲区，并切过去——新标签。"
  (show-buffer (base::make-empty-standard-buffer)))

(eikonal.clim:define-command (com-close-buffer :name "Close buffer (tab)"
                                       :command-table climacs) ()
  "关掉当前标签。"
  (close-buffer-tab (frame:current-buffer)))

(eikonal.clim:define-command (com-next-buffer :name "Next buffer (tab)" :command-table climacs)
    ((count 'integer :default 1 :prompt "count"))
  "往后（COUNT 个）切标签，绕回开头；COUNT 为负就往前。"
  (let* ((frame eikonal.clim:*application-frame*)
         (buffers (frame:buffers frame))
         (at (or (position (frame:current-buffer) buffers) 0)))
    (when buffers
      (show-buffer (nth (mod (+ at count) (length buffers)) buffers)))))

;;; 点击标签 → 切缓冲区
;;;
;;; 这里**不用** presentation 的 translator：translation 要由窗格的命令循环去读指针
;;; 手势才会被翻到，而标签栏没有命令循环（它只是 DISPLAY-FUNCTION，指针手势不会被它
;;; 读），所以 translation 永远不会触发——真鼠标点上去也没反应（试过）。
;;; 窗格自己知道每个标签的位置（TAB-REGIONS），直接处理按下事件最省事、也最直接。
;;; （留着这段 translator 只会误导人，所以去掉了；presentation 仍然记着，将来要做
;;; 「悬停高亮/提示」还能用。）
(defmethod eikonal.clim:handle-event ((pane tab-bar-pane)
                              (event eikonal.clim:pointer-button-press-event))
  (let* ((x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event))
         (hit (find-if (lambda (region)
                         (destructuring-bind (buffer x1 y1 x2 y2) region
                           (declare (ignore buffer))
                           (and (<= x1 x x2) (<= y1 y y2))))
                       (tab-regions pane))))
    (when hit
      (let ((frame (eikonal.clim:pane-frame pane)))
        (show-buffer (first hit) frame)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

;;; C-TAB / C-S-TAB 翻标签；C-M-N / C-M-W 开/关（C-T/C-W 已经是转置和 kill-region）
(bind-key 'global-table '(:tab :control) 'com-next-buffer 1)
(bind-key 'global-table '(:tab :control :shift) 'com-next-buffer -1)
(bind-key 'global-table '(#\n :control :meta) 'com-new-buffer)
(bind-key 'global-table '(#\w :control :meta) 'com-close-buffer)
