;;; question-focus.lisp --- FM1.2：问题框的 :question modal binding。
;;;
;;; 以前问题选择框自带 index/previous-focus，并直接 setf
;;; PORT-KEYBOARD-INPUT-FOCUS；现在它只是 EIKONAL.FOCUS 的一个 modal binding：
;;;
;;;   * cursor 是 LIST-CURSOR（行/option/custom/cancel；wrap）；
;;;   * binding 的 event-target 就是转录像格，port focus 由事务唯一的 hook 写；
;;;   * Esc/Enter/数字/↑↓ 是 cursor 操作，不是第二套按键分派；
;;;   * 关闭是 (to nil) 的 transition，恢复打开前的 binding（含 pane）。
;;;
;;; 投影仍由 QUESTIONS-ASK.LISP 的 overlay painter 画；picker 只提供行几何。

(cl:in-package #:eikonal.editor.chat)

(defclass question-focus-frame (eikonal.focus:focus-frame)
  ((port :initarg :port :reader question-focus-frame-port)
   (cursor :initarg :cursor :initform nil :accessor question-focus-frame-cursor)
   (event-target :initarg :event-target :initform nil
                 :accessor question-focus-frame-event-target)
   (restore-target :initarg :restore-target :initform nil
                   :accessor question-focus-frame-restore-target))
  (:documentation
   "一个 frame 上问题浮层的 modal binding 宿主；只在 frame 线程用，随问题开/关。"))

(defmethod eikonal.focus::%frame-port-focus-apply ((frame question-focus-frame) target)
  "问题 binding 的唯一 port-focus 写点：把键盘焦点交给 event-target，并记 undo。
关闭时恢复打开前的窗格；那个窗格可能已经不在了，忽略错误。"
  (let* ((port (question-focus-frame-port frame))
         ; swallow-ok: 问答浮层焦点回落；命令循环继续
         (before (and port (ignore-errors
                             (eikonal.clim:port-keyboard-input-focus port))))
         ;; 关闭（TARGET NIL）恢复打开前的窗格；不是恢复 "before"（那是本层窗格）。
         (target (or target (question-focus-frame-restore-target frame))))
    (when (and port target)
      (eikonal.clim:activate-sheet-input-focus target))
    (lambda ()
      (when (and port before)
        ; swallow-ok: 问答浮层焦点回落；命令循环继续
        (ignore-errors
          (eikonal.clim:activate-sheet-input-focus before))))))

(defun %question-refresh-caret-pane (frame)
  "模态开关后重画底层 caret 所在窗格：隐藏/恢复不只影响下一次绘制。

文档窗格只重画 caret 那一块：`caret-shown-p` 依赖模态栈，局部重画会经
`HANDLE-REPAINT` 重装 decoration（光标从层里消失/回来），像素也一起擦/补。
以前一律 `REDISPLAY-FRAME-PANE :FORCE-P T`：焦点在转录区时弹一次提问框就把
整段几千条记录的对话重画一遍（2026-12-14 用户报「选择框非常卡顿」）。"
  ; swallow-ok: 问答浮层焦点回落；命令循环继续
  (let ((pane (ignore-errors
                (eikonal.editor.base:focus-target-caret-pane
                 (eikonal.editor.surface:focus-target frame)))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (let ((rect (and (typep pane 'eikonal.editor.surface:document-surface-pane)
                       ; swallow-ok: 问答浮层焦点回落；命令循环继续
                       (ignore-errors
                         (eikonal.editor.surface:document-surface-caret-rect pane)))))
        (if rect
            (eikonal.editor.surface:document-surface-repaint-rect pane rect)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defun question-focus-current-cursor (frame)
  (let ((focus (eikonal.editor.base::frame-question-focus frame)))
    (and focus (question-focus-frame-cursor focus))))

(defun question-focus-open (frame cursor &key pane)
  "打开（或复用）FRAME 的问题 binding，把 CURSOR 激活成 :question modal。

调用方负责 rows/picker；这里只管 binding/port focus/generation。返回 focus frame。"
  (check-type frame eikonal)
  (check-type cursor eikonal.focus:cursor)
  (let ((focus (or (eikonal.editor.base::frame-question-focus frame)
                   (setf (eikonal.editor.base::frame-question-focus frame)
                         (make-instance 'question-focus-frame
                                        :port (eikonal.clim:port frame)
                                        :cursor cursor
                                        :event-target pane
                                        :restore-target
                                        ; swallow-ok: 问答浮层焦点回落；命令循环继续
                                        (ignore-errors
                                          (eikonal.clim:port-keyboard-input-focus
                                           (eikonal.clim:port frame))))))))
    (setf (question-focus-frame-cursor focus) cursor
          (question-focus-frame-event-target focus) pane)
    (eikonal.focus:cursor-begin-transaction cursor)
    (eikonal.focus:activate-binding focus cursor
                                    :kind :question
                                    :pane pane
                                    :event-target pane
                                    :reason :modal-push)
    ;; FM2 S3：modal 层级记进 GUI frame 的 manager（Esc/关闭只 leave）。
    (eikonal.editor.base::frame-focus-modal-enter
     frame focus :kind :modal :owner :question
     :cursor cursor :event-target pane)
    (%question-refresh-caret-pane frame)
    focus))

(defun question-focus-activate (frame)
  "点卡片/重新聚焦：确认 binding 还是这个 cursor；不是就重新装一次。

不抢迷你缓冲，也不 push 第二层；重复点只重设 port focus。返回 T/NIL。"
  (let* ((focus (eikonal.editor.base::frame-question-focus frame))
         (cursor (and focus (question-focus-frame-cursor focus)))
         (binding (and focus (eikonal.focus:current-binding focus))))
    (when (and focus cursor)
      (cond
        ((and binding (eq cursor (eikonal.focus:binding-cursor binding)))
         (eikonal.clim:activate-sheet-input-focus
          (question-focus-frame-event-target focus))
         t)
        (t
         (question-focus-open frame cursor
                              :pane (question-focus-frame-event-target focus))
         t)))))

(defun question-focus-active-p (frame)
  (let ((focus (eikonal.editor.base::frame-question-focus frame)))
    (and focus (eikonal.focus:current-binding focus) t)))

(defun question-focus-close (frame)
  "关闭问题 binding：走 (to nil) 的 transition，恢复打开前的 port focus。"
  (let ((focus (eikonal.editor.base::frame-question-focus frame)))
    (when focus
      (eikonal.focus::deactivate-binding focus :reason :modal-pop)
      (eikonal.editor.base::frame-focus-modal-leave frame focus)
      (setf (eikonal.editor.base::frame-question-focus frame) nil)
      (%question-refresh-caret-pane frame))
    focus))
