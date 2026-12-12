;;; check-mx-focus.lisp --- FM1.4：M-x 的 :mx modal binding。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-mx-focus.lisp
;;;
;;; 读键循环仍是 smex 自己的 read-gesture；这里验 binding 合同：
;;;   * 打开后 current-binding 是 :mx，port focus == 迷你缓冲窗格；
;;;   * binding 的 cursor 就是 smex-session 的 list cursor（身份同一）；
;;;   * 点浮层/重复确认不 push 第二层；
;;;   * 关闭走 (to nil)，port focus 恢复到打开前。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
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
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-mx-focus :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.clim:frame-standard-input frame))
             (port (eikonal.clim:port frame))
             (session (eikonal.smex:smex-session-for-frame frame :create t))
             (before (eikonal.clim:port-keyboard-input-focus port)))
        (eikonal.smex:smex-session-reset session 'probe-table "M-x ")
        (setf (eikonal.smex:smex-session-candidates session)
              (list (eikonal.smex:make-smex-candidate "alpha" 'alpha)
                    (eikonal.smex:make-smex-candidate "beta" 'beta)
                    (eikonal.smex:make-smex-candidate "gamma" 'gamma)))
        (let ((cursor (eikonal.smex::smex-session-cursor session)))
          (eikonal.smex::smex-focus-open frame pane cursor)
          (let* ((focus (gethash frame eikonal.smex::*smex-focus-frames*))
                 (binding (and focus (eikonal.focus:current-binding focus))))
            (setf cl-user::*result*
                  (list :pane pane
                        :before before
                        :port-after-open (eikonal.clim:port-keyboard-input-focus port)
                        :binding-kind (and binding (eikonal.focus:binding-kind binding))
                        :cursor-same (and binding
                                          (eq cursor (eikonal.focus:binding-cursor binding)))
                        :depth (and focus (length (eikonal.focus:frame-binding-stack focus)))
                        :selected-before (eikonal.smex:smex-session-selected session)
                        :gesture-reader
                        (not (null eikonal.smex::*smex-focus-gesture-reader*))))
            ;; 选中项跟着 binding 的 cursor 走。
            (eikonal.focus:cursor-move
             cursor
             (eikonal.focus:make-move-operation :unit :item :direction :next))
            (setf (getf cl-user::*result* :selected-after)
                  (eikonal.smex:smex-session-selected session))
            (setf (getf cl-user::*result* :cursor-pos-after)
                  (eikonal.focus:location-position
                   (eikonal.focus:cursor-location cursor)))
            ;; 点浮层：确认 binding，不 push 第二层。
            (eikonal.smex::smex-focus-activate frame)
            (setf (getf cl-user::*result* :depth-after-activate)
                  (length (eikonal.focus:frame-binding-stack focus)))
            (setf (getf cl-user::*result* :port-after-activate)
                  (eikonal.clim:port-keyboard-input-focus port))
            (eikonal.smex::smex-focus-close frame)
            (setf (getf cl-user::*result* :focus-after-close)
                  (gethash frame eikonal.smex::*smex-focus-frames*))
            (setf (getf cl-user::*result* :port-after-close)
                  (eikonal.clim:port-keyboard-input-focus port))
            (setf (getf cl-user::*result* :done) t))))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "mx-focus probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-mx-focus))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "M-x binding 探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "smex 已注入 binding 读键钩子"
                    (getf result :gesture-reader))
             (check "打开后 binding 是 :mx"
                    (eq :mx (getf result :binding-kind)))
             (check "binding 的 cursor 是 session 的 list cursor"
                    (getf result :cursor-same))
             (check "打开后 port focus == 迷你缓冲"
                    (eq (getf result :pane) (getf result :port-after-open)))
             (check "只有一层 binding"
                    (= 1 (getf result :depth)))
             (check "cursor 移动改的就是 smex 选中项"
                    (and (= 0 (getf result :selected-before))
                         (= 1 (getf result :selected-after)))
                    (format nil "before=~s after=~s pos=~s"
                            (getf result :selected-before)
                            (getf result :selected-after)
                            (getf result :cursor-pos-after)))
             (check "重复点浮层不 push 第二层"
                    (= 1 (getf result :depth-after-activate)))
             (check "重复点浮层后 port focus 仍是迷你缓冲"
                    (eq (getf result :pane) (getf result :port-after-activate)))
             (check "关闭后 focus frame 摘掉"
                    (null (getf result :focus-after-close)))
             (check "关闭后 port focus 恢复到打开前"
                    (eq (getf result :before) (getf result :port-after-close))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ MX-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MX-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MX-FOCUS-FAILED~%") (uiop:quit 1)))
