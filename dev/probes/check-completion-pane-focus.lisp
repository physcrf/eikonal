;;; check-completion-pane-focus.lisp --- FM1.6：真实补全浮层（picker）走 list cursor。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-completion-pane-focus.lisp
;;;
;;; 真 frame 里输入 "al"，用同步 list provider 开补全：会话 cursor/navigable、
;;; overlay 栈 :completion、非模态（port focus 不抢）、C-n/C-p step 与关闭。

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

(defun push-key (key-name &key character (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name key-name :key-character character)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-completion-setup :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (setf cl-user::*setup* (list :pane (focus-target-caret-pane
                                            (eikonal.editor.surface:focus-target frame))))
        t)
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-completion-run :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (port (eikonal.clim:port frame))
             (pane (focus-target-caret-pane
                    (eikonal.editor.surface:focus-target frame)))
             (buffer (buffer-of-pane pane))
             (point (edit:point buffer))
             (column (edit:cursor-column point))
             (spec (base:make-completion-spec
                    :start (base:make-completion-position 0 0)
                    :end (base:make-completion-position 0 column)
                    :collection '("alpha" "alpine" "beta")
                    :kind :probe))
             (before (eikonal.clim:port-keyboard-input-focus port))
             (session (completion-session-start frame buffer point spec "al")))
        (unless session
          (error "补全会话没有打开"))
        (let* ((index-0 (base:completion-session-index session))
               (cursor (eikonal.base::completion-session-cursor session))
               (rows (eikonal.focus:list-navigable-rows
                      (eikonal.focus:location-navigable
                       (eikonal.focus:cursor-location cursor))))
               (ui (eikonal.editor.platform:platform-ui-state frame :records nil :trace 0))
               (overlay (find :completion (getf (getf ui :overlays) :stack)
                              :key (lambda (entry) (getf entry :kind))))
               (port-during (eikonal.clim:port-keyboard-input-focus port)))
          (completion-session-step frame session 1)
          (let ((index-1 (base:completion-session-index session)))
            (completion-session-step frame session 1)
            (let ((index-2 (base:completion-session-index session)))
              (completion-session-step frame session -1)
              (let ((index-3 (base:completion-session-index session)))
                (completion-end-session frame)
                (setf cl-user::*setup*
                      (list :index-0 index-0 :index-1 index-1
                            :index-2 index-2 :index-3 index-3
                            :rows (length rows)
                            :cursor (eikonal.focus:cursor-id cursor)
                            :overlay overlay
                            :port-during port-during
                            :port-before before
                            :pane pane
                            :overlay-after (find
                                            :completion
                                            (getf (getf
                                                   (eikonal.editor.platform:platform-ui-state
                                                    frame :records nil :trace 0)
                                                   :overlays)
                                                  :stack)
                                            :key (lambda (entry) (getf entry :kind)))))))))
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
              :name "completion-pane probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-completion-setup))
       (wait-until (lambda () (or *setup* *error*)))
       (if *error*
           (check "补全前置设置没报错" nil (princ-to-string *error*))
           (progn
             (dolist (char '(#\a #\l))
               (push-key (intern (string-upcase (string char)) :keyword)
                         :character char)
               (sleep 0.05))
             (setf *setup* nil)
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-probe-completion-run))
             (wait-until (lambda () (or *setup* *error*)))
             (if *error*
                 (check "补全探针没报错" nil (princ-to-string *error*))
                 (let ((result *setup*))
                   (check "补全打开时 index 是 0（已插入首个候选）"
                          (= 0 (getf result :index-0))
                          (format nil "~s" (getf result :index-0)))
                   (check "会话 cursor 有 2 行候选"
                          (= 2 (getf result :rows)))
                   (check "补全 overlay 进栈"
                          (getf result :overlay))
                   (check "补全非模态：port focus 不变"
                          (eq (getf result :port-before)
                              (getf result :port-during)))
                   (check "C-n 第一次选 1"
                          (= 1 (getf result :index-1))
                          (format nil "~s" (getf result :index-1)))
                   (check "C-n 第二次 wrap 回 0"
                          (= 0 (getf result :index-2))
                          (format nil "~s" (getf result :index-2)))
                   (check "C-p 从 0 wrap 到 1"
                          (= 1 (getf result :index-3))
                          (format nil "~s" (getf result :index-3)))
                   (check "关闭补全后 overlay 栈里没有 :completion"
                          (null (getf result :overlay-after)))))))
       (check "补全探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ COMPLETION-PANE-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ COMPLETION-PANE-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMPLETION-PANE-FOCUS-FAILED~%") (uiop:quit 1)))
