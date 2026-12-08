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

(defun read-minibuffer-line-with-history (pane prompt history &key default)
  "Read a line with M-p/M-n history through CLIM accept (CG1.1).

HISTORY is a list of strings, newest first; the fork's non-standard
`:history-entries` accept keyword installs it on the editing stream.  M-p/M-n
replace the buffer and restart READ-TOKEN, so consecutive history keys work."
  (let ((eikonal.clim:*abort-gestures*
          (cons #\Escape eikonal.clim:*abort-gestures*)))
    (handler-case
        (values (if default
                    (eikonal.clim:accept 'string
                                         :stream pane
                                         :prompt prompt
                                         :default default
                                         :default-type 'string
                                         :history-entries history)
                    (eikonal.clim:accept 'string
                                         :stream pane
                                         :prompt prompt
                                         :history-entries history))
                nil)
      (eikonal.clim:abort-gesture ()
        (values nil t)))))

(defun read-minibuffer-line* (pane prompt &key default initial completions history)
  "Read one line through CLIM input editing.

- plain / `:DEFAULT` -> `READ-MINIBUFFER-LINE-VIA-ACCEPT` (accept 'string)
- `:COMPLETIONS` -> `READ-MINIBUFFER-LINE-COMPLETING` (complete-input)
- `:INITIAL` -> `READ-MINIBUFFER-LINE-WITH-INITIAL` (:insert-default)
- `:HISTORY` -> `READ-MINIBUFFER-LINE-WITH-HISTORY` (fork's :history-entries +
  READ-TOKEN restart)

The hand-written reader that used to back all four paths is gone (CG1.1)."
  (cond
    (history
     (read-minibuffer-line-with-history pane prompt history :default default))
    (initial
     (read-minibuffer-line-with-initial pane prompt initial :default default))
    (completions
     (read-minibuffer-line-completing pane prompt completions :default default))
    (t
     (read-minibuffer-line-via-accept pane prompt :default default))))
