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
    ;; M-p/M-n 历史还不能在 CLIM 的 READ-TOKEN 层做（它会累积半行文本，替换缓冲区
    ;; 只会把新条目接到旧累积串后面；重扫又吞掉后续 M-p）。历史留给 CG1.5 的
    ;; input context/命令循环；这里保留一个只做历史的读入器。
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

(defun %read-minibuffer-line-legacy (pane prompt &key default history)
  "History-only line reader: M-p/M-n, Return, Escape, Backspace, printable chars.

Temporary (CG1.5): CLIM's ACCEPT cannot do history yet.  READ-TOKEN accumulates
the token it is parsing, so replacing the editing buffer when M-p arrives mid-token
appends instead of replacing ("onetwo"); rescuing with a rescan swallows the
following M-p.  History therefore stays in this small reader until the input
context/command-loop slice integrates it with CLIM input editing.  Completion and
initial prefill no longer use this function."
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0))
        (entries (copy-list history))
        (index -1)
        (draft ""))
    (labels ((text () (coerce chars 'string))
             (redraw ()
               (eikonal.clim:window-clear pane)
               (format pane "~a~a" prompt (text))
               (finish-output pane))
             (replace-text (string)
               (setf (fill-pointer chars) 0)
               (loop for char across string do (vector-push-extend char chars))
               (redraw))
             (previous ()
               (cond ((< (1+ index) (length entries))
                      (when (= index -1)
                        (setf draft (text)))
                      (incf index)
                      (replace-text (nth index entries)))
                     (t (eikonal.clim:beep))))
             (next ()
               (cond ((plusp index)
                      (decf index)
                      (replace-text (nth index entries)))
                     ((zerop index)
                      (setf index -1)
                      (replace-text draft))
                     (t (eikonal.clim:beep)))))
      (redraw)
      (loop
        (let* ((raw (eikonal.clim:read-gesture :stream pane))
               (gesture (gesture-char-or-key-name raw)))
          (cond
            ((or (and (characterp gesture) (char= gesture #\Escape))
                 (eq gesture :escape))
             (return (values nil t)))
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
               (redraw)))
            ((gesture-meta-key-p raw '(:p)) (previous))
            ((gesture-meta-key-p raw '(:n)) (next))
            ((gesture-command-modifier-p raw)
             (display-message "~a is not bound"
                              (eikonal.esclados.utils:gesture-name raw)))
            ((and (characterp gesture) (graphic-char-p gesture))
             (setf index -1)
             (vector-push-extend gesture chars)
             (redraw))))))))
