;;; global-table 命令表（继承 eikonal.clim.esa.standard-key-bindings:global-table）与 com-set-font-size：调字号并
;;; 绑定 C-+ / C-- / C-0 和 Ctrl+滚轮。
(cl:in-package #:eikonal.editor.base)

(defun %refresh-document-surface (pane)
  "Call EIKONAL.EDITOR.SURFACE:DOCUMENT-SURFACE-REFRESH at runtime."
  (let ((fn (find-symbol "DOCUMENT-SURFACE-REFRESH" :eikonal.editor.surface)))
    (when (and fn (fboundp fn))
      (funcall fn pane))))

(defun %invalidate-document-surface-layout (pane)
  "Call EIKONAL.EDITOR.SURFACE:DOCUMENT-SURFACE-INVALIDATE-LAYOUT at runtime."
  (let ((fn (find-symbol "DOCUMENT-SURFACE-INVALIDATE-LAYOUT" :eikonal.editor.surface)))
    (when (and fn (fboundp fn))
      (funcall fn pane))))

;; SB-POSIX 不是所有 SBCL 镜像默认加载；config 权限复制要用它。
#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (cl:require :sb-posix))

(eikonal.clim:define-command-table global-table
  :inherit-from (eikonal.clim.esa.standard-key-bindings:global-table))

;;; 字号命令

(defun focused-text-pane (&optional window)
  "当前**焦点**所在的那块文字窗格（对话区、输入框、编辑区…）；取不到给 NIL。

C-+ 的设计是「按窗格改字号」（见 DOCUMENT-SURFACE-BASE-TEXT-STYLE：字号取自流的
medium）。作用对象得是焦点所在的那一块：以前 `COM-SET-FONT-SIZE` 的默认参数是
`CURRENT-WINDOW`，而它指的是**编辑区**那块，于是在聊天面板里按 C-+ 变大的是编辑区的字
（用户 2026-12-06 报「在聊天面板按 C-+，字体变大的是编辑面板」）。

聊天面板的答案在 frame 自己的焦点开关里（`FRAME-CHAT-FOCUS`，只有一个焦点），窗格
直接从 frame 的槽里拿：`FOCUS-TARGET` 的 PANE 要等一次界面刷新才填好，命令里问它会
拿到 NIL，于是又退回编辑区。

WINDOW 是调用方瞄着的那块窗格（`CURRENT-WINDOW` = 编辑区）：命令执行时
`*APPLICATION-FRAME*` 就是 eikonal frame，命令外它是 DEFAULT-APPLICATION，那就从
WINDOW 反查 frame。都不通再问 port 的键盘焦点。"
  (labels ((usable (pane)
             ;; 焦点可能落在非窗格的 sheet 上（流、浮层）：只认答得了
             ;; PANE-TEXT-STYLE 的。
             ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
             (when (and pane (ignore-errors (eikonal.clim:pane-text-style pane) t))
               pane)))
    (let* ((app (and (boundp 'eikonal.clim:*application-frame*)
                     eikonal.clim:*application-frame*))
           (frame (or (and (typep app 'eikonal) app)
                      ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                      (and window (ignore-errors (eikonal.clim:pane-frame window))))))
      (or (when (typep frame 'eikonal)
            (usable (case (frame-chat-focus frame)
                      (:transcript (frame-chat-transcript-surface-pane frame))
                      (:input (frame-chat-input frame))
                      (t nil))))
          (usable (and (typep frame 'eikonal)
                       ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                       (ignore-errors (%surface-call "DOCUMENT-SURFACE-FOCUS-PANE" frame))))
          ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
          (usable (let* ((port (and frame (ignore-errors (eikonal.clim:port frame))))
                         (focus (and port
                                     ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                                     (ignore-errors
                                       (eikonal.clim:port-keyboard-input-focus
                                        port)))))
                    focus))))))

(eikonal.editor.base:define-internal-command (com-set-font-size :name t :command-table global-table)
    ((raw-size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (eikonal.clim.esa.frame:current-window)))
  ;; 焦点在哪块就改哪块：聊天面板里按 C-+ 要改聊天面板的字（见 FOCUSED-TEXT-PANE）。
  (let ((window (or (focused-text-pane window) window)))
  ;; :LARGER/:SMALLER/:NORMAL 先折成绝对字号，新窗格才能继承同一个值。
  (let* ((current (or (and window
                           ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                           (let ((s (ignore-errors
                                      (eikonal.clim:text-style-size
                                       (eikonal.clim:pane-text-style window)))))
                             (and (integerp s) s)))
                      *font-size*))
         (size (cond ((integerp raw-size) raw-size)
                     ((eq raw-size :normal) +base-font-size+)
                     ((eq raw-size :larger) (min 200 (1+ current)))
                     ((eq raw-size :smaller) (max 8 (1- current)))
                     (t *font-size*))))
  ;; FDEFINITION 在 setter 未定义时会直接报 UNDEFINED-FUNCTION，而不是返回 NIL；
  ;; 先 FBOUNDP 再取。上游 CLIM 不提供这个 setter 时，至少别让 C-+ 掉进调试器。
  (let ((set-text-style (and (fboundp '(setf eikonal.clim:pane-text-style))
                             (fdefinition '(setf eikonal.clim:pane-text-style)))))
    (when (and window set-text-style)
      (funcall set-text-style
               (eikonal.clim:merge-text-styles
                (eikonal.clim:make-text-style nil nil size)
                (eikonal.clim:pane-text-style window))
               window)))
  ;; 绝对字号同步到新窗格的默认 text style。
  (bump-style-epoch :font-p t)
  (setf *font-size* size
        *default-text-style*
        (eikonal.clim:merge-text-styles
         (eikonal.clim:make-text-style nil nil size)
         *default-text-style*)
        ;; 聊天框单独字体时，新字号也要跟着走（已有窗格由上面的 setter 管）。
        ;; 字号只改 size，**绝不**按“chat 映射是否已装”重新选族：一次瞬时
        ;; 检查失败就会把 :CHAT 永久拉回 :FIX（2026-12-06 C-+ 后字体变样的原因）。
        *chat-text-style*
        (eikonal.clim:merge-text-styles
         (eikonal.clim:make-text-style nil nil size)
         *chat-text-style*))
  ;; HACK：不这么写不会生效。
  (when window
    ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
    (let ((medium (ignore-errors (eikonal.clim:sheet-medium window))))
      (when medium
        ;; 用窗格自己的 style，不是 medium 的旧 default（CLIM 默认是
        ;; :SANS-SERIF；旧代码 C-+ 后把编辑器拉回 sans，见 2026-12-06 报障）。
        (let ((style (eikonal.clim:pane-text-style window)))
          (setf (eikonal.clim:medium-text-style medium) style
                (eikonal.clim:medium-default-text-style medium) style))))
    ;; 字号变了，行高/换行都会变；不清版面缓存的话，屏幕会等下一次编辑才更新。
    (if (%surface-typep window "DOCUMENT-SURFACE-PANE")
        (progn
          (%invalidate-document-surface-layout window)
          (%refresh-document-surface window))
        ;; 聊天输入框/列表这类非 document surface：至少强制重画当前窗格，
        ;; 否则 setter 改了 text style，屏幕要等下一次自然重绘。
        ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
        (let ((frame (ignore-errors (eikonal.clim:pane-frame window))))
          (when frame
            (eikonal.clim:redisplay-frame-pane frame window :force-p t))))))))

;;; ---------------------------------------------------------------------------
;;; 运行中把字体 text style 推到已开窗格（TF1.3）
;;; ---------------------------------------------------------------------------

(defun %pane-class-p (pane package name)
  "PANE 是不是 PACKAGE 里 NAME 这个类；类还没定义时给 NIL（不炸）。"
  (let ((symbol (find-symbol name package)))
    (let ((class (and symbol (find-class symbol nil))))
      (and class (typep pane class)))))

(defun %apply-pane-text-style (pane style)
  "只改 PANE 的 text style（含 medium 的默认样式）；失败跳过这一块。"
  (when (and pane style)
    (with-noted-errors ()
      (setf (eikonal.clim:pane-text-style pane) style))
    ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
    (let ((medium (ignore-errors (eikonal.clim:sheet-medium pane))))
      (when medium
        (with-noted-errors ()
          (setf (eikonal.clim:medium-text-style medium) style))
        (with-noted-errors ()
          (setf (eikonal.clim:medium-default-text-style medium) style))))
    t))

(defun %font-state-frames ()
  "当前要更新字体的 editor frame 列表。

主题启停的钩子可能不在命令上下文里跑（`*APPLICATION-FRAME*` 是默认 application），
所以先认它，认不出再向 CLIM 的 frame manager 要所有打开的 frame。"
  (let ((app (and (boundp 'eikonal.clim:*application-frame*)
                  eikonal.clim:*application-frame*)))
    (cond
      ((and app (typep app 'eikonal)) (list app))
      (t (let ((frames '()))
           ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
           (ignore-errors
             (eikonal.clim:map-over-frames
              (lambda (frame)
                (when (typep frame 'eikonal)
                  (pushnew frame frames :test #'eq)))))
           frames)))))

(defun apply-font-state-to-panes (&optional frames)
  "把当前字体 text style 推到已打开窗口：聊天输入/实时、底栏、迷你缓冲、聊天转录。

TF1.3：只改 text style / view profile，不重建聊天 session（保光标、滚动、选区）。
FRAMES 缺省时用 `%FONT-STATE-FRAMES`；没有 frame（启动早期/纯层测试）时什么都不做；
单个窗格失败只跳过它。"
  (dolist (frame (or frames (%font-state-frames)))
    (when (and frame (typep frame 'eikonal))
      (let ((chat *chat-text-style*)
            (info (info-pane-text-style))
            (mini (minibuffer-text-style))
            (panes (if (fboundp 'theme-frame-panes)
                       (theme-frame-panes frame)
                       ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                       (ignore-errors (eikonal.clim:frame-panes frame)))))
        (when (boundp '*info-pane-text-style*)
          (setf *info-pane-text-style* info))
        (dolist (pane panes)
          (cond
            ((or (%pane-class-p pane :eikonal.editor.chat "CHAT-INPUT-PANE")
                 (%pane-class-p pane :eikonal.editor.chat "CHAT-LIVE-PANE"))
             (%apply-pane-text-style pane chat))
            ((%pane-class-p pane :eikonal.editor.base "INFO-PANE")
             (%apply-pane-text-style pane info))))
        (%apply-pane-text-style
         ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
         (ignore-errors (eikonal.clim:frame-standard-input frame)) mini)
        ;; 聊天转录：换 view font profile + 失效版面；不重建 session。
        (let* ((transcript
                 (and (fboundp 'frame-chat-transcript-surface-pane)
                      ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                      (ignore-errors
                        (frame-chat-transcript-surface-pane frame))))
               (session (and transcript
                             (%surface-call "DOCUMENT-SURFACE-SESSION" transcript))))
          (when session
            ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
            (let ((state (ignore-errors
                           (eikonal.base:session-view-state session))))
              (when state
                (setf (eikonal.base:view-font-profile state)
                      (chat-transcript-font-profile))))
            (%invalidate-document-surface-layout transcript)
            (%refresh-document-surface transcript))))
        (refresh-font-state-after-change frame)))
  (values))

(defun refresh-font-state-after-change (&optional frame)
  "字体/样式配置在运行中变了：先失效 layout，再清 font cache、bump epoch，重画。

配置通常在建 frame 前跑；这条路径是给运行中的 `set-body-font-family' /
`define-font-profile' / 主题启停用的，避免文本按旧 face/映射继续画。FRAME 缺省
取 `*APPLICATION-FRAME*`（命令上下文）；主题钩子不在命令里跑时要显式给 frame。"
  (let ((frame (or frame
                   (and (boundp 'eikonal.clim:*application-frame*)
                        eikonal.clim:*application-frame*))))
    (when (and frame (typep frame 'eikonal))
      (let ((in-progress (and (boundp '*apply-font-state-in-progress*)
                              *apply-font-state-in-progress*)))
        (eikonal.typesetting:layout-invalidate-all)
        (dolist (pane (if (fboundp 'theme-frame-panes)
                          (theme-frame-panes frame)
                          ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
                          (ignore-errors (eikonal.clim:frame-panes frame))))
          (when (%surface-typep pane "DOCUMENT-SURFACE-PANE")
            ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
            (ignore-errors (%invalidate-document-surface-layout pane))))
        ;; **先失效 layout、再 bump epoch、最后清字体缓存。** 清缓存是唯一
        ;; 让旧 loader 不可用的动作；放在最后，任何并发重画在此之前要么用还
        ;; 开着的旧字体，要么已经因为 epoch 变了而按新 key 重排，不会拿旧
        ;; layout 去读 closed stream（2026-12-13 聊天转录的 DejaVuSans.ttf
        ;; 一直在报这个）。in-progress 时由 APPLY-FONT-STATE 统一重画。
        (when (fboundp 'bump-style-epoch)
          (bump-style-epoch :font-p t))
        ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
        (ignore-errors
          (eikonal.clim.truetype:invalidate-port-font-cache
           (eikonal.clim:port frame)))
        ;; APPLY-FONT-STATE 会先装 face/重建 text style；中间那次整帧重画等最后
        ;; APPLY-FONT-STATE-TO-PANES 一起做（TF1.5：一次主题启停只画一遍）。
        (unless in-progress
          ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
          (ignore-errors
            (eikonal.clim:redisplay-frame-panes frame :force-p t)))))
    t))

(defun set-window-font-profile (profile &optional (window (eikonal.clim.esa.frame:current-window)))
  "给 WINDOW 这块视图选 font profile；PROFILE 为 NIL 表示回继承。

只改这个视图（同一 document 的其它分区不受影响）；profile 名是 CLIM family
关键字，也是 DEFINE-FONT-PROFILE 注册的名字。"
  (let* ((session (and window (document-surface-session window)))
         (state (and session (base:session-view-state session))))
    (unless state
      (error "这块窗格没有 document session，不能设字体 profile"))
    (setf (base:view-font-profile state) profile)
    ;; 字体族变了，段落缓存里的行盒/宽度也作废（版面缓存只丢外层不够）。
    (let ((old (%surface-call "DOCUMENT-SURFACE-PANE-LAYOUT" window)))
      ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
      (when old (ignore-errors (eikonal.typesetting:layout-invalidate old))))
    (%invalidate-document-surface-layout window)
    (%refresh-document-surface window)
    profile))

(defun set-window-view-style-function (function
                                       &optional (window (eikonal.clim.esa.frame:current-window)))
  "给 WINDOW 这块视图装逐文段样式覆盖 FUNCTION；NIL 清掉。

FUNCTION 收 (NODE START END ATTRIBUTES)，返回覆盖后的属性 plist；只影响这一个
视图（R-font-scopes P3）。每次设置递增 view style epoch，版面缓存随之失效。"
  (let* ((session (and window (document-surface-session window)))
         (state (and session (base:session-view-state session))))
    (unless state
      (error "这块窗格没有 document session，不能设视图样式"))
    (setf (base:view-style-function state) function)
    (incf (base:view-style-epoch state))
    ;; 样式覆盖变了：段落缓存里的盒是按旧属性量的，必须一起丢。
    (let ((old (%surface-call "DOCUMENT-SURFACE-PANE-LAYOUT" window)))
      ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
      (when old (ignore-errors (eikonal.typesetting:layout-invalidate old))))
    (%invalidate-document-surface-layout window)
    (%refresh-document-surface window)
    function))

(eikonal.editor.base:define-user-command (set-font-profile
                                            :name "Set font profile"
                                            :command-table global-table)
    ((profile 'string))
  "给当前窗格选字体 profile；空串或 nil 表示回继承（R-font-scopes P1）。"
  (let ((name (cond ((or (null profile) (zerop (length profile))) nil)
                    ((string-equal profile "nil") nil)
                    (t (intern (string-upcase profile) :keyword)))))
    (set-window-font-profile name)))

(eikonal.editor.base:define-user-command (set-font-size
                                            :name "Set font size"
                                            :command-table global-table)
    ((size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (eikonal.clim.esa.frame:current-window)))
  "用户入口：调当前窗口的字号。"
  (com-set-font-size size :window window))

(defun save-font-size-to-file (pathname size)
  "把当前字号写进 init 文件；替换上一次的保存块，而不是不断追加。"
  (check-type size (integer 8 200))
  (setf pathname (uiop:ensure-absolute-pathname pathname *default-pathname-defaults*))
  (ensure-directories-exist pathname)
  (let ((lines (and (probe-file pathname) (uiop:read-file-lines pathname)))
        (kept '()))
    ;; 去掉上一次生成的标记行和它下面那行，保留用户其余配置。
    (loop while lines
          for line = (pop lines)
          if (string= line ";;; eikonal: saved font size")
            do (pop lines)
          else do (push line kept))
    (let ((tmp (make-pathname :name (format nil "~a.tmp" (pathname-name pathname))
                              :type (pathname-type pathname)
                              :defaults pathname)))
      (unwind-protect
           (progn
             (with-open-file (out tmp :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create)
               (dolist (line (nreverse kept))
                 (write-line line out))
               (write-line ";;; eikonal: saved font size" out)
               (format out "(eikonal.editor.base:set-initial-font-size ~d)~%" size))
             ;; 临时文件按 umask 创建；config 里可能有 API key，替换前把原文件的
             ;; 权限位抄过去，别把 0600 变成 0644。
             #+sbcl
             (let ((original (probe-file pathname)))
               (if original
                   (let ((mode (sb-posix:stat-mode (sb-posix:stat original))))
                     (sb-posix:chmod tmp (logand #o7777 mode)))
                   ;; 新建的 config 可能以后会放 API key；默认按 0600 创建。
                   (sb-posix:chmod tmp #o600)))
             ;; 写完再原子替换；中途失败时旧 config 还在。
             (uiop:rename-file-overwriting-target tmp pathname))
        ;; 成功时 tmp 已被 rename 掉；失败时清掉半截临时文件。
        (when (probe-file tmp)
          ; swallow-ok: UI 焦点/字体状态/布局失效与字体设置临时清理的尽力而为路径；正文数据不受影响
          (ignore-errors (delete-file tmp))))))
  pathname)

(eikonal.editor.base:define-user-command (save-font-size :name "Save font size"
                                                        :command-table global-table
                                                        :safety :write
                                                        :approval :never
                                                        :undo-group nil
                                                        :agent-callable :no)
    ()
  "把当前正文字号写进初始化文件，下次启动继续用。"
  (let ((pathname (or (find-init-file) (init-file-pathname))))
    (handler-case
        (progn
          (save-font-size-to-file pathname *font-size*)
          (display-message "已保存字号 ~d 到 ~a" *font-size* pathname))
      (error (condition)
        (display-message "保存字号失败：~a" condition)))))

(bind-key 'global-table '(#\+ :control) 'set-font-size :larger)
(bind-key 'global-table '(#\- :control) 'set-font-size :smaller)
(bind-key 'global-table '(#\0 :control) 'set-font-size :normal)

;;; Ctrl+Space belongs to the system input method, but under X11/XWayland the
;;; fcitx trigger key is not always seen by the IME before SDL hands the key
;;; to the application.  Toggle fcitx explicitly from the global table so the
;;; key still switches the IME instead of falling through as an unbound key.
(eikonal.editor.base:define-user-command
    (toggle-input-method :name "Toggle input method"
                         :command-table global-table
                         :safety :read
                         :approval :never
                         :undo-group nil
                         :agent-callable :no)
    ()
  "Toggle the system input method (fcitx5) from C-SPC."
  (handler-case
      (uiop:run-program '("fcitx5-remote" "-t")
                        :output nil :error-output nil :ignore-error-status t)
    (error (condition)
      (declare (ignore condition)))))

(bind-key 'global-table '(#\Space :control) 'toggle-input-method)

(eikonal.clim:define-gesture-name :increase-font-size :pointer-scroll
  (:wheel-up :control))

(eikonal.clim:define-presentation-to-command-translator blank-area->increase-font-size
    (eikonal.clim:blank-area set-font-size global-table
     :gesture :increase-font-size)
    (object)
  '(:larger))

(eikonal.clim:define-gesture-name :decrease-font-size :pointer-scroll
  (:wheel-down :control))

(eikonal.clim:define-presentation-to-command-translator blank-area->decrease-font-size
    (eikonal.clim:blank-area set-font-size global-table
     :gesture :decrease-font-size)
    (object)
  '(:smaller))

;; 系统剪贴板里的纯文本粘到点上；C-y 仍是 kill ring，避免抢 Emacs 的 yank。
(set-key 'com-paste-clipboard 'global-table '((#\y :control :meta)))

;;; 纯文本命令表：打字、删除、移动，加上全局表。
;;;
;;; 这张表原本住在 `EIKONAL.EDITOR.FUNDAMENTAL-VIEW` 里，于是每一个「只是显示一段
;;; 纯文本」的面板（帮助、补全、聊天输入框、包列表）都在依赖一套迟早要删掉的视图
;;; 系统（T8）。表本身与视图无关，只是几张 base 表的叠加，所以在 base 里定义：
;;; 面板继承它，不需要认识 `FUNDAMENTAL-VIEW`。
(eikonal.clim:define-command-table fundamental-table
  :inherit-from (global-table
                 ascii-insert-table
                 delete-table
                 motion-table))
