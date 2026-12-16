;;; check-chat-transcript-ink.lisp --- 对话区定稿的正式回复正文应当是纯黑墨色。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-transcript-ink.lisp
;;;
;;; 用户 2026-12-16 报：「对话区的正式回复文字似乎颜色变淡了？」流式回答在
;;; CHAT-LIVE-PANE 里画 +BLACK+，定稿落进转录文档后基准上下文没有墨色，落到窗格前景
;;; （主题 default #1f2328）。这里建离屏 frame，追加一条带行内代码和链接的助手消息，
;;; 包一层 RENDER-TEXT 记录每段文字最终拿到的 :INK，断言：
;;;   1. 正文文字画的是 +BLACK+；
;;;   2. 链接仍是链接蓝，不被基准墨色吃掉；
;;;   3. 角色/时间行（meta 墨）保持原样，不跟着变黑。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))
(handler-bind ((warning #'muffle-warning))
  (eikonal.theme:load-theme :eikonal-light))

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
(defvar *render-text-inks* nil
  "包住 RENDER-TEXT 后的 (文字 . :ink) 清单（倒序）。")

(defun wait-until (predicate &key (seconds 90))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.surface)

(defparameter *probe-message*
  (format nil "正式回复正文颜色测试：~a~%~%行内代码 `probe-code` 和链接 [probe-link](https://example.invalid/x) 另算。"
          "这一段是纯黑正文，跟流式回答时的墨色一致。"))

(define-internal-command (com-probe-transcript-ink :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (session (eikonal.editor.chat::frame-chat-session frame))
             (profile (document-surface-font-profile-name
                       pane (document-surface-session pane))))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (eikonal.chat:chat-append-message session :assistant *probe-message*)
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (sleep 0.5)
        (setf cl-user::*out* (list :profile profile
                                   :count (length cl-user::*render-text-inks*))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

;; 包住 RENDER-TEXT：只记录最终交给绘制原语的 :INK，不改任何行为。
(let ((orig (symbol-function 'eikonal.typesetting.clim:render-text)))
  (setf (symbol-function 'eikonal.typesetting.clim:render-text)
        (lambda (stream text x y &rest args)
          (when (stringp text)
            (push (cons text (getf args :ink)) *render-text-inks*))
          (apply orig stream text x y args))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "transcript ink probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.surface::com-probe-transcript-ink))
       (wait-until (lambda () (or *out* *error*)) :seconds 240)
       (check "对话转录墨色探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (handler-case
           (progn
             (let* ((captures *render-text-inks*)
                    (body (find-if (lambda (row) (search "纯黑" (car row)))
                                   captures))
                    (body-char (find-if (lambda (row) (string= "纯" (car row)))
                                        captures))
                    (body-ink (or (cdr body) (cdr body-char)))
                    (expected-link (or (ignore-errors
                                         (eikonal.theme:face-ink :link :foreground nil))
                                       eikonal.clim:+blue+))
                    (base (eikonal.typesetting.clim::make-render-context
                           :ink eikonal.clim:+black+))
                    (link-ink (eikonal.typesetting.clim::text-attributes-ink
                               (list :link t) base))
                    (meta (eikonal.clim:make-gray-color 0.45))
                    (meta-ink (eikonal.typesetting.clim::text-attributes-ink
                               (list :ink meta) base)))
               (format t "~&@@@ profile=~s 捕获数=~d~%" (getf *out* :profile) (length captures))
               (format t "~&@@@ 正文 = ~s~%" (or body body-char))
               (check "找得到正文文字绘制" (not (null body-ink))
                      (format nil "~s" (or body body-char)))
               (check "正文画的是纯黑 +BLACK+"
                      (eq body-ink eikonal.clim:+black+)
                      (format nil "ink=~s" body-ink))
               (check "链接文字仍取链接蓝（不被正文基准墨色吃掉）"
                      (eq link-ink expected-link)
                      (format nil "ink=~s expected=~s" link-ink expected-link))
               (check "显式 :INK 属性仍优先于基准墨色"
                      (eq meta-ink meta)
                      (format nil "ink=~s expected=~s" meta-ink meta))))
         (error (condition)
           (format t "~&@@@ 报告出错：~a~%" condition))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 对话转录墨色探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
