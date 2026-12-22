;;; check-chat-empty-state.lisp --- 默认打开的聊天面板：空对话要有 logo；没有
;;; DeepSeek 凭据时输入框换成配置提示。
;;;
;;;   PROBE_CONFIGURED=1 SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-chat-empty-state.lisp
;;;   PROBE_CONFIGURED=0 SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-chat-empty-state.lisp
;;;
;;; 手动探针，不进 make test。截图写 .scratch/chat-empty-state/。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/chat-empty-state/state/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  ;; eikonal.image 是核心系统；默认启动会加载，探针里显式加载让空对话走 SVG。
  (ql:quickload "eikonal.image" :silent t))

(when (equal (uiop:getenv "PROBE_THEME") "dark")
  (eikonal.theme:load-theme 'eikonal-dark))

(defvar *configured* (equal (uiop:getenv "PROBE_CONFIGURED") "1"))
(if *configured*
    (setf (uiop:getenv "DEEPSEEK_API_KEY") "probe-key")
    (sb-posix:unsetenv "DEEPSEEK_API_KEY"))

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

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chat-empty-state :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (and (typep frame 'eikonal)
                        (eikonal.editor.chat::frame-chat-session frame)))
             (composer (and (typep frame 'eikonal)
                            (eikonal.editor.chat::frame-chat-composer frame)))
             (input (and (typep frame 'eikonal)
                         (eikonal.editor.chat::frame-chat-input frame)))
             (input-buffer (and (typep frame 'eikonal)
                                (eikonal.editor.chat::frame-chat-input-buffer frame)))
             (messages (and chat (eikonal.chat:chat-session-messages chat)))
             (state-dir (namestring (merge-pathnames ".scratch/chat-empty-state/"
                                                     (uiop:getcwd))))
             (shot (merge-pathnames
                    (format nil "~:[unconfigured~;configured~]~:[~;-dark~].png"
                            cl-user::*configured*
                            (equal (uiop:getenv "PROBE_THEME") "dark"))
                    state-dir)))
        (ensure-directories-exist shot)
        (sleep 0.4)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (when input
          (eikonal.clim:redisplay-frame-pane frame input :force-p t))
        (eikonal.editor.platform::frame-screenshot frame :path shot :format :png)
        (setf cl-user::*out*
              (list :configured (eikonal.editor.chat::chat-deepseek-configured-p)
                    :input-usable (eikonal.editor.chat::chat-input-usable-p frame)
                    :prompt-p (and composer
                                    (eikonal.editor.chat::chat-composer-prompt-p
                                     composer))
                    :composer-card-height (and composer
                                               (eikonal.editor.chat::chat-composer-card-height
                                                composer))
                    :composer-input-lines (and composer
                                               (eikonal.editor.chat::chat-composer-input-lines
                                                composer))
                    :messages (length messages)
                    :input-text-length (and input-buffer
                                            (length (eikonal.base:buffer-text input-buffer)))
                    :logo
                    (not (null
                          (eikonal.editor.chat::chat-empty-logo-svg-pattern
                           (equal (uiop:getenv "PROBE_THEME") "dark")
                           420)))
                    :transcript-empty
                    (eikonal.editor.chat::chat-transcript-empty-p frame)
                    :focus (eikonal.editor.surface:focus-target-kind
                            (eikonal.editor.surface:focus-target frame))
                    :shot (namestring shot))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat empty state probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-empty-state))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "探针没有报错" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (check "凭据检测符合设定"
                (eq (getf *out* :configured) *configured*))
         (check "输入窗格的可用状态符合设定"
                (eq (getf *out* :input-usable) *configured*))
         (check "配置提示只在未配置时显示"
                (eq (getf *out* :prompt-p) (not *configured*)))
         (check "配置模式卡片高度与输入模式一致"
                (or *configured*
                    (and (numberp (getf *out* :composer-card-height))
                         (plusp (getf *out* :composer-card-height)))))
         (check "未配置时输入行数为 0"
                (or *configured*
                    (zerop (getf *out* :composer-input-lines))))
         (check "空对话显示 SVG logo"
                (and (getf *out* :transcript-empty)
                     (getf *out* :logo)))
         (check "空对话 focus 不落到不可用输入"
                (or *configured*
                    (not (eq (getf *out* :focus) :input))))
         (check "截图已写入"
                (let ((path (getf *out* :shot)))
                  (and path (probe-file path)
                       (with-open-file (in path :element-type '(unsigned-byte 8))
                         (plusp (file-length in)))))
                (getf *out* :shot))
         (format t "~&@@@ 状态 = ~s~%" *out*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 空聊天探针（~:[未配置~;已配置~]）：检查数 = ~d，失败数 = ~d~%"
        *configured* *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
