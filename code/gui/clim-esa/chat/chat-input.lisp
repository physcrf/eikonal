;;; 聊天输入：当前页面正文、读一行、输入框、输入历史与发送。
;;;
;;; 从 chat.lisp 拆出来：输入走编辑器现成的命令循环，和对话排版是两件事。
;;; 状态行 / 排队刷新在 chat-status.lisp、命令表在 chat-commands.lisp，本文件先声明
;;; 它们的签名（加载顺序在主文件之后）。
(cl:in-package #:eikonal.editor.base)

(declaim (ftype (function (t) t) refresh-chat-status)
         (ftype (function (t) t) animate-chat-status-whale)
         (ftype (function (t t) t) start-chat-clock)
         (ftype (function (t &key (:full t)) t) queue-chat-refresh)
         ;; 定义在 CHAT-COMMANDS.LISP（本文件之后加载），汉字/IME 输入的路要用它
         ;; 判断「字现在该给输入框还是编辑区」，以及往输入框里插字。
         (ftype (function (t) t) chat-input-focused-p)
         (ftype (function (t) t) com-chat-input-insert))

;;; ---------------------------------------------------------------------------
;;; 当前页面的正文：随回合带给 AI 的那一块
;;; ---------------------------------------------------------------------------
;;;
;;; 两条门槛，缺一不附：
;;;
;;;   1. **只有当前页面**（PRESENT-BUFFER）那一块。别的标签页的正文一律不传给 AI ——
;;;      会话有可能被好几块标签页共用（挂在同一个锚点目录下），但那不代表它们的正文该
;;;      一起送出去。
;;;   2. 只有**跟盘上那份不一样**的（BUFFER-MODIFIED-P）：还没落盘的临时缓冲区，或者
;;;      打开的文件改了还没保存。刚落盘的文件不附 —— AI 的工作目录就是它的锚点目录，
;;;      要看那份就自己去读（`cat`）；附一份一样的只是白占地方。改了就必须附，否则 AI
;;;      按盘上那份旧的回答，等于骗人。
;;;
;;; 空白正文也不附。附上去之后由 CHAT 的 CHAT-ATTACH-CONTEXT 去重（同一段不重复堆进
;;; 会话历史）。

(defun current-page-label (buffer)
  "这一段正文在给模型的那句话里叫什么：缓冲区名字；有改动而盘上还是旧的，就点明
「还没保存」—— 不然模型会以为自己看到的就是盘上那份。"
  (let ((name (utils:name buffer)))
    (if (buffer-file buffer)
        (format nil "~a，改动还没保存" name)
        name)))

(defun editor-page-buffer (frame)
  "编辑器那一块当前页面的缓冲区：**聊天输入框不算**（见 GUI.LISP 的 EDITOR-WINDOW）。

「随回合带给 AI 的正文」「面板跟着哪个标签页」问的都是它 —— 人把字交给输入框之后，
这两件事不该跟着变。"
  (let ((window (editor-window frame)))
    (and window (buffer-of-pane window))))

(defun buffer-object-bearing-p (buffer)
  "BUFFER 里有没有不是字符/换行的文档元素（公式、富文本、图片）。

只用来决定随回合发给模型的正文用哪种写法：纯文本照旧发原文，带对象的发
DOCUMENT-FORM —— 否则公式在模型眼里只是 `#<FORMULA …>` 这段打印形式。
"
  (some (lambda (element)
          (not (or (stringp element) (eq element :line))))
        (base:document-of-buffer buffer)))

(defun buffer-ai-text (buffer)
  "把 BUFFER 的正文写成模型能理解的一段文本。

纯文本给原文；含对象时给 `.eik` 的可运行形式（带包名的真构造函数 + 真参数），
与存盘用的是同一个 DOCUMENT-FORM —— 模型因此看得到 `(make-rich-text "bold" :ink …)`
或 `(make-math-formula '(= x 1))`，而不是 `#<FORMULA …>`。
"
  (if (buffer-object-bearing-p buffer)
      (with-output-to-string (out)
        (let ((*package* (find-package '#:cl-user))
              (*print-readably* t)
              (*print-pretty* t)
              (*print-case* :downcase))
          (prin1 (base:document-form (base:document-of-buffer buffer)) out)))
      (base:buffer-text buffer)))

(defun current-page-context (frame)
  "当前页面那一块要随回合带给 AI 的正文；不该附就给 NIL。

返回两个值：正文与它的名字（写在给模型的那句话里）。判定见本节开头那两条门槛。"
  ;; **问编辑器那一块，不问 PRESENT-WINDOW**：发送那一刻字正打在输入框里，当前窗格是
  ;; 输入框，而它不是我正在编辑的那个页面 —— 那正是我发出去的这句话本身。所以页面
  ;; 指的是编辑区那一块（见 GUI.LISP 的 EDITOR-WINDOW）。
  (let ((buffer (editor-page-buffer frame)))
    (when (and buffer
               (base:buffer-modified-p buffer))
      (let ((text (buffer-ai-text buffer)))
        (when (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
          (values text (current-page-label buffer)))))))

;;; ---------------------------------------------------------------------------
;;; 读一行、发出去
;;; ---------------------------------------------------------------------------

(defun longest-common-prefix (strings)
  "STRINGS 的最长公共前缀（空表给空串）。

按**字符**比，不按字节：候选里有汉字时按 `STRING=` 一段段砍会砍出半个字符。"
  (if (null strings)
      ""
      (let ((first (reduce (lambda (a b) (if (< (length a) (length b)) a b)) strings)))
        (subseq first 0
                ;; 比的是 STRINGS 全体，不是 (REST STRINGS)：FIRST 是从里面挑出来的那一个，
                ;; 它自己也在其中 —— 拿 `(rest strings)` 当被比的一侧，当 FIRST 恰好就是
                ;; 第二个元素时（两个候选等长时 REDUCE 返回后一个）会变成「自己跟自己比」，
                ;; 于是永远相等、前缀算成整个字符串（实测："abc"/"def" 得到 "def"）。
                ;; 自己跟自己比一次没有代价，也改不了结果。
                (loop for i from 0 below (length first)
                      while (every (lambda (string) (char= (char string i) (char first i)))
                                   strings)
                      finally (return i))))))

(defun complete-string (input completions)
  "把 INPUT 按 COMPLETIONS 补全，返回（补好的字符串，补动了吗）两个值。

规则就是迷你缓冲的通用规则：候选里以 INPUT 开头的那些，若只剩一个就整个补上，否则补到
它们的最长公共前缀。**补不动时第一个值原样返回、第二个值是 NIL**，调用方去 BEEP、去列
候选。大小写敏感（Emacs 的缓冲区名也是敏感的）。"
  ;; 匹配与公共前缀走 BASE 的同一套（CJK 按字符、大小写敏感），迷你缓冲和缓冲区
  ;; 补全不再各写一份规则。
  (let ((matches (remove-if-not
                  (lambda (candidate)
                    (eikonal.base:completion-prefix-match-p input candidate))
                  completions)))
    (cond ((null matches) (values input nil))
          ((null (cdr matches))
           (values (first matches) (not (string= (first matches) input))))
          (t (let ((prefix (eikonal.base:completion-common-prefix matches)))
               (values prefix (not (string= prefix input))))))))

(defun gesture-character (gesture)
  "GESTURE 里那个**字符**；不是字符手势（键名、没有字符的事件）给 NIL。

**别只看 `CHARACTERP`**：真键盘上带 Shift 的字符（`#\\A`、`#\\!`，以及输入法在按住
Shift 时交出来的 `（`）在后端那边是**事件对象**，字符挂在 `KEYBOARD-EVENT-CHARACTER`
上而不是手势本身 —— SDL2 的 textinput 事件按当时的修饰键态构造，Shift 还按着就带着
Shift 位；命令表匹配会把 Shift 位清掉（见 CLIM 的 `EVENT-MATCHES-GESTURE-P`），
可「没人绑过的字符」这条回调拿到的是事件对象。只认 `CHARACTERP` 的话，按住 Shift 打
出来的非 ASCII 字（中文全角括号就是）会被当成认不出，报成「NIL is not bound」。"
  (typecase gesture
    (character gesture)
    (eikonal.clim:keyboard-event (eikonal.clim:keyboard-event-character gesture))
    (t nil)))

(defun gesture-command-modifier-p (gesture)
  "GESTURE 是不是带 Control/Meta/Super/Hyper 的键盘事件。

Shift 不算：Shift+A / 中文全角括号仍然是可以输入的字符。Control/Meta 之类的组合没有
绑定命令时不能退化成「把字符插进去」——C-f 应该报 C-f is not bound，而不是输入 f。
"
  (and (typep gesture 'eikonal.clim:keyboard-event)
       (plusp (logand (eikonal.clim:event-modifier-state gesture)
                      (logior eikonal.clim.internals::+control-key+
                              eikonal.clim.internals::+meta-key+
                              eikonal.clim.internals::+super-key+
                              eikonal.clim.internals::+hyper-key+)))))

(defun gesture-char-or-key-name (gesture)
  "把手势规整成「字符或键名关键字」；认不出给 NIL。

**真键盘与合成按键送来的形状不一样**，读行那条路三种都要认：

  * 合成按键（`PUSH-KEY` / `DISTRIBUTE-EVENT`）自己带着 `:KEY-CHARACTER`，读手势直接拿到
    **字符**（`#\\Return` 之类）；
  * 真键盘上，SDL2 后端只给**编辑键**补字符（它自己的 `*KEY-NAME->CHARACTER*`：Return /
    Backspace / Tab / Delete），**小键盘回车之类没有那一格** —— 那种手势就是**键名**
    （`:KP-ENTER`），而且 `ACTIVATION-GESTURE-P` 也未必认；
  * 别的后端（或 CLIM 直接把事件交出来时）还可能是**事件对象**本身。

少了这一手，前两种里没被认出的那一半会被 `COND` 默默丢掉 —— 表现就是「字打进去了、
按回车没反应」（用户报的正是这个：那一问的答案是 `selected: []`、`custom: \"111111\"`，
前面几次回车全被吃掉，最后一次才把攒着的一行交上去）。"
  (cond ((gesture-character gesture))
        ((and (symbolp gesture) (keywordp gesture)) gesture)
        ((typep gesture 'eikonal.clim:keyboard-event)
         (eikonal.clim:keyboard-event-key-name gesture))
        (t nil)))

(defun gesture-control-key-p (gesture key-names)
  "GESTURE 是不是按着 Control 的 KEY-NAMES 之一（例如 C-n / C-p）。

迷你缓冲读的是裸手势，不是命令表；控制键在这里没有修饰键信息就分不出来（会当成可打印
字符打进去），所以从事件对象上读 `EVENT-MODIFIER-STATE`。"
  (and (typep gesture 'eikonal.clim:keyboard-event)
       (plusp (logand (eikonal.clim:event-modifier-state gesture)
                      eikonal.clim.internals::+control-key+))
       ;; 键名的读法不固定（`:N` / `:n` 都见过），按符号名不分大小写比。
       (some (lambda (name)
               (string-equal (symbol-name
                              (eikonal.clim:keyboard-event-key-name gesture))
                             (symbol-name name)))
             key-names)))

(defun read-minibuffer-line (pane prompt &key default completions)
  "在 PANE 上读一整行（先显示 PROMPT）：可打印字符累积、退格删一个、Return 结束、Escape 取消。

返回（读到的字符串，取消了吗）两个值；取消时第一个值是 NIL。

- DEFAULT 非 NIL 时，空输入按 Return 得到它（Emacs 的默认值：`C-x b` 空输入就是「上一个
  缓冲区」）。**空串和 NIL 是两件事**：空串是「读到了空输入」，NIL 才是取消 —— `C-x b`
  的空输入有意义，所以不能把空串也当取消。
- COMPLETIONS 是一串候选字符串：TAB 按 `COMPLETE-STRING` 补；补不动就 BEEP，并把候选
  列在迷你缓冲上（下一次按键重画时会擦掉）—— 不为它另开一扇窗。

每读一个手势就把整行重画一遍（窗格只有一行，重画最省事也最不会错）。结束时不擦提示：
调用方接着 `MINI:DISPLAY-MESSAGE` 之类会自己擦。

**这是本树里读「自由文本」的唯一一条路**，谁要提示用户敲一段文字都用它。理由见文件头
那段：CLIM 的 `ACCEPT` 在迷你缓冲上不可用（走命令循环会把调用它的那次 Return 漏成
「空输入」而插进默认值的打印形式，不走命令循环则每次都在内部报
『The function COMMON-LISP:STREAM is undefined』）。

**只能在命令里调**（也就是在编辑器的命令循环线程上）：它读的那串事件是**整个 frame
共享的**，另起一个线程去读就会和命令循环抢键 —— 实测聊天面板的读取线程把打字全吃掉了，
编辑器一个字都没收到。"
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0))
        (match-index -1)
        (match-set nil))
    ;; LABELS 而不是 FLET：这几个局部函数互相调用（REDRAW 调 TEXT、TRY-COMPLETE 调
    ;; TEXT 与 REPLACE-TEXT）—— FLET 的名字只在 body 里可见，**不在彼此的定义里**，
    ;; 于是那些调用会被编成对全局函数的调用（实测：运行时 "The function
    ;; EIKONAL.EDITOR.BASE::TEXT is undefined"，C-x b 看着像「什么都没发生」）。
    (labels ((text () (coerce chars 'string))
             (redraw ()
               (eikonal.clim:window-clear pane)
               (format pane "~a~a" prompt (text))
               (finish-output pane))
             (replace-text (string)
               (setf (fill-pointer chars) 0)
               (loop for char across string do (vector-push-extend char chars)))
             (matches-for ()
               (let ((input (text)))
                 (remove-if-not
                  (lambda (candidate)
                    (and (<= (length input) (length candidate))
                         (string= input candidate :end2 (length input))))
                  completions)))
             (try-complete ()
               (multiple-value-bind (completed changed-p)
                   (complete-string (text) completions)
                 (when changed-p (replace-text completed))
                 (setf match-index -1
                       match-set nil)
                 (redraw)
                 (unless changed-p
                   (eikonal.clim:beep)
                   (when completions
                     (mini:display-message
                      "补全候选：~{~a~^  ~}~:[~;  …~]（C-n/C-p 选）"
                      (subseq completions 0 (min 10 (length completions)))
                      (> (length completions) 10))))))
             (cycle (delta)
               ;; 循环要在**同一批候选**里转：第一次 C-n 把 "alpha" 换成
               ;; "alpha-one" 之后，再按一次不能拿 "alpha-one" 重新做前缀匹配
               ;; （那样只剩它自己，等于卡住）。
               (unless (and match-set (member (text) match-set :test #'string=))
                 (setf match-set (matches-for)
                       match-index -1))
               (cond
                 ((null match-set)
                  (eikonal.clim:beep)
                  (mini:display-message "没有候选"))
                 (t
                  (setf match-index (mod (+ match-index delta)
                                         (length match-set)))
                  (replace-text (nth match-index match-set))
                  (redraw)
                  (mini:display-message
                   "补全：~a（~d/~d）"
                   (nth match-index match-set)
                   (1+ match-index) (length match-set))))))
      (redraw)
      (loop
        (let* ((raw (eikonal.clim:read-gesture :stream pane))
               (gesture (gesture-char-or-key-name raw)))
          (cond
            ;; Escape 取消：返回 NIL，让调用方知道「什么都没输入」和「输入了空串」的区别。
            ((or (and (characterp gesture) (char= gesture #\Escape))
                 (eq gesture :escape))
             (return (values nil t)))
            ;; Return／Newline／小键盘回车都当结束。这里**三种形状都要认**（见
            ;; GESTURE-CHAR-OR-KEY-NAME 的注释）：光认字符时，小键盘回车那种「只有键名、
            ;; 没有字符」的手势会被整个丢掉，表现就是「按回车没反应」（用户报的正是这个）。
            ;; `ACTIVATION-GESTURE-P` 对自己判一次（它对裸字符手势未必可靠 —— esclados
            ;; 的输入层注释里记着同一件事），所以两个都留着。
            ((or (eikonal.clim:activation-gesture-p raw)
                 (and (characterp gesture)
                      (or (char= gesture #\Return) (char= gesture #\Newline)))
                 (member gesture '(:return :newline :enter :kp-enter :linefeed)
                         :test #'eq))
             (let ((line (text)))
               (return (values (if (and (zerop (length line)) default) default line)
                               nil))))
            ((or (and (characterp gesture)
                      (or (char= gesture #\Backspace) (char= gesture #\Rubout)))
                 (member gesture '(:backspace :delete) :test #'eq))
             (when (plusp (fill-pointer chars))
               (decf (fill-pointer chars))
               (setf match-set nil match-index -1)
               (redraw)))
            ;; TAB 补全。字符与控制键两种写法都收：SDL2 那边 Tab 既可能是 `#\Tab`，
            ;; 也可能是键名 `:TAB`（见 CLIM 的 *KEY-NAME->CHARACTER* 一族）；Shift-Tab
            ;; 在 SDL2 那边是 `:BACKTAB`，一样当补全（补的方向相反没有意义 —— 候选只有
            ;; 一列）。
            ((or (and (characterp gesture) (char= gesture #\Tab))
                 (eq gesture :tab)
                 (eq gesture :backtab)
                 (eq gesture :iso-left-tab))
             (try-complete))
            ;; C-n / C-p：在候选之间循环（Emacs 的 *Completions* 也是上下选）。
            ((gesture-control-key-p raw '(:n))
             (cycle 1))
            ((gesture-control-key-p raw '(:p))
             (cycle -1))
            ;; 没有绑定的 Control/Meta 组合：报 “C-f is not bound”，不要输入 f。
            ((gesture-command-modifier-p raw)
             (mini:display-message "~a is not bound"
                                   (eikonal.esclados.utils:gesture-name raw)))
            ((and (characterp gesture) (graphic-char-p gesture))
             (vector-push-extend gesture chars)
             (setf match-set nil match-index -1)
             (redraw))))))))

;;; ---------------------------------------------------------------------------
;;; 输入框：一块真窗格，点进去就能写（Trae 的输入框）
;;; ---------------------------------------------------------------------------
;;;
;;; 它**不是**「先起个提示、再等一行」的迷你缓冲，也没有另一个模式开关：输入框自己就是
;;; 一块文本窗格加一个缓冲区。「打进哪个光标、按键查哪张表」只由**当前窗格**一件事决定
;;; （见 GUI.LISP 的 PRESENT-WINDOW 与下面的 CHAT-INPUT-FOCUS）—— 于是插入、退格、
;;; 移动、多行、C-k 全都走编辑器现成那套命令，这里一个字都不用另写。
;;;
;;; 输入框那个缓冲区带 `CHAT-INPUT-MODE`（见文件末尾），于是按键查的是 CHAT-INPUT-TABLE：
;;; 它继承 fundamental-table（编辑键照旧有效），只把回车换成「发出去」、Escape 换成
;;; 「交给编辑器」。
;;;
;;; 它在面板里占三行，前面那条 12 像素的窄边与编辑窗格一样（底色的一条空白，
;;; 见 MAKE-GUTTER-PANE）；正文从那条窄边右边 6 像素的内边距起，没有提示符。

(defun chat-input-focus (frame)
  "把字交给输入框：PRESENT-WINDOW 从此指向它（见 GUI.LISP 的同名方法）。

顺带把**输出面板的焦点**摘掉（两者互斥）：面板上那根光标由 CHAT.LISP 画，不摘的话
一次 POST 之后输入框与面板各亮一根，看不出字会打到哪里。"
  ;; 聊天列被 Escape 收起来时，任何「把字交给输入框」的路径都先把它放回来，
  ;; 否则 PRESENT-WINDOW 仍然指向编辑区，标记设了也打不进去。
  (when (and (typep frame 'eikonal)
             (not (frame-chat-visible-p frame)))
    (set-chat-visible frame t))
  (setf (frame-chat-input-active frame) t
        (frame-chat-transcript-active frame) nil)
  (chat-input-after-edit frame)
  ;; 模式行显示的是当前缓冲区，换焦点它就该跟着变；它不是文本窗格，走整帧那一路最省事。
  (eikonal.clim:redisplay-frame-panes frame :force-p t))

(defun chat-input-leave (frame)
  "交回编辑器：字再打进编辑窗格那块缓冲区（点编辑区也一样）。

输出面板的焦点也在这里一并摘掉 —— 点编辑区是「两边都不要」的那个动作。"
  (let ((changed (or (frame-chat-input-active frame)
                     (frame-chat-transcript-active frame))))
    (when changed
      (setf (frame-chat-input-active frame) nil
            (frame-chat-transcript-active frame) nil)
      (eikonal.clim:redisplay-frame-panes frame :force-p t))))

(defun chat-input-toggle-editor (frame)
  "ESC 在输入框里的落点：编辑区收着就打开并交回字；已经展开就收起它。

收起时字仍留在输入框（不把焦点推走），聊天面板恢复整幅；展开时走
CHAT-INPUT-LEAVE 把字交回编辑器。**只在这里替 ESC 开/收编辑区**：点编辑区、
M-方向键那些路仍按原来的「收着就提示 C-x e」处理，免得一个点击顺手改了布局。"
  (when (typep frame 'eikonal)
    (if (frame-editor-visible-p frame)
        (set-editor-visible frame nil)
        (progn
          (set-editor-visible frame t)
          (chat-input-leave frame)))))

(defun chat-input-refresh (frame)
  "把输入框重画一次（光标与刚打的字要立刻看得见）。"
  (chat-input-after-edit frame))

(defun chat-input-refresh-full (frame)
  "把输入框整块擦掉重画。

发送成功之后用它：缓冲区刚被整段清空，增量重画只认变短的那几行，旧行尾的光标方块
可能留在原处（用户 2026-10-25 报的「回车后留下一个光标，隔一会自动消失」）。先
`WINDOW-CLEAR` 再让视图重放，旧光标和旧文字一起清掉。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (document-surface-session pane))
      ;; 清空后整块重画：增量重画只认变短的行，旧行尾的光标方块可能留在原处。
      ;;
      ;; **必须走 DOCUMENT-SURFACE-REFRESH（REDISPLAY-FRAME-PANE），不能用
      ;; DISPATCH-REPAINT**：后者在这棵树上只对镜像 sheet 生效，普通 pane 的显示函数
      ;; 一次都不会被调用 —— 实测回车之后输入框零重画，发出去的那句话一直留在框里，
      ;; 要鼠标点一下（点会走另一条重画路径）才消失（用户 2026-11-02 报）。
      (document-surface-invalidate-layout pane)
      (document-surface-refresh pane))))

(defun chat-input-sync-session-caret (buffer end-p &optional frame)
  "输入框缓冲区被整段换过之后，把 surface 的光标摆到开头/末尾。

`CHAT-INPUT-SET-TEXT` / `CHAT-INPUT-CLEAR` 直接改 buffer，surface 的 view state 不
会自动跟；不同步的话翻历史之后光标还停在上一处，isearch 的 Esc 也恢复不到末尾。"
  (let* ((frame (or frame
                    (and (boundp 'eikonal.clim:*application-frame*)
                         eikonal.clim:*application-frame*)))
         (pane (and (typep frame 'eikonal) (frame-chat-input frame))))
    (when (and pane
               (eq buffer (frame-chat-input-buffer frame))
               (document-surface-session pane))
      (let* ((session (document-surface-session pane))
             (document (eikonal.base:session-document session))
             (flat (if end-p
                       (length (eikonal.document:document-plain-text document))
                       0))
             (text (eikonal.document:document-plain-text document))
             (line 0)
             (column 0))
        (loop for index below (min flat (length text))
              do (if (char= (char text index) #\Newline)
                     (progn (incf line) (setf column 0))
                     (incf column)))
        (ignore-errors
          (setf (eikonal.base:view-state-caret
                 (eikonal.base:session-view-state session))
                ;; **不能写 (0, FLAT)**：多行输入（历史里粘贴过多行、C-y 粘过多行）的
                ;; document 是 text/line-break/text 多个节点，(0, 总长) 会被光标夹取
                ;; 折回第一行末尾（document-surface-caret 的 offset 夹取）。用与
                ;; 命中/移动同一套的扁平偏移换算。
                (if end-p
                    (document-surface-position-from-flat document flat)
                    (eikonal.document:make-document-position 0 0))))
        (ignore-errors
          (eikonal.text.editing:move-cursor-to-line
           (eikonal.text.editing:point buffer) line column))
        (document-surface-invalidate-layout pane)))))

(defun chat-input-clear (buffer)
  "清空输入缓冲区（只留一个空行），光标回到开头。

按整块 document 区间删（`DOCUMENT-DELETE`），不管光标停在哪；装饰平移与只读检查
由 document 层做。"
  (eikonal.document:document-delete
   buffer
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:document-end-position buffer)))
  (edit:move-cursor-to-line (edit:point buffer) 0 0)
  (chat-input-sync-session-caret buffer nil))

;;; ---------------------------------------------------------------------------
;;; 输入框历史：上下方向键像 bash 那样翻
;;; ---------------------------------------------------------------------------
;;;
;;; 翻历史的**语义**全在语言中立那一层（见 CHAT 的 HISTORY.LISP）：这一层只做三件事 ——
;;; 按键时把输入框当前文本喂进去、拿回该显示什么；发送成功 / 换会话时复位；游标按输入框
;;; 缓冲区存。历史条目就是这条会话里已经发出去的用户消息（会话落盘，所以跨重启保留）。

(defvar *chat-input-history* (make-hash-table :test #'eq :weakness :key)
  "输入框缓冲区 → 它的翻历史游标（见 CHAT 的 CHAT-HISTORY-CURSOR）。

按缓冲区认（EQ）：一个 frame 的输入框只有一个缓冲区，换了会话还是同一个缓冲区 —— 所以
换会话时要显式复位（见 SHOW-CHAT-SESSION），不能等游标自己发现。")

(defun chat-input-history-cursor (buffer session)
  "BUFFER 的翻历史游标；没有就照 SESSION 当前的历史造一个。"
  (or (gethash buffer *chat-input-history*)
      (setf (gethash buffer *chat-input-history*)
            (eikonal.chat:make-chat-history-cursor
             :entries (and session (eikonal.chat:chat-history-entries session))))))

(defun reset-chat-input-history (frame)
  "把 FRAME 输入框的翻历史状态复位（发送成功、换会话时调）。

历史条目此时**重新照当前会话取一遍**：刚发出去的那条用户消息因此立刻能翻到。游标还没
造过（人还没按过上/下）就什么都不做 —— 第一次按的时候自然照那时取的历史造。"
  (let ((buffer (and frame (frame-chat-input-buffer frame))))
    (when buffer
      (let ((cursor (gethash buffer *chat-input-history*)))
        (when cursor
          (eikonal.chat:chat-history-reset
           cursor
           (let ((session (frame-chat-session frame)))
             (and session (eikonal.chat:chat-history-entries session)))))))))

(defun chat-input-set-text (buffer text &optional frame)
  "把输入框缓冲区的内容整个换成 TEXT，光标留在**末尾**（翻出来就能接着改）。"
  (chat-input-clear buffer)
  (insert-characters buffer (edit:point buffer) text)
  (chat-input-sync-session-caret buffer t frame)
  text)

(defun chat-input-history (frame direction)
  "输入框里按上/下：问翻历史那层该显示什么，**变了才**动输入框。

DIRECTION 是 `:previous`（上）或 `:next`（下）。光标落在新内容的末尾（bash 就是这样）。
翻之前那一行若有改动，改动由那一层记在工作副本上 —— 会话里真正的用户消息一个字不动。"
  (let ((buffer (and frame (frame-chat-input-buffer frame))))
    (when buffer
      (let* ((session (and frame (frame-chat-session frame)))
             (cursor (chat-input-history-cursor buffer session)))
        (multiple-value-bind (text changed-p)
            (ecase direction
              (:previous (eikonal.chat:chat-history-previous cursor (base:buffer-text buffer)))
              (:next     (eikonal.chat:chat-history-next cursor (base:buffer-text buffer))))
          (when changed-p
            (chat-input-set-text buffer text)
            (chat-input-refresh frame)))))))

(defun chat-input-send (frame)
  "把输入框里的正文发给 AI（全是空白就不发），发出去了才清空它、光标留在里面。"
  (let* ((buffer (frame-chat-input-buffer frame))
         (text (and buffer (base:buffer-text buffer)))
         (trimmed (and text
                       (string-trim '(#\Space #\Tab #\Newline #\Return) text))))
    (let ((sent (when (and trimmed (plusp (length trimmed)))
                  (send-chat-message frame (string-right-trim '(#\Newline #\Return) text)))))
      ;; 回合没开成（上一回合还在跑）就把字留在输入框里，别让它悄悄消失。
      (when (and buffer sent)
        (chat-input-clear buffer)
        ;; 发出去了：翻历史的状态复位（index 回 draft、draft 清空），并重新取一遍历史 ——
        ;; 刚发的这条立刻能翻到。
        (reset-chat-input-history frame))
      (when buffer
        ;; **这里以前调 CHAT-INPUT-FOCUS**：它做的是 `REDISPLAY-FRAME-PANES :FORCE-P T`
        ;; —— 整个 frame（含整段对话面板）又重放一遍，于是回车那一下前后两次整段重放
        ;; （实测 2461 条消息时共 4.4 秒）。输入框本来就是焦点，回车只需要把清空后的
        ;; 那一行更新一下（下面的 CHAT-INPUT-REFRESH），所以只把焦点标记立住、不整帧重画。
        (setf (frame-chat-input-active frame) t))
      ;; 发出去了就整块擦一遍：清空后增量重画只认变短的行，旧行尾的光标可能留在原处。
      (if sent
          (chat-input-refresh-full frame)
          (chat-input-refresh frame)))))

(defmethod eikonal.clim:handle-event ((pane chat-input-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点输入框：先把光标放到点中的字上，再把焦点交给输入框。

**必须 CALL-NEXT-METHOD**：DOCUMENT-SURFACE-PANE 的点击方法做的是命中测试 +
DOCUMENT-SURFACE-SET-CARET；这里原来只有 CHAT-INPUT-FOCUS，于是点输入框只换焦点、
光标永远停在原处（用户 2026-11-01 报「鼠标点不进聊天框、光标在聊天框里动不了」）。
先移光标再聚焦：聚焦最后做，CHAT-INPUT-FOCUS 会把输入框整块重画一次，刚点的位置
立刻看得见。"
  (call-next-method)
  (chat-input-focus (eikonal.clim:pane-frame pane)))

(defmethod eikonal.clim:handle-event :before
    ((pane document-surface-pane) (event eikonal.clim:pointer-button-press-event))
  "点编辑区就把字交回编辑器（与 Trae 一样：点哪儿就谁收字）。
输入框与对话面板要跳过去：它们各自有方法管焦点，这里再摘一遍会把刚立起来的焦点清掉
（点对话区光标不出现／不再移动，用户 2026-11-02 报）。"
  (declare (ignore event))
  (unless (or (typep pane 'chat-input-pane)
              (typep pane 'chat-transcript-surface-pane))
    (let ((frame (eikonal.clim:pane-frame pane)))
      (when (typep frame 'eikonal) (chat-input-leave frame)))))

(defmethod cmd:command-for-unbound-gestures ((frame eikonal) gestures)
  "**没人绑过的按键**：只要它是个打得出来的字符，就当成「把这个字插进去」。

命令表里只有 ASCII 32–126 逐个绑了（见 insert-table.lisp），所以汉字以及别的非 ASCII
可打印字符走到这里是「一个命令都没匹配上」。ESA 留了这个口子专门给这种情形
（`COMMAND-FOR-UNBOUND-GESTURES`，它自己的文档字符串就写着子类该实现它），于是汉字
不再是「is not bound」。

**一律插进当前窗格那块缓冲区**：编辑区与聊天输入框现在都是缓冲区（输入框也是真文本
窗格），所以这里不必再分两路 —— 原来那一路「人在输入行里就接到输入行尾巴上」随着
输入行换成真窗格一并没了。

**这里是本树唯一一处「输入汉字」的路**：渲染那一侧早就通了（见 §6.2），输入这一侧原先
两边都缺。合成按键能验到这条路（探针里送一个 `#\\中` 过去），但真键盘上还取决于输入法
能不能把候选字交给 SDL2 的 textinput 事件 —— 那一段没验过。

**字符要从事件里取（见 `GESTURE-CHARACTER`），不能只看 `CHARACTERP`**：中文全角括号
`（`/`）` 是在按住 Shift 敲 `(`/`)` 时由输入法交出来的，后端把它做成**带字符的事件
对象**，只看 `CHARACTERP` 会落空、报成「NIL is not bound」。"
  ;; C-f / C-b / M-f / ... 没有绑定命令时绝不能把修饰键丢掉、当成裸字符插入。
  ;; 让默认的 UNBOUND-GESTURE-SEQUENCE 路径报 “C-f is not bound”。这条要在
  ;; 面板的「吞掉普通字符」之前：面板焦点下按 C-f 也应该得到同一条提示。
  (when (some #'gesture-command-modifier-p gestures)
    (return-from cmd:command-for-unbound-gestures nil))
  ;; 焦点在输出面板上：打的字**不该**悄悄跑进输入框（面板上根本看不见它们）。吞掉，
  ;; 什么也不做 —— 用户按 Tab 是想翻折叠框，按别的字多半是误触。
  (when (frame-chat-transcript-active frame)
    (return-from cmd:command-for-unbound-gestures
      (list 'com-chat-transcript-ignore)))
  (let ((character (gesture-character (car (last gestures)))))
    (when (and character (graphic-char-p character))
      ;; 主编辑区正在 surface 上时，汉字/IME 提交的字符也要走 session-edit，不能
      ;; 落回缓冲区的 CLUFFER 插入（那会绕过 document transaction）。
      ;;
      ;; **判据必须是 CHAT-INPUT-FOCUSED-P，不能只看 FRAME-CHAT-INPUT-ACTIVE**：
      ;; 编辑区收着时 PRESENT-WINDOW 本来就指向输入框，但那个开关仍是 NIL。只看
      ;; 开关会把汉字路由到 COM-DOCUMENT-EDITOR-INSERT —— 它改的是主编辑区的
      ;; document，而命令事务开在当前缓冲区（输入框）上，于是当场报「另有一个
      ;; document 事务正在运行」，中文一个字都进不去（用户 2026-11-01 报的）。
      ;;
      ;; **输入框里走 COM-CHAT-INPUT-INSERT，不能走 COM-INSERT-ITEM**：后者只把字
      ;; 插进缓冲区 / CLUFFER 光标，不更新输入框 surface 的 view-state 光标、也不
      ;; 重画输入框；表现是中文提交后屏幕不更新、必得再按一个空格（空格走
      ;; COM-CHAT-INPUT-INSERT）才一起显出来，而且方块光标还停在第一个字上
      ;; （用户 2026-11-01 报的）。COM-CHAT-INPUT-INSERT 走 SESSION-EDIT，插完把
      ;; 光标放到新字后面并重画输入框。
      (if (and (ignore-errors (frame-main-surface-pane frame))
               (not (ignore-errors (chat-input-focused-p frame))))
          (list 'com-document-editor-insert character)
          (list 'com-chat-input-insert character)))))

(eikonal.editor.base:define-internal-command (com-chat-refresh :name "Refresh the chat panel"
                                               ;; global-table 的道理同
                                               ;; COM-ANSWER-USER-QUESTION：这条命令由
                                               ;; 回合线程排队请 frame 线程执行，而命令循环
                                               ;; 按焦点窗格那张表筛。
                                               :command-table global-table) ()
  "把对话面板重画一次（frame 线程）。回合线程收到新的思考/工具结果时排一条。

**能只续画尾巴就只续画**（见 REFRESH-CHAT-TRANSCRIPT-LIVE）：回合跑着时一个回合能来十几
条消息，整段重放在长会话里一次要好几秒。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      ;; 排在后面的那些合并成这一次：一次刷新就把此刻该显示的都显示出来了（清标记在
      ;; REFRESH-CHAT-TRANSCRIPT / REFRESH-CHAT-TRANSCRIPT-LIVE 里）。
      (refresh-chat-transcript-live frame))))

(eikonal.editor.base:define-internal-command (com-chat-refresh-all :name "Refresh the chat panel (full)"
                                                   ;; 同 COM-CHAT-REFRESH：由别的线程（折叠摘要
                                                   ;; 生成那条）排队请 frame 线程执行。
                                                   :command-table global-table) ()
  "把对话面板**整段重放**一次（frame 线程）。折叠摘要有新内容时排这条（见
QUEUE-CHAT-REFRESH 的 FULL）：那改的是已经画好的那一行的字，续画尾巴碰不到。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (refresh-chat-transcript frame))))

(eikonal.editor.base:define-internal-command (com-chat-refresh-status :name "Refresh the chat status line"
                                                      ;; global-table 的道理同 COM-CHAT-REFRESH：
                                                      ;; 这条命令由回合线程（那口钟）排队请
                                                      ;; frame 线程执行。
                                                      :command-table global-table) ()
  "把面板底下那行状态重画一次（回合计时每 0.25 秒排一条，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (refresh-chat-status frame))))

(eikonal.editor.base:define-internal-command (com-chat-store-error :name "Report a chat store error"
                                                      :command-table global-table)
    ((message string))
  "把后台线程发现的落盘错误显示在迷你缓冲（frame 线程）。"
  (eikonal.esclados.minibuffer:display-message "~a" message))

(eikonal.editor.base:define-internal-command (com-chat-refresh-live :name "Refresh the live thinking view"
                                                   ;; 同 COM-CHAT-REFRESH-STATUS：由那口钟排队
                                                   ;; 请 frame 线程执行。
                                                   :command-table global-table) ()
  "把实时思考框重画一次（那口钟看到会话上的槽变了才排，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (refresh-live-reasoning frame))))

(eikonal.editor.base:define-internal-command (com-chat-animate-whale :name "Advance the running whale"
                                                     ;; 同 COM-CHAT-REFRESH-STATUS：那口钟每
                                                     ;; 50 毫秒排一条，由 frame 线程画。
                                                     :command-table global-table) ()
  "把状态行左边那只鲸鱼推到当前帧（照 dsh web 的 20 fps，见 ANIMATE-CHAT-STATUS-WHALE）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (animate-chat-status-whale frame))))

(eikonal.editor.base:define-internal-command (com-chat-reclaim-trees :name "Reclaim idle agent trees"
                                                    :command-table global-table) ()
  "手动拆掉没有 agent 的空闲树（harness 后端；自动回收见 EIKONAL_HARNESS_TREE_IDLE_SECONDS）。

传 0 意思是「现在就拆所有没有 agent 的」：正在跑或在等下一句的会话有 agent，不会被拆。
拆完再打开同一个目录会重新装树，会话按 BACKEND-SESSION 续上，对话不丢。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (let* ((session (frame-chat-session frame))
             (backend (and session (eikonal.chat:chat-session-backend session))))
        (when backend
          (eikonal.chat:chat-backend-reclaim-idle backend 0))))))

(defun note-chat-message-live (frame message)
  "回合跑着的时候后端交出的一条消息：请 frame 线程重画一次（**合并**，见下）。

**消息本身不用在这里记**：CHAT-FINISH-TURN 已经先记进会话再转给回调（见 CHAT.LISP 的
ON-MESSAGE 那段），这里只负责「让面板立刻看见」。

**在回合线程上跑**：重画必须交给 frame 线程 —— 排一条 COM-CHAT-REFRESH 就够（跨线程
EXECUTE-FRAME-COMMAND 会排队，由命令循环接走，见 QUESTIONS.LISP 里同一条路）。

**合并**：已经排过一次就不再排（标记由 REFRESH-CHAT-TRANSCRIPT 清掉）—— 一次重画就把
此刻该显示的都显示出来了，而面板重画是整段重放的，一条消息排一次会把 frame 线程压死。"
  (declare (ignore message))
  ;; 窗口已经拆掉（frame-manager 为 NIL）就别再排队：否则回合线程收尾时会往
  ;; FRAME-CHAT-REFRESH-QUEUED 里给死窗口补一条，CHAT-FORGET-FRAME 刚摘完又长回来。
  (when (and (eikonal.clim:frame-manager frame)
             (not (frame-chat-refresh-queued frame)))
    (setf (frame-chat-refresh-queued frame) t)
    (ignore-errors
     (eikonal.clim:execute-frame-command frame '(com-chat-refresh))))
  message)

(defvar *chat-session-frames* (make-hash-table :test #'eq)
  "正在跑回合的会话 → 它的窗口。SEND-CHAT-MESSAGE 进回合时登记、出来时摘。

模型向人提问时（见 QUESTIONS.LISP）只有 agent，后端反查出会话，界面再靠这张表找到该问
哪扇窗口。")

(defvar *chat-registry-lock*
  (eikonal.clim.sys:make-lock "eikonal chat registry")
  "保护 *CHAT-SESSION-FRAMES* / *EDITOR-BRIDGES* 这类跨线程登记表。")

(defvar *last-chat-frame* nil
  "最近一次接管的 eikonal 窗口：认不出会话时的回落目标（见 QUESTIONS.LISP）。")

(defun note-chat-frame (frame)
  (setf *last-chat-frame* frame)
  frame)

(defun send-chat-message (frame text)
  "把 TEXT 送进当前会话：立刻记下用户那条并重画，回合本身交给另一个线程。

当前页面那一块正文若**跟盘上那份不一样**（还没落盘，或者改了没保存），随这一回合一并
带上（见 CURRENT-PAGE-CONTEXT）。用户那条消息显示的仍是 TEXT 本身，正文是拼在**发给
后端的**那一份里（见 CHAT 的 CHAT-ATTACH-CONTEXT）。

回合是**同步**的（dsh 这个移植里没有事件循环），在编辑器线程上跑会把整个编辑器冻住
（打字、切标签、滚动全不响应），所以真正阻塞的那一半走 `CHAT-FINISH-TURN`，在另一个
线程上跑完再重画一次。

返回 T 表示回合已经开出去，NIL 表示没有会话、或者**上一回合还在跑**（CHAT-BEGIN-TURN
拒绝重入）—— 调用方据此把输入框里的字留住，不要让它们被悄悄吞掉。"
  (let ((session (frame-chat-session frame)))
    (when session
      (multiple-value-bind (context label) (current-page-context frame)
        (let ((prompt (eikonal.chat:chat-begin-turn session text)))
          (cond
            ((null prompt)
             (mini:display-message "上一回合还在跑，等它答完再发")
             nil)
            (t
             ;; 刚发的那条接在最后，只画它一条就够 —— **不整段重放**（长会话下那是
             ;; 好几秒的卡顿，见 APPEND-CHAT-TRANSCRIPT-MESSAGE）。
             (let ((message (car (last (eikonal.chat:chat-session-messages session)))))
               (when (chat-user-message-p message)
                 (append-chat-transcript-message frame message)))
             ;; 底下那行状态立刻转成「深度求索中，用时 0.0 秒」，并由那口钟接着走（见
             ;; START-CHAT-CLOCK）：模型想事儿时可能几十秒不吐一个字，没有它那一行就冻着。
             (refresh-chat-status frame)
             (start-chat-clock frame session)
             ;; 这一回合期间，模型可能问人（QUESTIONS.LISP）：把会话与窗口的对应登记上，
             ;; 会话结束再摘掉。
             (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
               (setf (gethash session *chat-session-frames*) frame))
             ;; 起线程失败时**必须**把会话复位：BEGIN-TURN 已经把用户那条记下、状态置成
             ;; :RUNNING 并落盘。不复位的话之后每次发送都被「上一回合还在跑」拒掉，重启后
             ;; 又只剩一条「上次被打断」（见 CHAT-ABORT-TURN）。
             (handler-case
                 (progn
                   (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                     (setf (eikonal.chat:chat-session-turn-thread session)
                           (eikonal.clim.sys:make-process
                            (lambda ()
                              ;; 先拿登记锁再写：父线程在创建线程时也持这把锁并先写好
                              ;; TURN-THREAD，子线程会在这里等一拍，不会抢在登记之前开跑。
                              (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                                (setf (eikonal.chat:chat-session-turn-thread session)
                                      (bordeaux-threads:current-thread)))
                              (unwind-protect
                                   ;; ON-MESSAGE = 边跑边画：后端每交出一条就请 frame 重画一次。
                                   ;; 消息本身由 CHAT-FINISH-TURN 先记进会话（见那边 ON-MESSAGE
                                   ;; 那段），这里只管「让面板立刻看见」；模型在想什么、调了什么
                                   ;; 工具因此实时可见，而不是等整个回合跑完才一起蹦出来。
                                   (eikonal.chat:chat-finish-turn session prompt
                                                          :context context :label label
                                                          :on-message
                                                          (lambda (message)
                                                            (note-chat-message-live
                                                             frame message)))
                                (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                                  (remhash session *chat-session-frames*)
                                  ;; 只清自己：上一回合的收尾不能把下一回合的线程清成 NIL。
                                  (when (eq (eikonal.chat:chat-session-turn-thread session)
                                            (bordeaux-threads:current-thread))
                                    (setf (eikonal.chat:chat-session-turn-thread session)
                                          nil)))
                                ;; 收尾：状态那行这时候才拿得到用量与总时间。**排队请 frame 线程
                                ;; 画**，不在这儿直接 redisplay（回合线程直接画会和命令循环那次
                                ;; 撞上，面板内容成倍，见 QUEUE-CHAT-REFRESH）。
                                (queue-chat-refresh frame)))
                            :name "eikonal chat turn")))
                   t)
               (error (condition)
                 (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                   (remhash session *chat-session-frames*))
                 (eikonal.chat:chat-abort-turn session condition)
                 (queue-chat-refresh frame)
                 (mini:display-message "回合线程起不来：~a" condition)
                 nil)))))))))

;;; ---------------------------------------------------------------------------
;;; 输入框的编辑命令（T8b-2c：输入框是 document surface）
;;; ---------------------------------------------------------------------------
;;;
;;; 这些命令只作用于**输入框那块窗格的 session**，不走主编辑区的 document-editor
;;; 命令（那些命令认的是 frame 的主 session）。键在 CHAT-COMMANDS 的 chat-input-table 里绑。

(defun chat-input-pane-session (frame)
  (let ((pane (frame-chat-input frame)))
    (and pane (document-surface-session pane))))

(defun chat-input-line-edge (frame edge)
  "输入框的 C-a / C-e：按纯文本偏移找行首/行尾，只动输入框的光标。

不走 `DOCUMENT-SURFACE-LINE-EDGE`：那条路要 motion context（版面/命中），输入框是
窄条，版面还没量出来时它给 NIL。"
  (let* ((pane (frame-chat-input frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session))))
    (when (and session document)
      (let* ((caret (document-surface-caret pane))
             (plain (eikonal.document:document-plain-text document))
             (flat (document-surface-flat-position document caret))
             (target (if (eq edge :start)
                         (document-surface-line-start-offset plain flat)
                         (or (position #\Newline plain :start flat) (length plain)))))
        (document-surface-set-caret
         pane (chat-input-position-for-flat document target))
        (chat-input-after-edit frame)))))

(defun chat-input-sync-buffer-point (pane)
  "把输入缓冲区的 point 挪到 surface 光标处（按整篇纯文本偏移换算行列）。

buffer 后端的编辑（`%SESSION-INSERT`）作用在**缓冲区的 point** 上；surface 的光标是
session 的 view state，两边不自动同步。插入/删除前后各同步一次，打字才会接着上一个字。
返回 point 的新 flats 偏移。"
  (let* ((session (document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (buffer (and document (eikonal.base:session-document session))))
    (when (and document buffer (typep buffer 'eikonal.base:standard-buffer))
      (let ((flat (document-surface-flat-position document (document-surface-caret pane))))
        (let ((text (eikonal.document:document-plain-text document))
              (line 0) (column 0))
          (loop for index below flat
                do (if (char= (char text index) #\Newline)
                       (progn (incf line) (setf column 0))
                       (incf column)))
          (ignore-errors
            (eikonal.text.editing:move-cursor-to-line
             (eikonal.text.editing:point buffer) line column)))
        flat))))

(defun chat-input-position-for-flat (document flat)
  "FLAT 对应的 document 位置；**落在节点末尾也算这个节点**（插字就插在末尾）。

`DOCUMENT-SURFACE-POSITION-FROM-FLAT` 用 `<` 判断，末尾会折到下一个节点/文档末尾；
对插入点来说末尾正是合法位置（单节点 "hi" 的偏移 2）。"
  (loop for index below (eikonal.document:document-node-count document)
        for length = (length (eikonal.document:node-plain-text
                              (eikonal.document:document-node-at document index)))
        if (<= flat length)
          return (eikonal.document:make-document-position index flat)
        else do (decf flat length)
        finally (return (eikonal.document:document-end-position document))))

(defun chat-input-after-edit (frame)
  "编辑之后：光标跟着走、重画输入框。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (document-surface-session pane))
      (ignore-errors (document-surface-ensure-caret-visible pane))
      (ignore-errors (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

(defun chat-input-session-edit (session operation &key range nodes)
  "在输入框的 session 上执行一次编辑，失败要**报出来**，不能悄悄吞掉。

以前这里每个调用点都写 `(ignore-errors (session-edit …))`：输入法提交的字、粘贴、
退格一旦碰到 document 事务错误（比如这次修过的跨 document 嵌套）就什么都不发生，
用户只看到「字打不进去」而没有任何提示。现在失败时写一条迷你缓冲消息 + 一条
warning，并返回 NIL（调用方据此不再移动光标）；成功返回 session-edit 的结果。"
  (handler-case
      (eikonal.base:session-edit session operation :range range :nodes nodes)
    (error (condition)
      (warn "聊天输入框编辑失败：~a" condition)
      (ignore-errors
        (mini:display-message "输入框编辑失败：~a" condition))
      nil)))

(defun chat-input-insert (frame character)
  "在输入框光标处插入一个字符，光标停在它后面。"
  (let* ((pane (frame-chat-input frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session)))
         (state (and session (eikonal.base:session-view-state session))))
    (when (and session document state)
      (let* ((caret (document-surface-caret pane))
             (flat (document-surface-flat-position document caret))
             (text (string character)))
        (chat-input-sync-buffer-point pane)
        (chat-input-session-edit
         session :insert-text
         :range (eikonal.document:make-document-range caret caret)
         :nodes text)
        ;; SESSION-EDIT 之后 view state 的光标不一定停在插入点后面（缓冲区的 point
        ;; 是另一套），这里按摊平偏移明确放一次。
        (ignore-errors
          (setf (eikonal.base:view-state-caret state)
                (chat-input-position-for-flat document (+ flat (length text)))))
        (ignore-errors (document-surface-ensure-caret-visible pane))
        (chat-input-after-edit frame)))))

(defun chat-input-backspace (frame)
  "删掉光标前一个字符；已经在开头就什么也不做。"
  (let* ((pane (frame-chat-input frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session)))
         (state (and session (eikonal.base:session-view-state session))))
    (when (and session document state)
      (let* ((caret (document-surface-caret pane))
             (index (eikonal.document:document-position-index caret))
             (offset (eikonal.document:document-position-offset caret)))
        (multiple-value-bind (previous-index previous-offset)
            (eikonal.editor.base::%document-surface-move-left document index offset)
          (unless (and (= previous-index index) (= previous-offset offset))
            (let ((start (eikonal.document:make-document-position
                          previous-index previous-offset)))
              (chat-input-session-edit
               session :delete-text
               :range (eikonal.document:make-document-range start caret))
              (setf (eikonal.base:view-state-caret state) start))
            (chat-input-after-edit frame)))))))

(defun chat-input-move (frame direction)
  "输入框光标右/左移一格（DIRECTION 是 :left / :right）。"
  (let* ((pane (frame-chat-input frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session))))
    (when (and session document)
      (let ((caret (document-surface-caret pane)))
        (multiple-value-bind (index offset)
            (funcall (if (eq direction :left)
                         #'eikonal.editor.base::%document-surface-move-left
                         #'eikonal.editor.base::%document-surface-move-right)
                     document
                     (eikonal.document:document-position-index caret)
                     (eikonal.document:document-position-offset caret))
          (document-surface-set-caret
           pane (eikonal.document:make-document-position index offset))
          (chat-input-after-edit frame))))))

(defun chat-input-delete-line-part (frame)
  "C-k：删掉光标到行尾，并把删掉的文字放进 kill ring。"
  (let* ((pane (frame-chat-input frame))
         (session (and pane (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session)))
         (state (and session (eikonal.base:session-view-state session))))
    (when (and session document state)
      (let* ((caret (document-surface-caret pane))
             (plain (eikonal.document:document-plain-text document))
             (flat (document-surface-flat-position document caret))
             (line-end (or (position #\Newline plain :start flat) (length plain))))
        (when (< flat line-end)
          (let* ((end (chat-input-position-for-flat document line-end))
                 (text (subseq plain flat line-end)))
            (chat-input-session-edit
             session :delete-text
             :range (eikonal.document:make-document-range caret end))
            (ignore-errors (eikonal.base:kill-ring-push text))
            (setf (eikonal.base:view-state-caret state) caret))
          (chat-input-after-edit frame))))))

(defun chat-input-yank (frame)
  "C-y：把 kill ring 当前内容插入输入框。"
  (let* ((pane (frame-chat-input frame))
         (session (and pane (document-surface-session pane)))
         (fragment (and session (ignore-errors (eikonal.base:kill-ring-current)))))
    (when (and session fragment)
      (let ((text (cond ((stringp fragment) fragment)
                        ((fboundp 'eikonal.document:document-fragment-plain-text)
                         (ignore-errors
                           (eikonal.document:document-fragment-plain-text fragment)))
                        (t (princ-to-string fragment)))))
        (when (and text (plusp (length text)))
          (let* ((caret (document-surface-caret pane))
                 (document (eikonal.base:session-document session))
                 (state (eikonal.base:session-view-state session))
                 (flat (document-surface-flat-position document caret)))
            (chat-input-session-edit
             session :insert-text
             :range (eikonal.document:make-document-range caret caret)
             :nodes text)
            (ignore-errors
              (setf (eikonal.base:view-state-caret state)
                    (chat-input-position-for-flat
                     document (+ flat (length text)))))
            (chat-input-after-edit frame)))))))

(defun chat-input-undo (frame)
  "C-_：撤销输入框里最近一次编辑。"
  (let ((session (chat-input-pane-session frame)))
    (when session
      (unless (eikonal.base:session-undo session)
        (mini:display-message "没有可撤销的改动"))
      (chat-input-after-edit frame))))
