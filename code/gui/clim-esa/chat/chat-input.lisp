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
         ;; 判断「字现在该给输入框还是编辑区」。
         (ftype (function (t) t) chat-input-focused-p))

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
  "BUFFER 里有没有公式/富文本/图片这类非纯文本元素。
只决定随回合发给模型用原文还是 DOCUMENT-FORM。"

  (if (typep buffer 'eikonal.document:document)
      (base:text-document-has-objects-p buffer)
      (some (lambda (element)
              (not (or (stringp element) (eq element :line))))
            (base:document-of-buffer buffer))))

(defun buffer-ai-text (buffer)
  "把 BUFFER 的正文写成模型能理解的一段文本。

纯文本给原文；含对象时给 `.eikon` 的可运行形式（带包名的真构造函数 + 真参数），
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

(defun gesture-meta-key-p (gesture key-names)
  "GESTURE 是不是按着 Meta 的 KEY-NAMES 之一（例如 M-p / M-n）。"
  (and (typep gesture 'eikonal.clim:keyboard-event)
       (plusp (logand (eikonal.clim:event-modifier-state gesture)
                      eikonal.clim.internals::+meta-key+))
       (some (lambda (name)
               (string-equal (symbol-name
                              (eikonal.clim:keyboard-event-key-name gesture))
                             (symbol-name name)))
             key-names)))

(defun read-minibuffer-line (pane prompt &key default completions history)
  "读一整行；公开面保持原签名（eikonal.api 的 READ-MINIBUFFER-LINE）。

需要预填初始内容时用内部入口 READ-MINIBUFFER-LINE*（多一个 :INITIAL），不要把
:INITIAL 加进这个导出函数的 lambda list —— 那是稳定/实验面的一次签名变更，为 UI
的一个小功能不值得。"
  (read-minibuffer-line* pane prompt
                         :default default
                         :completions completions
                         :history history))

(defun read-minibuffer-line* (pane prompt &key default initial completions history)
  "在 PANE 上读一整行（先显示 PROMPT）：可打印字符累积、退格删一个、Return 结束、Escape 取消。

返回（读到的字符串，取消了吗）两个值；取消时第一个值是 NIL。

- DEFAULT 非 NIL 时，空输入按 Return 得到它（Emacs 的默认值：`C-x b` 空输入就是「上一个
  缓冲区」）。**空串和 NIL 是两件事**：空串是「读到了空输入」，NIL 才是取消 —— `C-x b`
  的空输入有意义，所以不能把空串也当取消。
- INITIAL 非 NIL 时先把它放进输入行（光标在末尾）：目标是「改一段已有的文字」，不是
  「重新打一遍」。它与 DEFAULT 是两件事：INITIAL 是内容，DEFAULT 是空输入的回退值。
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
        (match-set nil)
        (history (copy-list history))
        (history-index -1)
        (history-draft ""))
    (when initial
      (loop for character across initial
            do (vector-push-extend character chars)))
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
             (history-previous ()
               (when (null history)
                 (eikonal.clim:beep)
                 (mini:display-message "没有历史"))
               (when history
                 (when (= history-index -1)
                   (setf history-draft (text)))
                 (if (< (1+ history-index) (length history))
                     (progn
                       (incf history-index)
                       (replace-text (nth history-index history))
                       (redraw))
                     (eikonal.clim:beep))))
             (history-next ()
               (when history
                 (cond
                   ((plusp history-index)
                    (decf history-index)
                    (replace-text (nth history-index history))
                    (redraw))
                   ((= history-index 0)
                    (setf history-index -1)
                    (replace-text history-draft)
                    (redraw)))))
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
            ;; M-p / M-n：历史（只有调用方传了 :HISTORY 才有）。
            ((gesture-meta-key-p raw '(:p))
             (history-previous))
            ((gesture-meta-key-p raw '(:n))
             (history-next))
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
             (setf history-index -1)
             (vector-push-extend gesture chars)
             (setf match-set nil match-index -1)
             (redraw))))))))

;;; ---------------------------------------------------------------------------
;;; 输入框：一块真窗格，点进去就能写（Trae 的输入框）
;;; ---------------------------------------------------------------------------
;;;
;;; 它**不是**「先起个提示、再等一行」的迷你缓冲，也没有另一个模式开关：输入框自己就是
;;; 一块文本窗格加一个缓冲区。「打进哪个光标、按键查哪张表」只由**当前窗格**一件事决定
;;; （见 GUI.LISP 的 PRESENT-WINDOW 与下面的 CHAT-INPUT-START-TYPING）—— 于是插入、退格、
;;; 移动、多行、C-k 全都走编辑器现成那套命令，这里一个字都不用另写。
;;;
;;; 输入框那个缓冲区带 `CHAT-INPUT-MODE`（见文件末尾），于是按键查的是 CHAT-INPUT-TABLE：
;;; 它继承 fundamental-table（编辑键照旧有效），只把回车换成「发出去」、Escape 换成
;;; 「交给编辑器」。
;;;
;;; 它在面板里占三行，前面那条 12 像素的窄边与编辑窗格一样（底色的一条空白，
;;; 见 MAKE-GUTTER-PANE）；正文从那条窄边右边 6 像素的内边距起，没有提示符。

(defun chat-input-start-typing (frame)
  "把字交给输入框，必要时先把它放出来：「我要打字」的动作。

聊天列被 Escape 收起时先放回来（否则 PRESENT-WINDOW 仍指向编辑区，标记设了也打不进
去）；收着的卡片展开回三行。点卡片 / 点任务条 / C-M-R / M-方向键 / 目标编辑 / 回合
结束恢复都走这里。

顺带把**输出面板的焦点**摘掉（两者互斥）：面板上那根光标由 CHAT.LISP 画，不摘的话
一次 POST 之后输入框与面板各亮一根，看不出字会打到哪里。"
  (let ((old (focus-target-caret-pane (focus-target frame))))
    ;; 状态推进只有这一个入口（放回聊天列 → 展开 → 焦点），见 CHAT-LAYOUT-TRANSITION。
    (chat-layout-transition frame :start-typing)
    ;; 只重画旧光标窗格、输入框与模式行；不再整帧重放（CH1-C）。
    (chat-input-invalidate frame :mode :focus :old-caret-pane old)
    (chat-input-after-edit frame)))

(defun chat-input-focus (frame)
  "把焦点交给输入框，**只在它现在收得了字时**；收着（0 行）就什么都不做，返回 NIL。

回合在跑时输入卡片是收着的（任务条占位，或整块消失把地方还给对话区）：这是**导航**
路径（Esc、面板回输入框）该用的入口，它们不能把刚收起的卡片又展开回来。想打字的
路走 CHAT-INPUT-START-TYPING。

两个入口分开，是因为「聚焦」和「展开」是两件事：以前合成一个 CHAT-INPUT-FOCUS，
导航路径一调就把卡片展开回三行 —— 用户 2026-11-19 报的「思考时按 Esc，输入框又冒
出来」。判断用 CHAT-COMPOSER-INPUT-HIDDEN-P，和布局是同一个答案。"
  (when (chat-layout-input-focusable-p frame)
    (chat-input-start-typing frame)
    t))

(defun chat-input-leave (frame)
  "交回编辑器：字再打进编辑窗格那块缓冲区（点编辑区也一样）。

输出面板的焦点也在这里一并摘掉 —— 点编辑区是「两边都不要」的那个动作。
目标编辑中点编辑区按取消处理：恢复草稿，但不把焦点抢回输入框。
"
  (when (chat-goal-input-mode-p frame)
    (chat-goal-input-cancel frame :focus nil))
  (let* ((old (focus-target-caret-pane (focus-target frame)))
         (changed (or (frame-chat-input-active frame)
                      (frame-chat-transcript-active frame))))
    (when changed
      (setf (focus-target frame) :editor)
      ;; 旧焦点窗格的光标灭掉、编辑区亮起、模式行改回来 —— 三块，不是整帧。
      (refresh-focus-panes frame old (focus-target-caret-pane (focus-target frame))))))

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
             (position (if end-p
                           (document-surface-position-from-flat document flat)
                           (eikonal.document:make-document-position 0 0))))
        ;; 唯一写入口：它规范化位置并同步 buffer point（flat→行列的换算也只在这里）。
        (with-noted-errors ("chat-input-sync-session-caret:386")
          (document-surface-set-caret pane position))
        (document-surface-invalidate-layout pane)))))

(defun call-with-chat-input-edit (buffer function)
  "Run FUNCTION while it edits BUFFER, suspending a transaction on another document.

命令循环在**当前缓冲区**上开事务；输入框是另一块 document。目标编辑、切会话时的
草稿恢复都可能从编辑器/`*Chats*` 的命令里改输入框，直接编辑会报「事务不能跨
document 嵌套」。外层事务不属于 BUFFER 时先挂起，FUNCTION 里的编辑按自己的事务
提交；外层事务随后恢复。BUFFER 自己就是外层事务的 document 时照旧并进去。
"
  (let ((transaction (eikonal.document:current-document-transaction)))
    (if (and transaction
             (not (eq (eikonal.document:document-transaction-document transaction)
                      buffer)))
        (eikonal.document:call-with-document-transaction-suspended function buffer)
        (funcall function))))

(defun chat-input-clear (buffer)
  "清空输入缓冲区（只留一个空行），光标回到开头。

按整块 document 区间删（`DOCUMENT-DELETE`），不管光标停在哪；装饰平移与只读检查
由 document 层做。整段替换是一个事务（命令已在同一 document 上开事务时并进去）。
"
  (call-with-chat-input-edit
   buffer
   (lambda ()
     (eikonal.document:with-document-transaction (buffer)
       (eikonal.document:document-delete
        buffer
        (eikonal.document:make-document-range
         (eikonal.document:make-document-position 0 0)
         (eikonal.document:document-end-position buffer))))
     (edit:move-cursor-to-line (edit:point buffer) 0 0)
     (chat-input-sync-session-caret buffer nil))))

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
  "把输入框缓冲区的内容整个换成 TEXT，光标留在**末尾**（翻出来就能接着改）。

清空 + 插入在同一个事务里；外层事务属于另一块 document 时先挂起（见
CALL-WITH-CHAT-INPUT-EDIT）。
"
  (call-with-chat-input-edit
   buffer
   (lambda ()
     (eikonal.document:with-document-transaction (buffer)
       (chat-input-clear buffer)
       (insert-characters buffer (edit:point buffer) text))
     (chat-input-sync-session-caret buffer t frame)
     text)))

(defun chat-input-history (frame direction)
  "输入框里按 C-上/C-下：问翻历史那层该显示什么，**变了才**动输入框。

DIRECTION 是 `:previous`（C-上）或 `:next`（C-下）。光标落在新内容的末尾（bash 就是这样）。
翻之前那一行若有改动，改动由那一层记在工作副本上 —— 会话里真正的用户消息一个字不动。
上下方向键不在这里：它们是输入框里的多行光标移动（见 CHAT-INPUT-TABLE）。"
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
  "把输入框里的正文发给 AI（全是空白就不发），发出去了才清空它、光标留在里面。

输入框被 M-X GOAL 借去写目标时（`CHAT-INPUT-INTENT` 为 `:GOAL`）不发给模型，
改走 `CHAT-GOAL-INPUT-SEND`：提交目标后输入卡片不收起，占位恢复成「发消息…」。
"
  (if (chat-goal-input-mode-p frame)
      (chat-goal-input-send frame)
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
            ;; 不调 CHAT-INPUT-START-TYPING（它整帧重放，长会话下回车要 4 秒）；只立焦点标记。
            ;; **两个标记必须一起写**：状态行「↑」直接执行 COM-CHAT-SEND 时焦点可能还在
            ;; 对话区，只立 INPUT-ACTIVE 会留下两个都为 T 的中间态，发完字仍打进对话区。
            (setf (focus-target frame) :input))
          ;; 发出去了就整块擦一遍：清空后增量重画只认变短的行，旧行尾的光标可能留在原处。
          (if sent
              (progn
                (chat-input-refresh-full frame)
                ;; 输入完成：卡片收起（有目标等任务时原位换成任务条）。放在**焦点标记之后**：
                ;; 收起可能把焦点交给对话区（见 CHAT-COMPOSER-COLLAPSE）。
                (chat-composer-collapse frame))
              (chat-input-refresh frame))))))

(defun chat-composer-collapse (frame)
  "发完一条：输入卡片收起。**整块消失**，有任务时原位留一条任务条。

用户 2026-11-15：「输入框并没有完全收起来」—— 没有目标/待办/计划时，收起的卡片高度是
0（对话区补上那几行），不是一个还戳在那里的单行输入框；有任务时那一行换成任务条。

字不能打进一块看不见的窗格：输入区收成 0 行时焦点交给对话区（有草稿时输入框留着，
那种情况不抢焦点）。回合结束时 `COM-CHAT-COMPOSER-RESTORE` 再把卡片放回来。
"
  ;; 先把后端状态问一遍（`CHAT-TASK-BAR-MODEL` 不带 `:PEEK`，最多一秒缓存一次）：
  ;; 任务条要**立刻**出现，不能等下一拍 tick，否则先按「什么都没有」收起、焦点也按
  ;; 那个判断走，下一秒才补上任务条。
  (chat-task-bar-model frame)
  (let ((changed (chat-composer-set-expanded frame nil)))
    ;; 已经收着时 SET-EXPANDED 不会再重排，可「一行 → 0 行」的差别必须自己排。
    (unless changed
      (chat-composer-relayout frame))
    (let ((composer (frame-chat-composer frame)))
      (when (and composer (zerop (chat-composer-input-lines composer)))
        (chat-transcript-buffer-focus frame)))))

(defmethod eikonal.clim:handle-event ((pane chat-input-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点输入框：先把光标放到点中的字上，再把焦点交给输入框。

**必须 CALL-NEXT-METHOD**：DOCUMENT-SURFACE-PANE 的点击方法做的是命中测试 +
DOCUMENT-SURFACE-SET-CARET；这里原来只有 CHAT-INPUT-FOCUS，于是点输入框只换焦点、
光标永远停在原处（用户 2026-11-01 报「鼠标点不进聊天框、光标在聊天框里动不了」）。
先移光标再聚焦：聚焦最后做，CHAT-INPUT-START-TYPING 会把输入框整块重画一次，刚点的位置
立刻看得见。"
  (call-next-method)
  (chat-input-start-typing (eikonal.clim:pane-frame pane)))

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
      ;; 落回缓冲区的文本插入（那会绕过 document transaction）。
      ;;
      ;; **判据必须是 CHAT-INPUT-FOCUSED-P，不能只看 FRAME-CHAT-INPUT-ACTIVE**：
      ;; 编辑区收着时 PRESENT-WINDOW 本来就指向输入框，但那个开关仍是 NIL。只看
      ;; 开关会把汉字路由到 COM-DOCUMENT-EDITOR-INSERT —— 它改的是主编辑区的
      ;; document，而命令事务开在当前缓冲区（输入框）上，于是当场报「另有一个
      ;; document 事务正在运行」，中文一个字都进不去（用户 2026-11-01 报的）。
      ;;
      ;; **输入框里走 COM-CHAT-INPUT-INSERT，不能走 COM-INSERT-ITEM**：后者只把字
      ;; 插进缓冲区光标，不更新输入框 surface 的 view-state 光标、也不
      ;; 重画输入框；表现是中文提交后屏幕不更新、必得再按一个空格（空格走
      ;; COM-CHAT-INPUT-INSERT）才一起显出来，而且方块光标还停在第一个字上
      ;; （用户 2026-11-01 报的）。COM-CHAT-INPUT-INSERT 走 SESSION-EDIT，插完把
      ;; 光标放到新字后面并重画输入框。
      ;; 输入框与编辑区共用同一条插入命令：它作用于**焦点 pane**（
      ;; DOCUMENT-SURFACE-CURRENT-PANE 先问焦点），所以汉字/IME 提交的字也会
      ;; 落进当前输入框，不再需要一份 chat 专用实现。
      (list 'com-document-editor-insert character))))

(eikonal.editor.base:define-internal-command (com-chat-transcript-ignore
                                               :name "Ignore a key in the chat transcript"
                                               :command-table global-table) ()
  "焦点在对话区时吞掉未绑定的可打印字符（什么都不做）。

COMMAND-FOR-UNBOUND-GESTURES 把这类按键映射到本命令；T8c 迁移时命令随旧窗格被删，
映射还在，于是按一个字母会执行一个不存在的函数（2026-11-16 全量审查）。
"
  nil)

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
      (refresh-chat-transcript frame :full t))))

(eikonal.editor.base:define-internal-command (com-chat-refresh-status :name "Refresh the chat status line"
                                                      ;; global-table 的道理同 COM-CHAT-REFRESH：
                                                      ;; 这条命令由回合线程（那口钟）排队请
                                                      ;; frame 线程执行。
                                                      :command-table global-table) ()
  "把面板底下那行状态重画一次（回合计时每 0.25 秒排一条，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (refresh-chat-status frame))))

(eikonal.editor.base:define-internal-command (com-chat-composer-restore :name "Restore the chat composer"
                                                   ;; 同 COM-CHAT-REFRESH：由回合线程
                                                   ;; （收尾那一趟）排队请 frame 线程执行。
                                                   :command-table global-table) ()
  "回合结束：把收起的输入卡片放回来（三行），并把手交回输入框。

收起只属于「这一回合在跑」：发出消息 → 卡片消失 / 换成任务条；模型答完 → 输入框回来，
接着打下一句（用户 2026-11-15 要「结束之后恢复完全」）。

**人已经把字交给编辑区时不抢焦点**：回合期间去改代码，回来时卡片照样放回来，但焦点
留在编辑器里 —— 自动抢焦点会把人正在敲的字打断。
"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (chat-composer-set-expanded frame t)
      (when (eq (focus-target-kind (focus-target frame)) :transcript)
        (chat-input-start-typing frame)))))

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
  (when (eikonal.clim:frame-manager frame)
    ;; CH1-E：check-then-set 必须和 frame 线程清标记用同一把锁，否则高频刷新时
    ;; 两边各自读到 NIL/T，要么丢一次刷新、要么排两条。
    (let ((first
            (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
              (unless (frame-chat-refresh-queued frame)
                (setf (frame-chat-refresh-queued frame) t)
                t))))
      (when first
        (with-noted-errors ("note-chat-message-live:668")
          (eikonal.clim:execute-frame-command frame '(com-chat-refresh))))))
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
                              ;; 回合线程不能继承父线程的窗口 stream：第一次开树时
                              ;; ASDF 的编译输出会被写进聊天面板（用户看到的
                              ;; “fasl 编译信息把界面冲掉”）。输出归终端。
                              ;; 别让 ASDF 编译输出画进 pane。
                              (let ((*standard-output* (make-broadcast-stream))
                                    (*error-output* (make-broadcast-stream)))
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
                                ;;
                                ;; **整段重放**：流式期间面板画的是逐块长出来的 live 文档，
                                ;; 代码围栏可能被拆成多块（行距看着多出一截）；正式消息已经
                                ;; 在会话里，重放一次才会按最终 Markdown 重新分块。
                                (queue-chat-refresh frame :full t)
                                ;; 回合结束：把收起的输入卡片放回来（用户 2026-11-15 要
                                ;; 「结束之后恢复完全」）。同样交给 frame 线程执行。
                                (eikonal.clim:execute-frame-command
                                 frame '(com-chat-composer-restore)))))
                            :name "eikonal chat turn")))
                   t)
               (error (condition)
                 (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                   (remhash session *chat-session-frames*))
                 (eikonal.chat:chat-abort-turn session condition)
                 (queue-chat-refresh frame)
                 ;; 回合没跑起来：卡片也放回来（同正常收尾，见上面的
                 ;; COM-CHAT-COMPOSER-RESTORE）。
                 (eikonal.clim:execute-frame-command frame '(com-chat-composer-restore))
                 (mini:display-message "回合线程起不来：~a" condition)
                 nil)))))))))

;;; ---------------------------------------------------------------------------
;;; 编辑后的收尾（T8b-2c：输入框是 document surface）
;;; ---------------------------------------------------------------------------
;;;
;;; 输入框与编辑区共享 text-editing-table：插入、退格、移动、Home/End、C-k、C-y、
;;; C-_ 都作用于焦点 session（见 DOCUMENT-EDITOR 的
;;; %DOCUMENT-EDITOR-SESSION-AND-PANE）；IME/汉字也走 COM-DOCUMENT-EDITOR-INSERT。
;;; 这里只剩「编辑完把 buffer point 对齐、把光标滚进可见区、重画输入框」。

(defmethod document-surface-caret-moved ((pane chat-input-pane) direction)
  "输入框里移光标也算「人在动」，流式刷新先让路（同 CHAT-INPUT-AFTER-EDIT）。

时刻由默认方法记（`DOCUMENT-SURFACE-PANE`），这里只留这条特化当文档锚点。"
  (declare (ignore direction))
  (call-next-method))

(defun chat-input-after-edit (frame)
  "编辑之后：光标跟着走、重画输入框。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (document-surface-session pane))
      ;; 人正在输入框里动：记下时刻，流式刷新在接下来 0.4 秒内让路（见
      ;; CHAT-LIVE-REFRESH-INTERVAL）。光标移一格只该等自己那次重画，不该排在整段
      ;; 对话区重排后面。
      (with-noted-errors ("chat-input-after-edit:828")
        (setf (frame-chat-caret-activity-at frame) (get-internal-real-time)))
      ;; 光标只有一个真值（view state）；buffer point 在每次编辑收尾对齐到它。
      (with-noted-errors ("chat-input-after-edit:831") (document-surface-sync-buffer-point pane))
      (with-noted-errors ("chat-input-after-edit:832") (document-surface-ensure-caret-visible pane))
      (with-noted-errors ("chat-input-after-edit:833") (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))
