;;; Esc 的归属：focus manager 的 path 策略把普通窗格写成 `:OWNER :PANE`，而
;;; `FOCUS-ESCAPE` 只认 `:CHAT-TRANSCRIPT` / `:CHAT-INPUT` / `:EDITOR` 三个 owner。
;;; owner 变成 `:PANE` 之后，聊天面板里的 Esc 掉进编辑区分支跑 `:TOGGLE-CHAT`，
;;; 把聊天列收起来（用户 2026-12-13 报「在聊天面板按 ESC 应该是开关编辑面板」）。
;;;
;;; 这里验 `FOCUS-ESCAPE-OWNER` 的还原规则：`:PANE` 按焦点种类还原，其它 owner
;;; （补全/帮助/临时窗口/模态 path 显式声明的）原样尊重。纯函数，不需要真窗口。
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(ql:quickload "eikonal.editor" :silent t)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%"
          (if ok "通过" "失败") name detail)
  (finish-output))

(defun text-of (thing)
  (and thing (princ-to-string thing)))

;;; 探针自己的 focus target 替身：只要能被两个泛函数问到 owner 与 kind 就够了。
(defclass probe-target ()
  ((owner :initarg :owner :accessor eikonal.editor.surface::focus-target-owner)
   (kind :initarg :kind :reader probe-target-kind)))

(defmethod eikonal.editor.surface:focus-target-kind ((target probe-target))
  (probe-target-kind target))

(defun owner-of (owner kind)
  (eikonal.editor.base::focus-escape-owner
   (make-instance 'probe-target :owner owner :kind kind)))

(defun probe ()
  (check "对话区 + path 的 :PANE → :CHAT-TRANSCRIPT"
         (eq (owner-of :pane :transcript) :chat-transcript)
         (format nil "~s" (owner-of :pane :transcript)))
  (check "输入框 + path 的 :PANE → :CHAT-INPUT"
         (eq (owner-of :pane :input) :chat-input)
         (format nil "~s" (owner-of :pane :input)))
  (check "编辑区 + path 的 :PANE → :EDITOR"
         (eq (owner-of :pane :editor) :editor)
         (format nil "~s" (owner-of :pane :editor)))
  (check "补全层（:COMPLETION）不被改写"
         (eq (owner-of :completion :transcript) :completion)
         (format nil "~s" (owner-of :completion :transcript)))
  (check "显式声明的 :CHAT-INPUT 原样保留"
         (eq (owner-of :chat-input :transcript) :chat-input)
         (format nil "~s" (owner-of :chat-input :transcript)))
  (check "对话区 target 的默认 owner 仍是 :CHAT-TRANSCRIPT"
         (eq (eikonal.editor.surface:focus-target-default-owner
              (make-instance 'eikonal.editor.surface::transcript-focus))
             :chat-transcript)
         "见 FOCUS-TARGET-DEFAULT-OWNER"))

(handler-case (probe)
  (error (condition)
    (incf *failures*)
    (format t "~&@@@ 失败 探针自身中断  ~a~%" (text-of condition))))

(format t "~&@@@ Esc 归属探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-ESCAPE-OWNER-OK~%") (finish-output) (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-ESCAPE-OWNER-FAILED~%") (finish-output) (uiop:quit 1)))
