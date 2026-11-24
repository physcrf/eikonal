;;; 聊天输入：读一行、输入框、输入历史与发送（当前页面正文见 CHAT-PAGE）。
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
                    (base:completion-prefix-match-p input candidate))
                  completions)))
    (cond ((null matches) (values input nil))
          ((null (cdr matches))
           (values (first matches) (not (string= (first matches) input))))
          (t (let ((prefix (base:completion-common-prefix matches)))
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
