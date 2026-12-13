;;; check-ungrafted-refresh.lisp --- 2026-12-13: 未 graft 的文档窗格不整块重画。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ungrafted-refresh.lisp
;;;
;;; 现场：2026-12-13 22:12 的 crash log —— 用户在聊天里让 agent 重启，聊天转录区
;;; 已经离开布局（未 graft），`REDISPLAY-FRAME-OVERLAYS` 的 `:FORCE-P T` 仍然把它
;;; 送进 `DOCUMENT-SURFACE-REFRESH` → `DOCUMENT-SURFACE-REDRAW` → `WINDOW-CLEAR`
;;; → `Sheet ... CHAT-TRANSCRIPT-SURFACE-PANE ... is not grafted`，回合线程死掉，
;;; 表现为「卡住」，重启后才接上。21:41 与 22:12 两次是同一个形状。
;;;
;;; 规则：**未 graft 的文档窗格一概不画**。刷新是唯一入口（焦点切换、overlay 的
;;; force redisplay、流式刷新最终都走它），所以在那里一次挡住；接回布局时 REDISPLAY
;;; 会整块重画，这里跳过不丢内容。
;;;
;;; 探针做法：起离屏 editor frame，拿到聊天转录窗格，把它的父级摘掉（等价于离开
;;; 布局），再调 refresh 与 overlay 重画；恢复父级后确认 graft 状态回来了。
;;;
;;; 旧代码上这里会红：refresh 抛 not grafted（overlay 那条也一样）。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/probe-state/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-ungrafted-refresh :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat:chat-surface-pane frame)))
        (unless pane
          (error "聊天转录窗格没建出来"))
        (let ((parent (eikonal.clim:sheet-parent pane)))
          (setf (getf cl-user::*result* :grafted-before)
                (and (eikonal.clim:sheet-grafted-p pane) t))
          (unwind-protect
               (progn
                 ;; 摘掉父级 = 这块窗格离开布局，和聊天列收起后的状态一样。
                 (setf (eikonal.clim:sheet-parent pane) nil)
                 (setf (getf cl-user::*result* :grafted-detached)
                       (and (eikonal.clim:sheet-grafted-p pane) t))
                 ;; 1) 所有重画路径最终都走 refresh。
                 (handler-case
                     (setf (getf cl-user::*result* :refresh-decision)
                           (eikonal.editor.surface:document-surface-refresh pane))
                   (error (condition)
                     (setf (getf cl-user::*result* :refresh-error)
                           (princ-to-string condition))))
                 ;; 2) 现场那条：overlay 的 :FORCE-P 重画。
                 (handler-case
                     (progn
                       (redisplay-frame-overlays frame)
                       (setf (getf cl-user::*result* :overlays-error) nil))
                   (error (condition)
                     (setf (getf cl-user::*result* :overlays-error)
                           (princ-to-string condition)))))
            (setf (eikonal.clim:sheet-parent pane) parent)
            (setf (getf cl-user::*result* :grafted-restored)
                  (and (eikonal.clim:sheet-grafted-p pane) t))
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
              :name "ungrafted-refresh probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
                   (wait-until (lambda () (eikonal.editor.chat:chat-surface-pane *frame*)))))
       (let ((result nil))
         (eikonal.clim:execute-frame-command
          *frame* '(eikonal.editor.base::com-probe-ungrafted-refresh))
         (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
         (setf result *result*)
         (if *error*
             (check "摘父级/重画没报错" nil (princ-to-string *error*))
             (progn
               (check "（前提）窗格原本是 grafted 的"
                      (getf result :grafted-before))
               (check "（前提）摘掉父级后确实未 graft"
                      (not (getf result :grafted-detached)))
               (check "未 graft 时 refresh 不报错"
                      (null (getf result :refresh-error))
                      (getf result :refresh-error))
               (check "未 graft 时 refresh 答 :PANE（无事可画）"
                      (eq :pane (getf result :refresh-decision))
                      (format nil "decision=~s" (getf result :refresh-decision)))
               (check "未 graft 时 overlay 的 :FORCE-P 重画不报错"
                      (null (getf result :overlays-error))
                      (getf result :overlays-error))
               (check "恢复父级后重新 grafted"
                      (getf result :grafted-restored))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ UNGRAFTED-REFRESH：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ UNGRAFTED-REFRESH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ UNGRAFTED-REFRESH-FAILED~%") (uiop:quit 1)))
