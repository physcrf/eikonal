;;; check-chat-icon-box.lisp --- 聊天行首图标/鲸鱼方框必须跟正文字号，不跟 UI scale
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-icon-box.lisp
;;;
;;; 用户 2026-12-15：思考时聊天面板的图标突然变大，鲸鱼尾巴也变大了。
;;; 桌面缩放轮询把 *UI-SCALE* 从 0.7 改成 1.125 后，源码重载会按新比例重算
;;; +CHAT-ICON-BOX+（29px），而主题把正文字号钉在 18px。方框必须按 *FONT-SIZE* 取。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%"
          (if ok "通过" "失败") name detail)
  (finish-output))

(defun reload-chat-icons (ui-scale font-size)
  (let ((eikonal.editor.base:*ui-scale* ui-scale)
        (eikonal.editor.base:*font-size* font-size))
    (load (asdf:system-relative-pathname "eikonal.editor" "chat/chat-icons.lisp"))
    eikonal.editor.chat:+chat-icon-box+))

(handler-case
    (progn
      (let ((box (reload-chat-icons 1.125 18)))
        (check "UI scale=1.125、正文 18 时图标方框仍是 18"
               (= box 18)
               (format nil "box=~s" box)))
      (let ((box (reload-chat-icons 1.125 21)))
        (check "UI scale=1.125、正文 21 时图标方框跟正文变 21"
               (= box 21)
               (format nil "box=~s" box)))
      (let ((box (reload-chat-icons 0.7 18)))
        (check "默认 0.7、正文 18 时图标方框 18"
               (= box 18)
               (format nil "box=~s" box))))
  (error (condition)
    (incf *failures*)
    (format t "~&@@@ 失败 探针自身中断  ~a~%" condition)))

(format t "~&@@@ 聊天图标方框探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
