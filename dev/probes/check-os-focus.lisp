;;; check-os-focus.lisp --- FM1.3：OS/frame 焦点状态与 focus-gained 恢复。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-os-focus.lisp
;;;
;;; CLIM 的 SDL3 后端会发 focus-gained / focus-lost 的 window-manager-focus 事件，
;;; 这里验：
;;;   * frame-focus-state 可读可写（:active/:inactive/:hidden）；
;;;   * 收到 OS focus 事件后，port focus 从 top-level sheet 还给 activity pane，
;;;     不会 alt-tab 回来丢键。
;;;   * 失焦时文档光标实心灰块、选区切灰（:caret-inactive / selection-inactive），恢复回蓝。
;;; 失焦暂停 IME/blink、多 frame 只有 OS-active 收键仍未接。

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

(defun probe-same-ink-p (left right)
  (and left right
       (equalp (multiple-value-list (eikonal.clim:color-rgb left))
               (multiple-value-list (eikonal.clim:color-rgb right)))))

(define-internal-command (com-probe-os-focus :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (port (eikonal.clim:port frame)))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
               (target (focus-target-caret-pane
                        (eikonal.editor.surface:focus-target frame))))
          (setf cl-user::*result*
                (list :target target
                      :frame-class (class-of frame)
                      :sheet-is-top-level-pane
                      (typep sheet 'eikonal.clim.internals::top-level-sheet-pane)))
          ;; 模拟 CLIM 默认：焦点先落在 top-level sheet 上；frame 标成 inactive。
          (eikonal.focus:handle-frame-focus frame :inactive)
          (setf (eikonal.clim:port-keyboard-input-focus port) sheet)
          (setf (getf cl-user::*result* :state-before)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :accepts-before)
                (eikonal.focus:frame-accepts-key-p frame))
          ;; OS 把焦点还回来。
          (eikonal.clim:handle-event
           sheet
           (make-instance 'eikonal.clim.extensions:window-manager-focus-event :sheet sheet))
          (setf (getf cl-user::*result* :state-after)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :accepts-after)
                (eikonal.focus:frame-accepts-key-p frame))
          (setf (getf cl-user::*result* :port-after)
                (eikonal.clim:port-keyboard-input-focus port))
          ;; OS 失焦事件：标 :inactive，且不把 binding 搬走。
          (eikonal.clim:handle-event
           sheet
           (make-instance 'eikonal.clim.extensions:window-manager-focus-lost-event
                          :sheet sheet))
          (setf (getf cl-user::*result* :state-lost)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :caret-role-lost)
                (eikonal.editor.surface:document-surface-caret-role target))
          (setf (getf cl-user::*result* :selection-inactive-p)
                (probe-same-ink-p
                 (eikonal.editor.surface:document-surface-selection-ink target)
                 (eikonal.theme:face-ink :selection-inactive :background nil)))
          (setf (getf cl-user::*result* :ime-after-lost)
                (getf (eikonal.editor.platform:platform-ui-state
                       frame :records nil :trace 0)
                      :ime))
          (setf (getf cl-user::*result* :accepts-lost)
                (eikonal.focus:frame-accepts-key-p frame))
          ;; 再获得焦点：回到 :active + activity pane。
          (eikonal.clim:handle-event
           sheet
           (make-instance 'eikonal.clim.extensions:window-manager-focus-event
                          :sheet sheet))
          (setf (getf cl-user::*result* :state-regained)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :caret-role-regained)
                (eikonal.editor.surface:document-surface-caret-role target))
          (setf (getf cl-user::*result* :port-regained)
                (eikonal.clim:port-keyboard-input-focus port))
          (let ((ui (eikonal.editor.platform:platform-ui-state
                     frame :records nil :trace 0)))
            (setf (getf cl-user::*result* :ui-frame-focus)
                  (getf (getf ui :focus) :frame-focus)))
          ;; F4.4：焦点与可见性正交。hidden 只改 visibility，focus 仍是 :active，
          ;; 但 frame-accepts-key-p 必须拒绝；最小化事件再标 :inactive。
          (setf (eikonal.focus:frame-visibility frame) :hidden)
          (setf (getf cl-user::*result* :visibility-hidden)
                (eikonal.focus:frame-visibility frame))
          (setf (getf cl-user::*result* :state-hidden)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :accepts-hidden)
                (eikonal.focus:frame-accepts-key-p frame))
          ;; minimize / restore 事件走 visibility + focus。
          (eikonal.clim:handle-event
           sheet
           (make-instance
            'eikonal.clim.backend:window-manager-iconify-event :sheet sheet))
          (sleep 0.05)
          (setf (getf cl-user::*result* :state-iconified)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :visibility-iconified)
                (eikonal.focus:frame-visibility frame))
          (eikonal.clim:handle-event
           sheet
           (make-instance
            'eikonal.clim.backend:window-manager-deiconify-event :sheet sheet))
          (setf (getf cl-user::*result* :state-deiconified)
                (eikonal.focus:frame-focus-state frame))
          (setf (getf cl-user::*result* :visibility-deiconified)
                (eikonal.focus:frame-visibility frame))
          (eikonal.focus:handle-frame-focus frame :active)
          (setf (getf cl-user::*result* :done) t)))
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
              :name "os-focus probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
                   (wait-until (lambda () (eikonal.clim:frame-top-level-sheet *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-os-focus))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "OS 焦点探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "top-level sheet 是 top-level-sheet-pane"
                    (getf result :sheet-is-top-level-pane))
             (check "inactive 时 frame-focus-state 是 :inactive"
                    (eq :inactive (getf result :state-before)))
             (check "inactive 时 frame-accepts-key-p 为 NIL"
                    (not (getf result :accepts-before)))
             (check "OS focus-gained 后 frame-focus-state 是 :active"
                    (eq :active (getf result :state-after)))
             (check "OS focus-gained 后 frame-accepts-key-p 为 T"
                    (getf result :accepts-after))
             (check "OS focus-lost 后 frame-focus-state 是 :inactive"
                    (eq :inactive (getf result :state-lost)))
             (check "OS focus-lost 后文档光标是 :caret-inactive"
                    (eq :caret-inactive (getf result :caret-role-lost))
                    (format nil "role=~s" (getf result :caret-role-lost)))
             (check "OS focus-lost 后选区用 selection-inactive face"
                    (getf result :selection-inactive-p))
             (check "OS focus-lost 后 IME 锚点被清掉"
                    (null (getf result :ime-after-lost)))
             (check "OS focus-lost 后不收键"
                    (not (getf result :accepts-lost)))
             (check "OS focus 再获得后回到 :active"
                    (eq :active (getf result :state-regained)))
             (check "OS focus 再获得后文档光标回到 :caret"
                    (eq :caret (getf result :caret-role-regained))
                    (format nil "role=~s" (getf result :caret-role-regained)))
             (check "OS focus 再获得后 port focus 仍还给 activity pane"
                    (eq (getf result :target) (getf result :port-regained)))
             (check "editor state :focus 报 frame-focus :active"
                    (eq :active (getf result :ui-frame-focus))
                    (format nil "~s" (getf result :ui-frame-focus)))
             (check "OS focus-gained 后 port focus 还给 activity pane"
                    (eq (getf result :target) (getf result :port-after))
                    (format nil "target=~s port=~s"
                            (getf result :target)
                            (getf result :port-after)))
             (check "visibility :hidden 可读（focus 仍是 :active）"
                    (and (eq :hidden (getf result :visibility-hidden))
                         (eq :active (getf result :state-hidden)))
                    (format nil "vis=~s focus=~s"
                            (getf result :visibility-hidden)
                            (getf result :state-hidden)))
             (check "visibility :hidden 时不收键"
                    (not (getf result :accepts-hidden)))
             (check "最小化事件：visibility :minimized + focus :inactive"
                    (and (eq :minimized (getf result :visibility-iconified))
                         (eq :inactive (getf result :state-iconified)))
                    (format nil "vis=~s focus=~s"
                            (getf result :visibility-iconified)
                            (getf result :state-iconified)))
             (check "恢复窗口后 visibility :visible、focus 仍 :inactive"
                    (and (eq :visible (getf result :visibility-deiconified))
                         (eq :inactive (getf result :state-deiconified)))
                    (format nil "vis=~s focus=~s"
                            (getf result :visibility-deiconified)
                            (getf result :state-deiconified)))
             )))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ OS-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ OS-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ OS-FOCUS-FAILED~%") (uiop:quit 1)))
