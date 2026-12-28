;;; check-chat-persona-reload.lisp --- 重载 PERSONA.LISP 不丢运行时登记的个人身份。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-persona-reload.lisp
;;;
;;; 个人身份在启动时由 ~/.eikonal.d/config.lisp 注册；活镜像重载 eikonal.chat /
;;; persona.lisp 时，内置表会重新定义。这里用一张临时卡验证登记表会重放，摘要/
;;; 别名也保留；取消登记后重载不会再复活。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defparameter *probe-key* :probe-reload-persona)
(defparameter *probe-name* "probe-reload-persona")
(defparameter *persona-file*
  (merge-pathnames "../../code/chat/persona.lisp" *load-truename*))
(defun reload-persona-file ()
  (handler-bind ((warning #'muffle-warning))
    (load *persona-file*)))

(eikonal.chat:register-chat-persona
 *probe-key* *probe-name*
 "You are a temporary probe persona."
 :label "probe persona"
 :summary "重载探针临时身份"
 :aliases '("probe-alias"))

(check "登记临时个人身份"
       (eikonal.chat:chat-persona-p *probe-key*))

(reload-persona-file)

(check "重载 persona.lisp 后个人身份仍在"
       (eikonal.chat:chat-persona-p *probe-key*)
       (format nil "names=~s" (eikonal.chat:chat-persona-names)))
(check "重载后摘要和别名仍保留"
       (and (equal "重载探针临时身份"
                   (eikonal.chat:chat-persona-summary *probe-key*))
            (eq *probe-key*
                (eikonal.chat:chat-persona-from-name "probe-alias")))
       (format nil "summary=~s alias=~s"
               (eikonal.chat:chat-persona-summary *probe-key*)
               (eikonal.chat:chat-persona-from-name "probe-alias")))
(check "内置身份仍存在"
       (eikonal.chat:chat-persona-p :eikonal-engineer))

(eikonal.chat:unregister-chat-persona *probe-key*)
(reload-persona-file)
(check "取消登记后重载不会复活"
       (not (eikonal.chat:chat-persona-p *probe-key*)))

(format t "~&@@@ CHAT-PERSONA-RELOAD：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
