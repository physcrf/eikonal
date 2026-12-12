;;; check-ask-pane.lisp --- CG1.2: non-blocking ASK-PANE in the editor frame.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ask-pane.lisp
;;;
;;; ASK-PANE adopts an ACCEPT-VALUES-PANE into the rack above the minibuffer and
;;; returns immediately.  The frame loop keeps running; submitting (OK/Cancel)
;;; collects the query values on the frame thread and calls the callback.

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
(defvar *state* nil)
(defvar *callback* nil)
(defvar *marker* nil)
(defvar *error* nil)
(defvar *previous-focus* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-ask-pane-marker :command-table global-table) ()
  (setf cl-user::*marker* t))

(define-internal-command (com-probe-ask-pane :command-table global-table) ()
  (setf cl-user::*callback* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*state*
            (ask-pane (list (list :name :name :prompt "Name: "
                                  :type 'string :default "pane"))
                      :callback (lambda (result cancelled invalid)
                                  (setf cl-user::*callback*
                                        (list result cancelled invalid)))))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-ask-pane-cancel :command-table global-table) ()
  (setf cl-user::*callback* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*state*
            (ask-pane (list (list :name :name :prompt "Name: "
                                  :type 'string :default "pane"))))
    (error (condition)
      (setf cl-user::*error* condition))))
(define-internal-command (com-probe-ask-pane-timeout :command-table global-table) ()
  (setf cl-user::*callback* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*state*
            (ask-pane (list (list :name :name :prompt "Name: "
                                  :type 'string :default "pane"))
                      :timeout 0.3))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-ask-pane-invalid :command-table global-table) ()
  (setf cl-user::*callback* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*state*
            (ask-pane (list (list :name :count :prompt "Even: "
                                  :type 'integer :default 7
                                  :validate #'evenp))
                      :enforce-validation t))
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
              :name "ask-pane probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       ;; 启动时的 focus-gained 可能晚一拍才把 port focus 放到 activity pane；
       ;; 等它稳定再记“打开前焦点”。
       (sleep 0.2)
       (setf *previous-focus*
             (eikonal.clim:port-keyboard-input-focus (eikonal.clim:port *frame*)))

       ;; Open the form; it should return immediately.
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-pane))
       (wait-until (lambda () (or *state* *error*)))
       (if *error*
           (check "ASK-PANE 创建没有报错" nil (princ-to-string *error*))
           (progn
             (check "ASK-PANE 立即返回状态（未阻塞）"
                    (and *state* (not (eikonal.editor.base:ask-pane-done-p *state*))))
             (check "ASK-PANE 打开时键盘焦点在表单上"
                    (typep (eikonal.clim:port-keyboard-input-focus
                            (eikonal.clim:port *frame*))
                           'eikonal.editor.base::ask-pane))
             (let ((sheet (eikonal.clim:frame-top-level-sheet *frame*)))
               (eikonal.clim:handle-event
                sheet
                (make-instance 'eikonal.clim.extensions:window-manager-focus-event
                               :sheet sheet)))
             (sleep 0.2)
             (check "OS focus-gained 后键盘焦点仍在表单上"
                    (typep (eikonal.clim:port-keyboard-input-focus
                            (eikonal.clim:port *frame*))
                           'eikonal.editor.base::ask-pane))
             ;; The frame loop is free while the pane is displayed.
             (setf *marker* nil)
             (eikonal.clim:execute-frame-command *frame*
                                                '(eikonal.editor.base::com-ask-pane-marker))
             (check "表单显示时 frame 命令循环仍在跑"
                    (wait-until (lambda () *marker*) :seconds 3))
             (eikonal.editor.base:ask-pane-submit *state*)
             (wait-until (lambda () (eikonal.editor.base:ask-pane-done-p *state*)))
             (check "ASK-PANE 提交返回字段值"
                    (equal '((:name . "pane"))
                           (eikonal.editor.base:ask-pane-result *state*))
                    (format nil "result=~s" (eikonal.editor.base:ask-pane-result *state*)))
             (check "ASK-PANE 回调收到同样的结果"
                    (equal '(((:name . "pane")) nil nil) *callback*)
                    (format nil "callback=~s" *callback*))
             (check "ASK-PANE 关闭后焦点回退"
                    (eq *previous-focus*
                        (eikonal.clim:port-keyboard-input-focus
                         (eikonal.clim:port *frame*))))))
       ;; Cancel path.
       (setf *state* nil *callback* nil *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-pane-cancel))
       (wait-until (lambda () (or *state* *error*)))
       (when *state*
         (eikonal.editor.base:ask-pane-submit *state* :cancel t)
         (wait-until (lambda () (eikonal.editor.base:ask-pane-done-p *state*)))
         (check "ASK-PANE 取消返回 cancelled"
                (and (eikonal.editor.base:ask-pane-cancelled *state*)
                     (null (eikonal.editor.base:ask-pane-result *state*)))
                (format nil "cancelled=~s" (eikonal.editor.base:ask-pane-cancelled *state*))))
       ;; Timeout path.
       (setf *state* nil *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-pane-timeout))
       (wait-until (lambda () (or *state* *error*)))
       (when *state*
         (wait-until (lambda () (eikonal.editor.base:ask-pane-done-p *state*)) :seconds 3)
         (check "ASK-PANE 超时自动取消"
                (and (eikonal.editor.base:ask-pane-cancelled *state*)
                     (eikonal.editor.base:ask-pane-done-p *state*))
                (format nil "cancelled=~s done=~s"
                        (eikonal.editor.base:ask-pane-cancelled *state*)
                        (eikonal.editor.base:ask-pane-done-p *state*))))
       ;; Enforced validation keeps the pane open on an invalid submit.
       (setf *state* nil *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-pane-invalid))
       (wait-until (lambda () (or *state* *error*)))
       (when *state*
         (eikonal.editor.base:ask-pane-submit *state*)
         (sleep 0.3)
         (check "ASK-PANE 校验失败时保持打开"
                (not (eikonal.editor.base:ask-pane-done-p *state*))
                (format nil "done=~s" (eikonal.editor.base:ask-pane-done-p *state*)))
         (eikonal.editor.base:ask-pane-submit *state* :cancel t)
         (wait-until (lambda () (eikonal.editor.base:ask-pane-done-p *state*)))
         (check "ASK-PANE 校验失败后可取消"
                (eikonal.editor.base:ask-pane-cancelled *state*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ ASK-PANE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ASK-PANE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ASK-PANE-FAILED~%") (uiop:quit 1)))
