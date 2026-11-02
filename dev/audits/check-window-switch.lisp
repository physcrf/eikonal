;;; 审计：聊天面板 / 编辑区的切换（焦点、命令表、光标、几何）
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-window-switch.lisp
;;;
;;; 为什么单独有这一条：CHECK-HELP 只覆盖帮助，CHECK-LAYOUT 一族只量摆位；
;;; 「焦点在输出面板时打开编辑区」这条交叉路径以前没有任何自动覆盖，实测会留下
;;; TRANSCRIPT-ACTIVE = T + 编辑区可见 的组合——按键继续走面板、编辑区不画光标。
;;; 见 WINDOWS.LISP 的 SET-EDITOR-VISIBLE（两个焦点开关都要清）。
;;;
;;; 焦点/命令表/光标那几段用真按键驱动命令循环；缩放那一段直接改顶层 sheet 尺寸再
;;; 走 ON-WINDOW-RESIZE（窗口管理器配置事件的入口），量的是 native 坐标与 frame 状态。
;;; 共 45 项断言。

(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-window-switch-audit/")
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "window-switch-audit")

;;; 几何期望值不写字面数：默认 UI 尺度是 `*ui-scale*`（0.8，见 BASE/UI-SCALE.LISP），
;;; 写死 1600 / 561 / 1159 的断言换个尺度就整片变红，红的却不是布局。这里按 frame
;;; 自己的常量算，审计跟着尺度走（0.8 与 1.0 都应有同样的结论）。
(defun expected-chat-edge ()
  "编辑区 rack 的左边 = 聊天列宽 + 分界线。"
  (+ eikonal.editor.base::*chat-panel-width*
     eikonal.editor.base::+panel-separator-width+))

(defun expected-editor-width ()
  "编辑区宽 = 窗口宽 - 聊天列 - 分界线。"
  (- eikonal.editor.base::*window-width* (expected-chat-edge)))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))
(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 2)

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))
(defun push-control (char)
  (push-key char eikonal.clim.internals::+control-key+))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun geom (sheet)
  (when sheet
    (multiple-value-bind (x y)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation sheet) 0 0)
      (list (round x) (round y)
            (round (eikonal.clim:bounding-rectangle-width sheet))
            (round (eikonal.clim:bounding-rectangle-height sheet))))))

(defun editor-pane () (eikonal.editor.base::editor-window *frame*))
(defun input-pane () (eikonal.editor.base::frame-chat-input *frame*))
(defun table-name ()
  (eikonal.clim::command-table-name
   (eikonal.esclados.frame:find-applicable-command-table *frame*)))
(defun transcript-table-p ()
  "面板焦点下只允许 chat-surface-table（旧自绘表已随窗格删除）。"
  (eq (table-name) 'eikonal.editor.base::chat-surface-table))
(defun caret-shown-p (pane)
  (and pane (eikonal.editor.base::caret-shown-p pane)))

(defun settle (&optional (seconds 0.6))
  (sleep seconds)
  (wait-until (lambda () (eq (eikonal.clim:frame-state *frame*) :enabled)) :seconds 1))

;;; ---------------------------------------------------------------------------
;;; 0. 初始：只聊天
;;; ---------------------------------------------------------------------------

(settle)
(check "初始 只聊天（编辑区收着）"
       (not (eikonal.editor.base::frame-editor-visible-p *frame*)))
(check "初始 焦点在聊天输入框"
       (eq (eikonal.esclados.frame:present-window *frame*) (input-pane)))
(check "初始 没有面板焦点"
       (not (eikonal.editor.base::frame-chat-transcript-active *frame*)))
(check "初始 编辑区 rack 宽 0（启动时宽度要求已对齐）"
       (= 0 (third (geom (eikonal.editor.base::frame-split-rack *frame*))))
       (format nil "~s" (geom (eikonal.editor.base::frame-split-rack *frame*))))
(check "初始 只有聊天输入框 surface 画光标"
       (and (eikonal.editor.base::document-surface-caret-shown-p (input-pane))
            (not (eikonal.editor.base::document-surface-caret-shown-p
                  (editor-pane))))
       "input=T editor=NIL")

;;; ---------------------------------------------------------------------------
;;; 1. C-x e 开编辑区：焦点跟到编辑器
;;; ---------------------------------------------------------------------------

(push-control #\x) (sleep 0.2) (push-key #\e)
(settle)
(check "C-x e 之后编辑区可见"
       (eikonal.editor.base::frame-editor-visible-p *frame*))
(check "C-x e 之后焦点归编辑区"
       (eq (eikonal.esclados.frame:present-window *frame*) (editor-pane)))
(check "C-x e 之后编辑区画光标" (caret-shown-p (editor-pane)))
(check "C-x e 之后命令表不是面板表" (not (transcript-table-p)))
;; surface 的显示函数要自己按焦点决定画不画：以前它无条件画，聊天对话区/输入框/
;; 编辑区会同时亮好几根（聊天面板左上角那块孤零零的蓝方块）。
(check "C-x e 之后只有编辑区 surface 画光标"
       (and (eikonal.editor.base::document-surface-caret-shown-p (editor-pane))
            (let ((transcript (eikonal.editor.base::frame-chat-transcript-surface-pane
                               *frame*)))
              (or (null transcript)
                  (not (eikonal.editor.base::document-surface-caret-shown-p
                        transcript)))))
       "editor=T transcript=NIL")

(let* ((width (eikonal.clim:bounding-rectangle-width
               (eikonal.clim:frame-top-level-sheet *frame*)))
       (pane (geom (editor-pane)))
       (rack (geom (eikonal.editor.base::frame-split-rack *frame*))))
  (check "开编辑区 文本窗格在窗口内"
         (and pane (<= 0 (first pane))
              (<= (+ (first pane) (third pane)) width))
         (format nil "pane=~s width=~s" pane width))
  (check "开编辑区 编辑区 rack 从聊天列右边开始"
         (and rack (= (expected-chat-edge) (first rack)))
         (format nil "rack=~s" rack))
  ;; 回归：编辑区收起时 surface 的 region 是占位值（0/100），COMPOSE-SPACE 把它当
  ;; max 缓存住，C-x e 之后布局就把编辑区的显式宽度夹成 100，正文按 76 像素折行。
  (check "开编辑区 编辑区拿到聊天列以外的整幅宽"
         (and pane (= (- width (expected-chat-edge)) (third pane)))
         (format nil "pane-width=~a width=~a" (third pane) width))
  (check "开编辑区 正文按编辑区宽排版（不是 76 像素）"
         ;; 折行宽 = 编辑区宽 - 两侧留白；留白只有几十像素（原来按 >900 判断，
         ;; 那是把 1039 宽写进了断言里）。
         (let* ((wrap (eikonal.editor.base::document-surface-wrap-width
                       (editor-pane)))
                (slack (and wrap (- (third pane) wrap))))
           (and wrap (<= 0 slack) (< slack 64)))
         (format nil "wrap=~a pane-width=~a"
                 (eikonal.editor.base::document-surface-wrap-width
                  (editor-pane))
                 (third pane))))

;;; ---------------------------------------------------------------------------
;;; 2. C-c C-p 去输出面板
;;; ---------------------------------------------------------------------------

(push-control #\c) (sleep 0.2) (push-control #\p)
(settle)
(check "C-c C-p 之后焦点在输出面板"
       (eikonal.editor.base::frame-chat-transcript-active *frame*))
(check "C-c C-p 之后命令表是面板表" (transcript-table-p))
(check "C-c C-p 之后编辑区不画光标" (not (caret-shown-p (editor-pane))))
(check "C-c C-p 之后只有对话区 surface 画光标"
       (let ((transcript (eikonal.editor.base::frame-chat-transcript-surface-pane
                          *frame*)))
         (and transcript
              (eikonal.editor.base::document-surface-caret-shown-p transcript)
              (not (eikonal.editor.base::document-surface-caret-shown-p
                    (editor-pane))))))

;;; ---------------------------------------------------------------------------
;;; 3. 面板焦点下 C-x e 收编辑区：面板仍可见，焦点留在面板
;;;    这里只要求「没有把面板焦点丢掉」，因为面板还看得见。
;;; ---------------------------------------------------------------------------

(push-control #\x) (sleep 0.2) (push-key #\e)
(settle)
(check "面板焦点下收编辑区 编辑区收着"
       (not (eikonal.editor.base::frame-editor-visible-p *frame*)))
(check "面板焦点下收编辑区 面板焦点还在"
       (eikonal.editor.base::frame-chat-transcript-active *frame*))

;;; ---------------------------------------------------------------------------
;;; 4. 面板焦点下 C-x e 开编辑区：这就是回归点
;;;    —— 面板焦点必须被清掉，字交回编辑器。
;;; ---------------------------------------------------------------------------

(push-control #\x) (sleep 0.2) (push-key #\e)
(settle)
(check "面板焦点下开编辑区 编辑区可见"
       (eikonal.editor.base::frame-editor-visible-p *frame*))
(check "面板焦点下开编辑区 面板焦点被清掉"
       (not (eikonal.editor.base::frame-chat-transcript-active *frame*))
       (format nil "transcript-active=~s"
               (eikonal.editor.base::frame-chat-transcript-active *frame*)))
(check "面板焦点下开编辑区 输入框焦点也清掉"
       (not (eikonal.editor.base::frame-chat-input-active *frame*)))
(check "面板焦点下开编辑区 命令表回到编辑器"
       (not (transcript-table-p))
       (format nil "table=~s" (table-name)))
(check "面板焦点下开编辑区 编辑区画光标" (caret-shown-p (editor-pane)))

;;; ---------------------------------------------------------------------------
;;; 5. 反复切换：焦点与几何都要稳定
;;; ---------------------------------------------------------------------------

(defun toggle-editor ()
  (push-control #\x) (sleep 0.2) (push-key #\e))

(let ((width (round (eikonal.clim:bounding-rectangle-width
                     (eikonal.clim:frame-top-level-sheet *frame*))))
      (baseline nil))
  (dotimes (i 4)
    (toggle-editor) (settle)
    (let ((state (list (eikonal.editor.base::frame-chat-visible-p *frame*)
                       (eikonal.editor.base::frame-editor-visible-p *frame*)
                       (transcript-table-p)
                       (caret-shown-p (editor-pane))
                       (geom (eikonal.editor.base::frame-split-rack *frame*)))))
      (if (eikonal.editor.base::frame-editor-visible-p *frame*)
          (progn
            (unless baseline (setf baseline state))
            (check (format nil "第 ~a 次切换后：焦点在编辑器、命令表对、有光标" (1+ i))
                   (and (not (third state)) (fourth state))
                   (format nil "~s" state)))
          (check (format nil "第 ~a 次切换后：焦点回输入框、无编辑器" (1+ i))
                 (and (not (second state))
                      (eq (eikonal.esclados.frame:present-window *frame*)
                          (input-pane)))
                 (format nil "~s" state)))))
  (check "反复切换后窗口宽度不漂"
         (= width (round (eikonal.clim:bounding-rectangle-width
                          (eikonal.clim:frame-top-level-sheet *frame*))))
         (format nil "now=~s start=~s"
                 (eikonal.clim:bounding-rectangle-width
                  (eikonal.clim:frame-top-level-sheet *frame*))
                 width)))

;;; ---------------------------------------------------------------------------
;;; 5.1 切换面板不该触碰窗口镜像（否则就是真的在 resize OS 窗口）
;;;     REGRESSION: LAYOUT-FRAME-WITH-CURRENT-SIZE 曾经用「(1+ 宽) 再改回来」逼重排，
;;;     每次都调两次 SET-MIRROR-GEOMETRY（SDL_SetWindowSize）。
;;; ---------------------------------------------------------------------------

(defvar *count-mirror-resizes-p* nil)
(defvar *mirror-resize-count* 0)

;; SET-MIRROR-GEOMETRY 不在 EIKONAL.CLIM 的外部接口里；这里直接用 internals 的符号。
(defmethod eikonal.clim.internals::set-mirror-geometry :around ((port t) (sheet t) region)
  (declare (ignore sheet region))
  (when *count-mirror-resizes-p*
    (incf *mirror-resize-count*))
  (call-next-method))

(setf *count-mirror-resizes-p* t
      *mirror-resize-count* 0)
(toggle-editor) (settle)
(toggle-editor) (settle)
(check "切换面板不触碰窗口镜像（没有 SDL_SetWindowSize）"
       (zerop *mirror-resize-count*)
       (format nil "set-mirror-geometry 调用 ~a 次" *mirror-resize-count*))
(setf *count-mirror-resizes-p* nil)

(defun on-frame (thunk)
  "在 frame 的动态上下文里跑 THUNK（缩放要重排，不能只在主线程改 sheet）。"
  (let ((result nil) (done nil) (error nil))
    (eikonal.clim.sys:make-process
     (lambda ()
       (let ((eikonal.clim:*application-frame* *frame*)
             (eikonal.esclados.frame:*esclados-instance* *frame*))
         (handler-case (setf result (funcall thunk))
           (error (c) (setf error c))))
       (setf done t)))
    (loop repeat 600 until done do (sleep 0.05))
    (when error (error error))
    result))

;;; ---------------------------------------------------------------------------
;;; 5.2 快速路径整窗帮助：聊天列槽 0 宽（不重排正文）、帮助页整幅，q 后复原
;;; ---------------------------------------------------------------------------

;; 只聊天 + 输入框焦点：这才是帮助的“快速路径”。
(when (eikonal.editor.base::frame-editor-visible-p *frame*)
  (toggle-editor) (settle))
(on-frame (lambda () (eikonal.editor.base::chat-input-focus *frame*)))
(settle)

(push-control #\h) (sleep 0.2) (push-key #\?)
(wait-until (lambda () (eikonal.editor.base::frame-help-full-window-p *frame*)) :seconds 10)
(settle)

(let ((slot (geom (eikonal.editor.base::frame-chat-slot *frame*)))
      (editor (geom (editor-pane)))
      (chat (geom (eikonal.editor.base::frame-chat-rack *frame*)))
      (width (round (eikonal.clim:bounding-rectangle-width
                     (eikonal.clim:frame-top-level-sheet *frame*)))))
  (check "帮助中 聊天列槽宽 0" (and slot (= 0 (third slot)))
         (format nil "slot=~s" slot))
  (check "帮助中 帮助页在窗口内且整幅"
         (and editor (<= (first editor) 20)
              (>= (third editor) (- width 20)))
         (format nil "editor=~s width=~s" editor width))
  (check "帮助中 聊天列保持自然宽（没有重排）"
         (and chat (= eikonal.editor.base::*window-width* (third chat)))
         (format nil "chat=~s" chat))
  (check "帮助中 聊天 info 槽 0 宽"
         (let ((g (geom (eikonal.editor.base::frame-chat-info-slot *frame*))))
           (and g (= 0 (third g))))
         (format nil "~s" (geom (eikonal.editor.base::frame-chat-info-slot *frame*))))
  (check "帮助中 编辑 info 槽整幅"
         (let ((g (geom (eikonal.editor.base::frame-editor-info-slot *frame*))))
           (and g (= width (third g))))
         (format nil "~s width=~s"
                 (geom (eikonal.editor.base::frame-editor-info-slot *frame*)) width)))

(push-key #\q)
(wait-until (lambda () (not (eikonal.editor.base::frame-help-full-window-p *frame*)))
            :seconds 10)
(settle)
(let ((slot (geom (eikonal.editor.base::frame-chat-slot *frame*)))
      (chat (geom (eikonal.editor.base::frame-chat-rack *frame*))))
  (check "帮助退出 槽回到整幅"
         (and slot (= eikonal.editor.base::*window-width* (third slot)))
         (format nil "slot=~s" slot))
  (check "帮助退出 聊天列回到整幅高"
         (and chat (= eikonal.editor.base::*window-width* (third chat))
              (= eikonal.editor.base::*window-scroll-height* (fourth chat)))
         (format nil "chat=~s" chat))
  (check "帮助退出 编辑区仍收着"
         (not (eikonal.editor.base::frame-editor-visible-p *frame*))))

;;; ---------------------------------------------------------------------------
;;; 6. 窗口缩到比聊天列还窄：宽度夹紧、编辑区 0 宽、焦点落回输入框
;;;    （见 GUI.LISP 的 WINDOW-COLUMN-WIDTHS / EDITOR-AREA-VISIBLE-P）
;;; ---------------------------------------------------------------------------

(defun resize-to (width height)
  (on-frame (lambda ()
              (setf (eikonal.clim:sheet-region
                     (eikonal.clim:frame-top-level-sheet *frame*))
                    (eikonal.clim:make-rectangle* 0 0 width height))
              (eikonal.editor.base::on-window-resize *frame*)))
  (sleep 1.5))

;; 保证编辑区是开着的（上一段结束时是开着的，这里不依赖它）。
(unless (eikonal.editor.base::frame-editor-visible-p *frame*)
  (toggle-editor) (settle))
(settle)

(let ((original (geom (eikonal.clim:frame-top-level-sheet *frame*))))
  ;; 「窄」= 窗口只剩聊天列那么宽：编辑区一点地方都没有。这个宽度也跟着
  ;; *CHAT-PANEL-WIDTH* 走（原来写死 500，是按 560 的聊天列画的）。
  (let ((narrow eikonal.editor.base::*chat-panel-width*))
    (resize-to narrow 900))
  (let ((s (list :size (geom (eikonal.clim:frame-top-level-sheet *frame*))
                 :chat (geom (eikonal.editor.base::frame-chat-rack *frame*))
                 :rack (geom (eikonal.editor.base::frame-split-rack *frame*))
                 :editor (geom (eikonal.editor.base::editor-window *frame*))
                 :present (eikonal.esclados.frame:present-window *frame*)
                 :effective (eikonal.editor.base::editor-area-visible-p *frame*)))
          (narrow eikonal.editor.base::*chat-panel-width*))
    (check "窄窗 聊天列不超出窗口"
           (and (getf s :chat)
                (<= (+ (first (getf s :chat)) (third (getf s :chat))) narrow))
           (format nil "~s" (getf s :chat)))
    (check "窄窗 编辑区 rack 宽 0 且贴着窗口右缘"
           (and (getf s :rack)
                (= 0 (third (getf s :rack)))
                (= narrow (first (getf s :rack))))
           (format nil "~s" (getf s :rack)))
    (check "窄窗 编辑窗格不占窗口（宽 0 或整个在窗口右缘外）"
           (or (= 0 (third (getf s :editor)))
               (>= (first (getf s :editor)) narrow))
           (format nil "~s" (getf s :editor)))
    (check "窄窗 焦点落回聊天输入框"
           (eq (getf s :present) (input-pane)))
    (check "窄窗 编辑区判为“没有地方”" (null (getf s :effective)))
    (check "窄窗 编辑 info 槽 0 宽"
           (let ((g (geom (eikonal.editor.base::frame-editor-info-slot *frame*))))
             (and g (= 0 (third g))))
           (format nil "~s"
                   (geom (eikonal.editor.base::frame-editor-info-slot *frame*)))))
  ;; 拉回去：编辑区自动恢复，焦点回编辑器。
  (resize-to (third original) (fourth original))
  (let ((s (list :size (geom (eikonal.clim:frame-top-level-sheet *frame*))
                 :rack (geom (eikonal.editor.base::frame-split-rack *frame*))
                 :present (eikonal.esclados.frame:present-window *frame*)
                 :effective (eikonal.editor.base::editor-area-visible-p *frame*))))
    (check "拉回原宽 编辑区恢复"
           (and (getf s :effective) (eq (getf s :present) (editor-pane))))
    (check "拉回原宽 rack 回到 聊天列+分界 / 编辑区常量"
           (and (getf s :rack)
                (= (expected-chat-edge) (first (getf s :rack)))
                (= (expected-editor-width) (third (getf s :rack))))
           (format nil "~s" (getf s :rack)))
    (check "拉回原宽 编辑区画光标" (caret-shown-p (editor-pane)))))

;;; ---------------------------------------------------------------------------
;;; 6. 收尾：至少有一块可见、至少有一个可用的焦点
;;; ---------------------------------------------------------------------------

(check "收尾 聊天列或编辑区至少开着一个"
       (or (eikonal.editor.base::frame-chat-visible-p *frame*)
           (eikonal.editor.base::frame-editor-visible-p *frame*)))
(check "收尾 焦点开关至多一个为真"
       (or (not (eikonal.editor.base::frame-chat-input-active *frame*))
           (not (eikonal.editor.base::frame-chat-transcript-active *frame*))))

(format t "~&@@@ 检查数 = ~a，失败数 = ~a~%" *checks* *failures*)
(format t "~&@@@ WINDOW-SWITCH-~:[FAIL~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
