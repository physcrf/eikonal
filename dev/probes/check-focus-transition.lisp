;;; check-focus-transition.lisp --- FM1.6：真实离屏 frame 上的 focus transition。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-transition.lisp
;;;
;;; 把三个真实交互面串起来验 C3/C7/C12/C19/C21：
;;;   1. 分窗点击：editor-window / active caret / port focus 同源，关闭后回退；
;;;   2. 问题框：:question binding、唯一 active caret（底层隐藏）、overlay 栈；
;;;   3. M-x：:mx binding、port focus 在迷你缓冲、关闭恢复。
;;; 只验状态与 binding，不做像素 golden。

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
(define-internal-command (com-probe-focus-transitions :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (port (eikonal.clim:port frame))
             (main (frame-main-surface-pane frame)))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (setf cl-user::*result* (list))
        ;; --- 1. 分窗点击 -------------------------------------------------
        (progn
          (eikonal.editor.base::split-window-in-frame frame :horizontal main)
          (let* ((windows (eikonal.clim.esa.frame:windows frame))
                 (extra (second windows)))
            (eikonal.editor.surface::document-surface-click extra 20 20)
            (let* ((ui (eikonal.editor.platform:platform-ui-state
                        frame :records nil :trace 0))
                   (active (find-if (lambda (cursor) (getf cursor :active-p))
                                    (getf ui :cursors))))
              (setf (getf cl-user::*result* :split-editor)
                    (eq extra (editor-window frame)))
              (setf (getf cl-user::*result* :split-caret)
                    (and (caret-shown-p extra)
                         (not (caret-shown-p main))))
              (setf (getf cl-user::*result* :split-cursor-active)
                    (eq :editor (and active (getf active :pane))))
              (setf (getf cl-user::*result* :split-port)
                    (eq extra (eikonal.clim:port-keyboard-input-focus port))))
            ;; 关闭 active pane：焦点回到剩下的主窗格。
            (delete-window-in-frame frame)
            (setf (getf cl-user::*result* :split-after-close)
                  (and (eq main (editor-window frame))
                       (eq main (eikonal.clim:port-keyboard-input-focus port))
                       (caret-shown-p main)))
            (setf (getf cl-user::*result* :split-port-restored)
                  (eq main (eikonal.clim:port-keyboard-input-focus port)))
            ))
        ;; --- 2. 问题框 ---------------------------------------------------
        (let* ((request '(:questions #((:question "Transition?"
                                        :options #((:label "A") (:label "B"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question '("A" "B")))
               (focus (eikonal.editor.base::frame-question-focus frame))
               (binding (and focus (eikonal.focus:current-binding focus)))
               (ui (eikonal.editor.platform:platform-ui-state
                    frame :records nil :trace 0))
               (caret-pane (focus-target-caret-pane
                            (eikonal.editor.surface:focus-target frame))))
          (setf (getf cl-user::*result* :question-binding)
                (eq :question (and binding (eikonal.focus:binding-kind binding))))
          (setf (getf cl-user::*result* :question-overlay)
                (find :question (getf (getf ui :overlays) :stack)
                      :key (lambda (entry) (getf entry :kind))))
          (setf (getf cl-user::*result* :question-caret-hidden)
                (null (and caret-pane (caret-shown-p caret-pane))))
          (setf (getf cl-user::*result* :question-port)
                (eikonal.clim:port-keyboard-input-focus port))
          (setf (getf cl-user::*result* :question-pane)
                (eikonal.editor.chat::question-overlay-state-pane state))
          (eikonal.editor.chat::%question-overlay-cancel state)
          (setf (getf cl-user::*result* :question-closed)
                (and (null (eikonal.editor.base::frame-question-focus frame))
                     (null (find :question (getf (getf
                                                  (eikonal.editor.platform:platform-ui-state
                                                   frame :records nil :trace 0)
                                                  :overlays)
                                                :stack)
                                 :key (lambda (entry) (getf entry :kind))))))
          (setf (getf cl-user::*result* :question-caret-restored)
                (and caret-pane (caret-shown-p caret-pane))))
        ;; --- 3. M-x binding ----------------------------------------------
        (let* ((pane (eikonal.clim:frame-standard-input frame))
               (session (eikonal.smex:smex-session-for-frame frame :create t))
               (before (eikonal.clim:port-keyboard-input-focus port)))
          (eikonal.smex:smex-session-reset session 'probe-table "M-x ")
          (setf (eikonal.smex:smex-session-candidates session)
                (list (eikonal.smex:make-smex-candidate "alpha" 'alpha)
                      (eikonal.smex:make-smex-candidate "beta" 'beta)))
          (eikonal.smex::smex-focus-open frame pane
                                         (eikonal.smex::smex-session-cursor session))
          (let* ((focus (gethash frame eikonal.smex::*smex-focus-frames*))
                 (binding (and focus (eikonal.focus:current-binding focus))))
            (setf (getf cl-user::*result* :mx-binding)
                  (eq :mx (and binding (eikonal.focus:binding-kind binding))))
            (setf (getf cl-user::*result* :mx-port)
                  (eq pane (eikonal.clim:port-keyboard-input-focus port))))
          (eikonal.smex::smex-focus-close frame)
          (setf (getf cl-user::*result* :mx-closed)
                (and (null (gethash frame eikonal.smex::*smex-focus-frames*))
                     (eq before (eikonal.clim:port-keyboard-input-focus port)))))
        (setf (getf cl-user::*result* :done) t))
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
              :name "focus-transition probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-focus-transitions))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "focus transition 探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "分窗点击后 editor-window 是额外窗格"
                    (getf result :split-editor))
             (check "分窗后只有活动窗格画 caret"
                    (getf result :split-caret))
             (check "state :cursors 的 active 是 editor"
                    (getf result :split-cursor-active))
             (check "分窗后 port focus 跟着活动窗格"
                    (getf result :split-port))
             (check "关闭 active pane 后焦点/port/caret 回主窗格"
                    (getf result :split-after-close))
             (check "关闭 active pane 后 port focus 回主窗格"
                    (getf result :split-port-restored))
             (check "问题框 binding 是 :question"
                    (getf result :question-binding))
             (check "问题框在 overlay 栈里"
                    (getf result :question-overlay))
             (check "问题框打开时底层 caret 隐藏"
                    (getf result :question-caret-hidden))
             (check "问题框打开时 port focus 在转录像格"
                    (eq (getf result :question-pane)
                        (getf result :question-port)))
             (check "问题框关闭后 binding/overlay 都消失"
                    (getf result :question-closed))
             (check "问题框关闭后 caret 恢复"
                    (getf result :question-caret-restored))
             (check "M-x binding 是 :mx"
                    (getf result :mx-binding))
             (check "M-x 打开时 port focus 在迷你缓冲"
                    (getf result :mx-port))
             (check "M-x 关闭后 binding 摘掉且 port focus 恢复"
                    (getf result :mx-closed)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ FOCUS-TRANSITION：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-TRANSITION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-TRANSITION-FAILED~%") (uiop:quit 1)))
