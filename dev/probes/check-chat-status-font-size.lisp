;;; check-chat-status-font-size.lisp --- 回合结束后那行统计的字号不能比跑着那行大。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-status-font-size.lisp
;;;
;;; 用户 2026-12-14 报：「思考完之后，输入框上面 AI 用量条字体突然变很大」。
;;;
;;; 根因：聊天状态行跑着时（`深度求索中，用时 12.3 秒'）用窗格自己的字号画，回合结束后的
;;; 统计行（`56步 · 用时 … · 缓存命中99%'）另按 +CHAT-STATUS-STATS-MAX-FONT-SIZE+ = 22
;;; 挑档，而窗格字号是 +INFO-PANE-TEXT-STYLE+ = 14 —— 一结束就整行突然变大。
;;;
;;; 判据：统计行挑出来的字号必须 = 状态行自己的字号（宽页区、页区量不出来两种情形），
;;; 只有窄页区才允许往下缩，且不低过最小档。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)
(defvar *sample-text*
  "56步 · 用时 28.3 秒 · 28.3 tok/s · 1.5k tok · 缓存命中99% · 上下文19% · 18:42")

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun style-size (style) (eikonal.clim:text-style-size style))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chat-status-font :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             ;; 状态行窗格由 frame 自己记着（GUI-LAYOUT.LISP 的 FRAME-CHAT-STATUS）；
             ;; 离屏 frame 里聊天区不一定挂在 top-level sheet 下，别靠遍历找。
             (pane (frame-chat-status frame))
             (own-size (and pane
                            (eikonal.clim:text-style-size
                             (eikonal.clim:medium-text-style pane))))
             (page (and pane (ignore-errors
                              (eikonal.clim.extensions:stream-line-width pane))))
             (style (lambda (available)
                      (and pane
                           (eikonal.editor.chat:chat-status-stats-style
                            pane cl-user::*sample-text* available)))))
        (setf cl-user::*out*
              (list :pane (and pane (class-name (class-of pane)))
                    :own-size own-size
                    :page page
                    :max-constant eikonal.editor.chat::+chat-status-stats-max-font-size+
                    :min-constant eikonal.editor.chat::+chat-status-stats-min-font-size+
                    :wide-size (and (funcall style page) (eikonal.clim:text-style-size (funcall style page)))
                    :unmeasured-size (and (funcall style nil)
                                          (eikonal.clim:text-style-size (funcall style nil)))
                    :narrow-size (and (funcall style 300)
                                      (eikonal.clim:text-style-size (funcall style 300))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat status font probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-chat-status-font))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "状态行字号探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((own (getf *out* :own-size))
              (wide (getf *out* :wide-size))
              (unmeasured (getf *out* :unmeasured-size))
              (narrow (getf *out* :narrow-size))
              (min-size (getf *out* :min-constant))
              (page (getf *out* :page)))
         (format t "~&@@@ 参考：窗格字号 ~a / 页区 ~a / 统计行 宽页 ~a / 未量出 ~a / 窄页(300) ~a~%"
                 own page wide unmeasured narrow)
         (check "统计行字号 = 状态行自己的字号（回合结束不再突然变大）"
                (and own wide (= wide own))
                (format nil "wide=~a own=~a" wide own))
         (check "页区还没量出来时也不挑更大的字号"
                (and own unmeasured (= unmeasured own))
                (format nil "unmeasured=~a own=~a" unmeasured own))
         (check "窄页区仍会往下缩，且不低过最小档"
                (and narrow own (<= narrow own) (>= narrow min-size))
                (format nil "narrow=~a min=~a" narrow min-size))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 聊天状态行字号探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
