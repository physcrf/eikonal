;;; check-isearch-history-focus.lisp --- FM1.4：历史 isearch 也开 :isearch binding。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-isearch-history-focus.lisp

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
(defvar *setup* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-key (key-name &key character)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state 0
                  :key-name key-name :key-character character)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-history-setup :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (session (frame-chat-session frame))
             (messages (and session (eikonal.chat:chat-session-messages session)))
             (pane (frame-chat-transcript-surface-pane frame)))
        (when session
          (eikonal.chat:chat-append-message session :assistant "intro text")
          (eikonal.chat:chat-append-message session :assistant "search target"))
        (setf messages (and session (eikonal.chat:chat-session-messages session)))
        (eikonal.editor.surface:focus-frame-on frame :transcript)
        (setf cl-user::*setup* (list :count (length messages) :pane pane))
        t)
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "isearch-history probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-history-setup))
       (wait-until (lambda () (or *setup* *error*)))
       (if *error*
           (check "历史搜索前置没报错" nil (princ-to-string *error*))
           (progn
             (check "对话历史至少有一条消息"
                    (plusp (getf *setup* :count))
                    (format nil "~s" *setup*))
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-isearch-forward))
             (check "历史搜索打开 :isearch binding"
                    (wait-until
                     (lambda ()
                       (gethash *frame* eikonal.editor.base::*isearch-focuses*))))
             (let* ((focus (gethash *frame* eikonal.editor.base::*isearch-focuses*))
                    (binding (and focus (eikonal.focus:current-binding focus))))
               (check "历史搜索 binding kind 是 :isearch"
                      (wait-until
                       (lambda ()
                         (let* ((focus (gethash *frame*
                                                eikonal.editor.base::*isearch-focuses*))
                                (binding (and focus
                                              (eikonal.focus:current-binding focus))))
                           (eq :isearch (and binding
                                             (eikonal.focus:binding-kind binding)))))))
               (check "历史搜索 binding cursor 是消息 list-cursor"
                      (wait-until
                       (lambda ()
                         (let* ((focus (gethash *frame*
                                                eikonal.editor.base::*isearch-focuses*))
                                (binding (and focus
                                              (eikonal.focus:current-binding focus))))
                           (and binding
                                (typep (eikonal.focus:binding-cursor binding)
                                       'eikonal.focus:list-cursor))))))
               (check "历史搜索 port focus 在转录像格"
                      (wait-until
                       (lambda ()
                         (eq (getf *setup* :pane)
                             (eikonal.clim:port-keyboard-input-focus
                              (eikonal.clim:port *frame*)))))))
             (dolist (char (coerce "target" 'list))
               (push-key (intern (string-upcase (string char)) :keyword)
                         :character char)
               (sleep 0.03))
             (sleep 0.2)
             (check "历史搜索无匹配后 binding 仍在"
                    (not (null (gethash *frame*
                                        eikonal.editor.base::*isearch-focuses*))))
             (check "历史搜索 cursor 指向命中消息 1"
                    (wait-until
                     (lambda ()
                       (let* ((focus (gethash *frame*
                                              eikonal.editor.base::*isearch-focuses*))
                              (binding (and focus
                                            (eikonal.focus:current-binding focus))))
                         (and binding
                              (eql 1 (eikonal.focus:location-position
                                       (eikonal.focus:cursor-location
                                        (eikonal.focus:binding-cursor binding)))))))))
             (push-key :escape)
             (check "历史搜索 Esc 后 binding 关闭"
                    (wait-until
                     (lambda ()
                       (null (gethash *frame* eikonal.editor.base::*isearch-focuses*)))))))
       (check "历史搜索探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ ISEARCH-HISTORY-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ISEARCH-HISTORY-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ISEARCH-HISTORY-FOCUS-FAILED~%") (uiop:quit 1)))
