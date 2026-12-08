;;; 聊天输入：读一行、输入框、输入历史与发送（当前页面正文见 CHAT-PAGE）。
;;;
;;; 从 chat.lisp 拆出来：输入走编辑器现成的命令循环，和对话排版是两件事。
;;; 状态行 / 排队刷新在 chat-status.lisp、命令表在 chat-commands.lisp，本文件先声明
;;; 它们的签名（加载顺序在主文件之后）。
(cl:in-package #:eikonal.editor.chat)

(declaim (ftype (function (t) t) eikonal.editor.chat:refresh-chat-status)
         (ftype (function (t) t) eikonal.editor.chat:animate-chat-status-whale)
         (ftype (function (t t) t) eikonal.editor.chat:start-chat-clock)
         (ftype (function (t &key (:full t)) t) eikonal.editor.chat:queue-chat-refresh)
         ;; 定义在 CHAT-COMMANDS.LISP（本文件之后加载），汉字/IME 输入的路要用它
         ;; 判断「字现在该给输入框还是编辑区」。
         (ftype (function (t) t) eikonal.editor.chat:chat-input-focused-p))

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

(defun read-minibuffer-line (pane prompt &key default completions history)
  "读一整行；公开面保持原签名（eikonal.api 的 READ-MINIBUFFER-LINE）。

需要预填初始内容时用内部入口 READ-MINIBUFFER-LINE*（多一个 :INITIAL），不要把
:INITIAL 加进这个导出函数的 lambda list —— 那是稳定/实验面的一次签名变更，为 UI
的一个小功能不值得。"
  (read-minibuffer-line* pane prompt
                         :default default
                         :completions completions
                         :history history))

(defun read-minibuffer-line-via-accept (pane prompt &key default)
  "Read one line through CLIM `accept 'string` on the minibuffer pane (CG1.1).

The pane's `stream-accept` method supplies the minibuffer-specific input
editing (no input sensitizer, fixed height); `accept` provides the editing
buffer, prompt display and Return/Escape behaviour.  Returns (values line
cancelled-p), like the legacy reader.

DEFAULT is only passed when non-NIL so an empty Return yields it (Emacs
default-value semantics); without a default an empty Return returns the empty
string (the old reader's behaviour)."
  ;; CLIM 的默认 abort gesture 是 (:ABORT)，不是 Escape；旧读入器用 Escape
  ;; 取消。把 Escape 字符加进本次 accept 的 abort gesture 表，语义保持不变
  ;; （手势匹配按 KEY-CHARACTER 比，:ESCAPE 这个键名匹配不上）。
  (let ((eikonal.clim:*abort-gestures*
          (cons #\Escape eikonal.clim:*abort-gestures*)))
    (handler-case
        (values (if default
                    (eikonal.clim:accept 'string
                                         :stream pane
                                         :prompt prompt
                                         :default default
                                         :default-type 'string)
                    (eikonal.clim:accept 'string
                                         :stream pane
                                         :prompt prompt))
                nil)
      (eikonal.clim:abort-gesture ()
        (values nil t)))))

(defun read-minibuffer-line-completing (pane prompt completions &key default)
  "Read a line with CLIM completion (CG1.1).

Completion goes through `COMPLETE-INPUT` + `COMPLETE-FROM-POSSIBILITIES`, so the
editing buffer, completion gestures and possibility listing are CLIM's.
`:ALLOW-ANY-INPUT T` keeps the old contract: text that matches no candidate is
still returned as typed.  An empty Return yields DEFAULT (old semantics).
Escape cancels via the same abort-gesture binding as the plain accept path."
  ;; TAB 在 CLIM 里是抽象的 :COMPLETE 手势（默认没有物理映射），旧读入器直接
  ;; 认 #\Tab。这里补上；C-n 仍可用来列候选（:POSSIBILITIES）。
  (handler-case (eikonal.clim:add-gesture-name :complete :keyboard #\Tab)
    (error () nil))
  (handler-case (eikonal.clim:add-gesture-name :possibilities :keyboard '(#\n :control))
    (error () nil))
  (let ((eikonal.clim:*abort-gestures*
          (cons #\Escape eikonal.clim:*abort-gestures*))
        (completion-function
          (lambda (input mode)
            (eikonal.clim:complete-from-possibilities
             input (mapcar #'list completions) nil :action mode))))
    (handler-case
        (progn
          (format pane "~a" prompt)
          (finish-output pane)
          ;; COMPLETE-INPUT 本身不绑定 activation gestures（ACCEPT 通过
          ;; WITH-ACCEPT-ACTIVATORS 绑）；不绑的话 Return 只进缓冲区，永远结束不了。
          ;; 返回值是 (object success string)：allow-any-input 下 object 可能是 NIL，
          ;; 真正可用的文本是 string。
          (multiple-value-bind (object success string)
              (eikonal.clim:with-activation-gestures
                  (eikonal.clim:*standard-activation-gestures*)
                (eikonal.clim:complete-input
                 pane completion-function :allow-any-input t))
            (declare (ignore object success))
            (let ((line (or string "")))
              (if (and default (zerop (length line)))
                  (values default nil)
                  (values line nil)))))
      (eikonal.clim:abort-gesture ()
        (values nil t)))))

(defun read-minibuffer-line-with-initial (pane prompt initial &key default)
  "Read a line with INITIAL prefilled as editable text (CG1.1).

CLIM's `:insert-default T` puts the value into the input editing buffer.  The
initial text therefore doubles as the default for an emptied Return: clearing the
line and pressing Return yields INITIAL, not the empty string (difference from
the legacy reader, documented in the task).  DEFAULT, when given, wins for an
empty Return only if INITIAL is empty."
  (let ((eikonal.clim:*abort-gestures*
          (cons #\Escape eikonal.clim:*abort-gestures*)))
    (handler-case
        (values (eikonal.clim:accept 'string
                                     :stream pane
                                     :prompt prompt
                                     :default (if (and initial (plusp (length initial)))
                                                  initial
                                                  (or default ""))
                                     :default-type 'string
                                     :insert-default t)
                nil)
      (eikonal.clim:abort-gesture ()
        (values nil t)))))

(defun read-minibuffer-line* (pane prompt &key default initial completions history)
  "Read one line: CLIM accept/input editing for everything except history.

CG1.1 过渡实现：普通提示走 `READ-MINIBUFFER-LINE-VIA-ACCEPT`（CLIM accept），
`:COMPLETIONS` 走 `COMPLETE-INPUT`，`:INITIAL` 走 accept 的 `:insert-default`；
只有 `:HISTORY`（M-p/M-n）仍走手写读入器——fork 的 input editing 还没有历史
手势，等 CG1.5 的 input context/命令循环一起补。"
  (cond
    ;; M-p/M-n 历史还没接 CLIM（input editing 需要历史手势），仍走手写读入器。
    (history
     (%read-minibuffer-line-legacy pane prompt
                                   :default default
                                   :history history))
    (initial
     (read-minibuffer-line-with-initial pane prompt initial :default default))
    (completions
     (read-minibuffer-line-completing pane prompt completions :default default))
    (t
     (read-minibuffer-line-via-accept pane prompt :default default))))

(defun %read-minibuffer-line-legacy (pane prompt &key default initial completions history)
  "Legacy hand-written line reader (completions / history / initial content).

Kept only for the features CLIM accept does not cover yet in this fork: a
completion list with TAB/C-n/C-p cycling, M-p/M-n history, and :INITIAL prefill.
Plain reads go through `READ-MINIBUFFER-LINE-VIA-ACCEPT` (CG1.1).

在 PANE 上读一整行（先显示 PROMPT）：可打印字符累积、退格删一个、Return 结束、Escape 取消。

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
                     (display-message
                      "补全候选：~{~a~^  ~}~:[~;  …~]（C-n/C-p 选）"
                      (subseq completions 0 (min 10 (length completions)))
                      (> (length completions) 10))))))
             (history-previous ()
               (when (null history)
                 (eikonal.clim:beep)
                 (display-message "没有历史"))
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
                  (display-message "没有候选"))
                 (t
                  (setf match-index (mod (+ match-index delta)
                                         (length match-set)))
                  (replace-text (nth match-index match-set))
                  (redraw)
                  (display-message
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
             (display-message "~a is not bound"
                                   (eikonal.esclados.utils:gesture-name raw)))
            ((and (characterp gesture) (graphic-char-p gesture))
             (setf history-index -1)
             (vector-push-extend gesture chars)
             (setf match-set nil match-index -1)
             (redraw))))))))
