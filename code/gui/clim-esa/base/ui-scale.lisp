;;; 字号源头：*ui-scale* / *font-size* / *default-text-style*；窗格的文字样式、高度和
;;; 初始窗口尺寸都从这里取。T8d-3：text-pane 类已删除，只留这些常量。
(cl:in-package #:eikonal.editor.base)

;;; The single place to change how large the editor looks.  Every pane derives
;;; its text style (and its height) from this, and GUI.LISP derives the initial
;;; window size from it as well.
;;;
;;; The number is a size in device pixels, not points, so on a high-DPI display
;;; it looks considerably smaller than the same number would in a desktop
;;; toolkit - this display reports ~175 DPI.  CLIM's +font-sizes+ table
;;; (silex/drawing/text-style.lisp) uses :TINY 11, :VERY-SMALL 13, :SMALL 15,
;;; :NORMAL 18, :LARGE 23, :VERY-LARGE 26, :HUGE 31, but any number works.
;;;
;;; 26 is the size of the Emacs it is used next to (Doom: JetBrains Mono, pixel
;;; size 26, a 16x35 cell - per (font-info (frame-parameter nil 'font))).  At
;;; 26 px DejaVu Sans Mono, the :FIX :ROMAN face, has the same cap and x height
;;; as JetBrains Mono (18.95/14.22 px vs 18.98/14.30 px); only the line height
;;; is tighter (DejaVu 30 px, JetBrains Mono 35 px).
;;;
;;; 2026-10-16: the :FIX body font became Noto Sans Mono CJK SC (see
;;; cjk-font.lisp) and this size was left at 26.  Noto Mono's Latin is
;;; half-width (a 13 px cell at 26), narrower than DejaVu's, so the cells no
;;; longer line up with the Emacs beside it.  Ask before changing it: this one
;;; number feeds the body, the line height and the initial window size.
;;;
;;; 2026-11-02: the default scale came down to 0.7.  The layout was authored at
;;; the old 125%-display appearance, and nothing here reads the desktop scale:
;;; every size below is an absolute pixel count, so on a 125% desktop the
;;; compositor magnified the 26 px body and the 1600x1300 window by another 1.25
;;; and the window no longer fit the (now smaller) screen.  At 100% the same
;;; numbers were just large next to the rest of the desktop.  0.8 (a 21 px body,
;;; a 1280x1040 window) was the first step and still read large; 0.7 is an 18 px
;;; body and a 1120x910 window.
;;;
;;; EIKONAL_UI_SCALE overrides the default (1.0 restores the literal 26 px and
;;; 1600x1300, 0.8 the previous step).  It has to be in the environment of the
;;; process, before the system loads - the constants below and the ones in
;;; GUI.LISP / CHAT.LISP are all computed at load time.
(defparameter +window-base-width+ 1600
  "100% 档的初始窗口宽（GUI.LISP 的 *WINDOW-WIDTH* 由它乘 *UI-SCALE*）。

放在这里而不是 GUI.LISP：AUTO 缩放要用它按屏幕尺寸做封顶。")

(defparameter +window-base-height+ 1300
  "100% 档的初始窗口高（含文本区 + info + 迷你缓冲）。")

(defparameter +ui-scale-auto-min+ 0.5
  "EIKONAL_UI_SCALE=auto 的下限：再小界面就没法点了。")

(defparameter +ui-scale-auto-max+ 2.0
  "EIKONAL_UI_SCALE=auto 的上限：防止误判成超大字号。")

(defparameter *default-ui-scale* 0.7
  "The layout scale when EIKONAL_UI_SCALE is unset.

0.7 is an 18 px body and a 1120x910 window; 0.8 was the previous step
(21 px / 1280x1040) and 1.0 the literal 26 px / 1600x1300 from before.")

;;; ---------------------------------------------------------------------------
;;; AUTO：按桌面缩放挑一个初始比例
;;; ---------------------------------------------------------------------------
;;;
;;; 说明白一点：这里做的是**逻辑像素**的自动缩放 —— 让 18 px 的正文在 150% 桌面上
;;; 看起来和 100% 桌面上的 18 px 差不多大。真正的 framebuffer HiDPI（按物理像素
;;; 渲染、发丝线不糊）取决于 SDL 后端要不要 ALLOW_HIGHDPI 与 renderer output 的
;;; 处理，不在这一层。默认不设 EIKONAL_UI_SCALE 时一个数都不变。
;;;
;;; 探测顺序（先试明确的、再试桌面设置）：
;;;   1. EIKONAL_DESKTOP_SCALE 环境变量（自己指定，便于试验）
;;;   2. GDK_SCALE（整数，非空时优先）
;;;   3. Xft.dpi / 96（X11 / XWayland 下最准）
;;;   4. GNOME 的 text-scaling-factor
;;;   5. ~/.config/monitors.xml 里的 <scale>
;;;   6. 1.0
;;; 屏幕尺寸只用来封顶：初始窗口（1600×1300 × scale）不能超出屏幕可用区域的 92%。

(defun %read-number-at (string start)
  "从 STRING 的 START 之后第一个数字读一个数；没有 NIL。"
  (when (stringp string)
    (let ((index (position-if #'digit-char-p string :start (max 0 start))))
      (when index
        (multiple-value-bind (value end)
            (handler-case
                (read-from-string string nil nil :start index)
              (error () nil))
          (when (numberp value)
            (values value end)))))))

(defun %run-capture (program &rest arguments)
  "跑一条外部命令并收下 stdout；失败一律 NIL（AUTO 不能把启动弄挂）。"
  (handler-case
      (uiop:run-program (cons program arguments)
                        :output :string
                        :error-output :output
                        :ignore-error-status t)
    (error () nil)))

(defun %environment-real (name)
  (let ((text (uiop:getenv name)))
    (when (and text (plusp (length text)))
      (let ((value (let ((*read-eval* nil))
                     (handler-case (read-from-string text)
                       (error () nil)))))
        (and (realp value) (plusp value) (coerce value 'single-float))))))

(defvar *desktop-scale-cache* nil
  "最近一次探测到的 (scale . internal-time)；FM1.7.6 的定时轮询靠它降噪。")

(defparameter +desktop-scale-cache-ms+ 2000
  "缓存窗口：定时轮询每 5s 一次，这里 2s 内不重复起 xrdb/gsettings 子进程。")

(defun desktop-scale-factor ()
  "桌面当前的缩放因子（1.0 是 100%）；探测不到给 1.0。

只看显式设置与桌面自己的配置，不去问窗口系统 —— 这个函数在系统加载时就要给出值。
FM1.7.6：显式环境变量每次都读（便宜）；xrdb/gsettings 的结果缓存 2s，
给定时轮询用，避免每轮都起子进程。"
  (or (%environment-real "EIKONAL_DESKTOP_SCALE")
      (%environment-real "GDK_SCALE")
      (let* ((now (get-internal-real-time))
             (cached (and *desktop-scale-cache*
                          (<= (- now (cdr *desktop-scale-cache*))
                              (round (* +desktop-scale-cache-ms+
                                        (/ internal-time-units-per-second 1000)))))))
        (if cached
            (car *desktop-scale-cache*)
            (let ((scale (%desktop-scale-factor-uncached)))
              (setf *desktop-scale-cache* (cons scale now))
              scale)))))

(defun %desktop-scale-factor-uncached ()
  "真正去问桌面配置的版本（xrdb / gsettings / monitors.xml）。"
  (or (%environment-real "EIKONAL_DESKTOP_SCALE")
      (%environment-real "GDK_SCALE")
      (let ((text (%run-capture "xrdb" "-query")))
        (when text
          (let ((position (search "Xft.dpi:" text)))
            (when position
              (multiple-value-bind (dpi)
                  (%read-number-at text (+ position (length "Xft.dpi:")))
                (when (and dpi (<= 48 dpi 480))
                  (coerce (/ dpi 96.0) 'single-float)))))))
      (let ((text (%run-capture "gsettings" "get"
                                "org.gnome.desktop.interface"
                                "text-scaling-factor")))
        (when text
          (multiple-value-bind (value)
              (%read-number-at text 0)
            (when (and value (<= 0.5 value 4.0))
              (coerce value 'single-float)))))
      (let ((text (ignore-errors
                    (uiop:read-file-string
                     (merge-pathnames ".config/monitors.xml"
                                      (user-homedir-pathname))))))
        (when text
          (let ((position (search "<scale>" text)))
            (when position
              (multiple-value-bind (value)
                  (%read-number-at text (+ position (length "<scale>")))
                (when (and value (<= 0.5 value 4.0))
                  (coerce value 'single-float)))))))
      1.0))

(defun %screen-size ()
  "屏幕的**逻辑**尺寸 (WIDTH HEIGHT)；探测不到 NIL。"
  (or (let ((text (%run-capture "xrandr" "--current")))
        (when text
          (let ((position (search "current " text)))
            (when position
              (multiple-value-bind (width end)
                  (%read-number-at text (+ position (length "current ")))
                (multiple-value-bind (height)
                    (%read-number-at text end)
                  (when (and width height)
                    (list (round width) (round height)))))))))
      (let ((text (%run-capture "xdpyinfo")))
        (when text
          (let ((position (search "dimensions:" text)))
            (when position
              (multiple-value-bind (width end)
                  (%read-number-at text (+ position (length "dimensions:")))
                (multiple-value-bind (height)
                    (%read-number-at text end)
                  (when (and width height)
                    (list (round width) (round height)))))))))
      (let ((text (ignore-errors
                    (uiop:read-file-string
                     (merge-pathnames ".config/monitors.xml"
                                      (user-homedir-pathname))))))
        (when text
          (let ((width-position (search "<width>" text))
                (height-position (search "<height>" text)))
            (when (and width-position height-position)
              (multiple-value-bind (width) (%read-number-at
                                            text (+ width-position
                                                     (length "<width>")))
                (multiple-value-bind (height) (%read-number-at
                                               text (+ height-position
                                                        (length "<height>")))
                  (when (and width height)
                    ;; monitors.xml 的宽高是**模式像素**；<scale> 是合成器缩放。
                    (let ((scale (or (desktop-scale-factor) 1.0)))
                      (list (round (/ width scale))
                            (round (/ height scale)))))))))))))

(defun auto-ui-scale ()
  "EIKONAL_UI_SCALE=auto：默认比例 × 桌面缩放，再按屏幕可用面积封顶。

窗口按 1600×1300 × SCALE 算，最多占屏幕的 92%（宽高分别判）。
结果夹在 +UI-SCALE-AUTO-MIN+ 与 +UI-SCALE-AUTO-MAX+ 之间。"
  (let* ((desktop (desktop-scale-factor))
         (raw (* *default-ui-scale* desktop))
         (screen (%screen-size))
         (fit (and screen
                   (min (/ (* (first screen) 0.92)
                           (float +window-base-width+))
                        (/ (* (second screen) 0.92)
                           (float +window-base-height+)))))
         (scale (max +ui-scale-auto-min+
                     (min +ui-scale-auto-max+ raw (or fit raw)))))
    (if screen
        (format *error-output*
                "~&=== UI-SCALE: ~a (auto: desktop ~a, screen ~dx~d) ===~%"
                scale desktop (first screen) (second screen))
        (format *error-output*
                "~&=== UI-SCALE: ~a (auto: desktop ~a) ===~%"
                scale desktop))
    (finish-output *error-output*)
    scale))

(defun ui-scale-from-environment ()
  "The layout scale from EIKONAL_UI_SCALE, or *DEFAULT-UI-SCALE* when unusable.

The value is read as a Lisp real (\"0.8\", \"4/5\", \"1.25\").  It must be
positive and no larger than 8: it multiplies every pixel constant of the
frame, so a typo should not turn into a 10000 pixel window.  Reader
evaluation is off, so the value can't do anything but name a number."
  (let* ((raw (uiop:getenv "EIKONAL_UI_SCALE"))
         (text (and raw (string-trim '(#\Space #\Tab #\Newline) raw))))
    (cond
      ((or (null text) (zerop (length text)))
       *default-ui-scale*)
      ((string-equal text "auto")
       (auto-ui-scale))
      (t
       (let ((value (let ((*read-eval* nil))
                      (handler-case (read-from-string text)
                        (error () nil)))))
         (cond ((and (realp value) (plusp value) (<= value 8))
                 (let ((scale (coerce value 'single-float)))
                   ;; *STANDARD-OUTPUT* is muted while ASDF loads a system
                   ;; (RUN.LISP quickloads with :SILENT T), so report the value
                   ;; where the other loader notes go and it stays visible.
                   (format *error-output*
                           "~&=== UI-SCALE: ~a (EIKONAL_UI_SCALE) ===~%" scale)
                   (finish-output *error-output*)
                   scale))
               (t
                (format *error-output*
                        "~&!!! EIKONAL_UI_SCALE=~s 不是 (0, 8] 里的数，按 ~a 处理~%"
                        text *default-ui-scale*)
                (finish-output *error-output*)
                *default-ui-scale*)))))))

(defparameter *ui-scale* (ui-scale-from-environment)
  "Global layout scale, from EIKONAL_UI_SCALE (default *DEFAULT-UI-SCALE*).

The pixel-sized constants in GUI.LISP / CHAT.LISP / CHAT-ICONS.LISP multiply
by it; 0.7 is the current default (18 px body, 1120x910 window), 0.8 the
step before (21 px / 1280x1040), 1.0 the literal 26 px / 1600x1300.")

(defun design-px (units)
  "Design units (eikonal.base tokens) as device pixels at the current scale."
  (max 1 (round (* units *ui-scale*))))

(defparameter +scale-font-size+ (max 8 (round (* 26 *ui-scale*)))
  "按 UI scale 算出的基础正文字号。")

(defun font-size-from-environment ()
  "EIKONAL_FONT_SIZE 覆盖基础字号；非法/越界回落 +SCALE-FONT-SIZE+。"
  (let ((value (uiop:getenv "EIKONAL_FONT_SIZE")))
    (if value
        (let ((size (ignore-errors (parse-integer value :junk-allowed t))))
          (if (and size (<= 8 size 200)) size +scale-font-size+))
        +scale-font-size+)))

(defparameter +base-font-size+ (font-size-from-environment)
  "C-0 / :NORMAL 回到的基础正文字号（含 EIKONAL_FONT_SIZE 覆盖）。")

(defparameter *font-size* +base-font-size+
  "当前正文字号；可用 EIKONAL_FONT_SIZE 设初始值。")

(defparameter *default-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defparameter *chat-text-style* *default-text-style*
  "聊天框（输入框、对话区、实时窗格）的文本样式；默认随正文。
SET-CHAT-FONT-FAMILY 可以把它单独指到 :CHAT 族。")

(defun %chat-font-installed-p ()
  (and (assoc '(:chat :roman) eikonal.clim.truetype:*freetype-families/faces*
              :test #'equal)
       t))

(defun %chat-code-font-installed-p ()
  (and (assoc '(:chat-code :roman) eikonal.clim.truetype:*freetype-families/faces*
              :test #'equal)
       t))

(defun chat-transcript-font-profile ()
  "聊天转录 surface 用哪个 font profile：装了聊天族就 :CHAT，否则沿用只读阅读面的 :PROSE。

`read-only-document-mode' 默认 `:font-profile :prose`（GM1.1a：帮助/文档的比例正文），
聊天转录也走它；但聊天面板的族由 SET-CHAT-FONT-FAMILY 决定，不显式选 :CHAT 的话
聊天正文永远走 :PROSE（Noto Sans），代码 run 也落回 :FIX。没设聊天族（默认安装）
时返回 :PROSE，与 GM1.1a 之后完全一样。"
  (if (%chat-font-installed-p) :chat :prose))

(defun refresh-chat-text-style ()
  "按当前装好的 :CHAT 映射重算 *CHAT-TEXT-STYLE*；字号/族从默认样式派生。

TF1.2：setter、APPLY-APPEARANCE、主题启停都走这里，不再各自写一份「装上了才换族」
的判断。字号只跟着 *DEFAULT-TEXT-STYLE* 走（C-+ 仍由 APPLY-BODY-FONT-SIZE 管）。"
  (let ((size (eikonal.clim:text-style-size *default-text-style*)))
    (setf *chat-text-style*
          (if (%chat-font-installed-p)
              (eikonal.clim:make-text-style :chat :roman size)
              (eikonal.clim:make-text-style
               (eikonal.clim:text-style-family *default-text-style*)
               :roman size))))
  *chat-text-style*)

(defun set-chat-font-family (family &key (metrics :monospace))
  "把聊天框正文换成 fontconfig 族名 FAMILY（如 “Noto Serif CJK SC”），文档正文不变。

METRICS 取 :MONOSPACE（缺省，JetBrains Mono 这类等宽族）或 :PROPORTIONAL
（Noto Serif/Sans 这类比例族）；它只决定行距档（0.32 / 0.45），不参与 face 解析。

代码块/行内代码另有 SET-CHAT-CODE-FONT-FAMILY：那是「聊天里的代码族」，不跟这里
的正文族走。在用户初始化文件里、造 frame 之前调用。返回装上的 face 数；FAMILY
为 NIL 或一个 face 都找不到时聊天框跟着正文走。"
  (check-type metrics (member :monospace :proportional))
  (eikonal.appearance:set-setting :chat-font-family family)
  (eikonal.appearance:set-setting :chat-font-metrics metrics)
  (let ((count (install-chat-font)))
    ;; TF1.2：统一走 REFRESH-CHAT-TEXT-STYLE（APPLY-APPEARANCE 也调它）。
    (refresh-chat-text-style)
    ;; 映射变了，:CHAT profile 也要跟着换（R-font-scopes P0）；没有映射时它回 :FIX。
    (when (fboundp 'install-font-profiles)
      (install-font-profiles))
    (when (fboundp 'apply-font-state-to-panes)
      (apply-font-state-to-panes))
    count))

(defun set-chat-code-font-family (family)
  "把聊天面板里的代码块/行内代码换成 fontconfig 族名 FAMILY（如 “JetBrains Mono”）。

只动代码 run：对话正文、输入框、实时窗格仍由 SET-CHAT-FONT-FAMILY 决定。FAMILY
为 NIL 时清掉 :CHAT-CODE 映射，代码 run 回到聊天族（旧行为）。

底栏信息条、迷你缓冲、M-x 浮层也读这个族（INFO-PANE-TEXT-STYLE /
MINIBUFFER-TEXT-STYLE）—— 它们显示路径/命令回显这类「代码感」的字，跟聊天正文
一起变成衬线会很怪（用户 2026-12-07 要它们用 JetBrains）。

在用户初始化文件里、造 frame 之前调用。返回装上的 face 数。"
  (eikonal.appearance:set-setting :chat-code-font-family family)
  (let ((count (install-chat-code-font)))
    (when (fboundp 'install-font-profiles)
      (install-font-profiles))
    (when (fboundp 'apply-font-state-to-panes)
      (apply-font-state-to-panes))
    count))

(defun apply-body-font-size (size)
  "只把正文基准字号/默认 text style 设为 SIZE；不写设置层。返回 SIZE。"
  (check-type size (integer 8 200))
  (let ((family (eikonal.clim:text-style-family *default-text-style*)))
    (setf +base-font-size+ size
          *font-size* size
          *default-text-style*
          ;; Keep the family chosen by EIKONAL_FONT_PROFILE=prose; only size moves.
          (eikonal.clim:make-text-style family :roman size))
    (setf *chat-text-style*
          (eikonal.clim:merge-text-styles
           (eikonal.clim:make-text-style nil nil size)
           *chat-text-style*)))
  size)

(defun set-initial-font-size (size)
  "在用户初始化文件里设基础正文字号；SIZE 必须是 8–200 的整数。

配置里写 `(eikonal.editor.base:set-initial-font-size 20)`，之后创建的
document surface 和 C-0 都用这个字号。返回 SIZE。"
  (eikonal.appearance:set-setting :body-font-size size)
  (eikonal.appearance:apply-appearance)
  (apply-body-font-size size))

(defun set-ui-font-size (size)
  "把界面字号（状态栏/顶栏/标签）设为 SIZE；不写设置层。返回 SIZE。"
  (check-type size (integer 8 200))
  (setf *ui-font-size* size
        *ui-text-style* (eikonal.clim:make-text-style :ui :roman size)
        *ui-bold-text-style* (eikonal.clim:make-text-style :ui :bold size))
  size)

(defun apply-font-profile-from-environment ()
  "T2: EIKONAL_FONT_PROFILE=fix|prose (opt-in, default FIX).

PROSE sets the document body family to :SERIF and the chat family to
"Noto Serif CJK SC"; code stays *CODE-FONT-FAMILY* (:FIX), UI stays
*UI-TEXT-STYLE*, and math falls back to prose.  The author still owns the
default: no environment variable means today's :FIX body."
  (let ((value (uiop:getenv "EIKONAL_FONT_PROFILE")))
    (cond
      ((or (null value) (zerop (length value)) (string-equal value "fix"))
       :fix)
      ((string-equal value "prose")
       (setf *default-text-style*
             (eikonal.clim:make-text-style :serif :roman *font-size*))
       ;; TF1 #14：衬线聊天必须同时给比例 metrics，否则 0.32 等宽行距。
       (set-chat-font-family "Noto Serif CJK SC" :metrics :proportional)
       :prose)
      (t
       (warn "EIKONAL_FONT_PROFILE=~s 不认识（fix|prose）；保持 :fix。" value)
       :fix))))

(apply-font-profile-from-environment)

;;; ---------------------------------------------------------------------------
;;; 界面文字（chrome）：状态栏、顶栏、标签、统计行
;;; ---------------------------------------------------------------------------
;;;
;;; 和正文分两档：正文是等宽网格（motion-table 靠逐字等宽定位），界面文字是比例
;;; 无衬线（:UI，见 ui-font.lisp）。比例字看起来比同号的等宽字小，所以按正文的
;;; 0.77 倍取，14 px @0.7；不要为了「大一点」把它拉到正文字号，那会让底栏与顶栏
;;; 比正文还抢眼。

(defparameter *ui-font-size* (max 10 (round (* 20 *ui-scale*))))

(defparameter *ui-text-style*
  (eikonal.clim:make-text-style :ui :roman *ui-font-size*))

(defparameter *ui-bold-text-style*
  (eikonal.clim:make-text-style :ui :bold *ui-font-size*))

(defun info-pane-text-style ()
  "底栏信息条与迷你缓冲的 text style：**跟着聊天代码族**。

用户 2026-12-07 要「info 和 minibuffer 的字体也改成 JetBrains」：底栏那行状态与
迷你缓冲显示的是路径、模式、命令回显这类「代码感」的字。2026-12-08 聊天正文改成
Noto 后，它们仍跟**代码族**（`SET-CHAT-CODE-FONT-FAMILY`，喂的是 JetBrains Mono），
不跟正文一起变衬线。代码族没设时退回聊天族，再退回界面族 `*UI-TEXT-STYLE*` ——
默认安装与从前完全一样。

**字号仍按界面档**（`*UI-FONT-SIZE*`）：底栏窗格高度固定为 `*BOTTOM-BAR-HEIGHT*`，
用正文字号会把它顶出去。

返回新的 text style 对象；造 frame 时调（`INFO-PANE` 的 `:DEFAULT-INITARGS` 与
迷你缓冲的 `:TEXT-STYLE`），所以用户初始化文件在造 frame 之前设代码族就够了。"
  (cond
    ((%chat-code-font-installed-p)
     (eikonal.clim:make-text-style :chat-code :roman *ui-font-size*))
    ((%chat-font-installed-p)
     (eikonal.clim:make-text-style :chat :roman *ui-font-size*))
    (t *ui-text-style*)))

(defun minibuffer-text-style ()
  "迷你缓冲的 text style：**族跟着聊天代码族，字号跟着正文**。

它一直是正文那档（`*DEFAULT-TEXT-STYLE*`，实测 18 pt），比底栏的界面档大一号 ——
命令回显要能看清，不是状态栏。所以只换族：族换聊天代码族（JetBrains Mono），字号
原样留着（用户 2026-12-07 只要「字体也改成 JetBrains」，别顺手把它缩小）。代码族
没设时退回聊天族，再没有就返回 `*DEFAULT-TEXT-STYLE*`，与从前一样。"
  (cond
    ((%chat-code-font-installed-p)
     (eikonal.clim:make-text-style
      :chat-code :roman (eikonal.clim:text-style-size *default-text-style*)))
    ((%chat-font-installed-p)
     (eikonal.clim:make-text-style
      :chat :roman (eikonal.clim:text-style-size *default-text-style*)))
    (t *default-text-style*)))
