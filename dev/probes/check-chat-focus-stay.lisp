;;; check-chat-focus-stay.lisp --- 发完字 / 回合结束都不自动搬焦点
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-focus-stay.lisp
;;;
;;; 用户 2026-12-17：每次在输入框输入之后，光标到对话区末尾。反过来，思考的时候光标
;;; 如果在对话区，思考结束之后光标回到输入框。
;;;
;;; 手工探针，不进 make test。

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
  (format t "~&@@@ ~a ~a~@[  ~a~]~%"
          (if ok "通过" "失败") name detail)
  (finish-output))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chat-focus-stay :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (session (eikonal.editor.chat::frame-chat-session frame))
             (result '()))
        (unless session (error "离屏 frame 没有聊天会话"))
        (labels ((focus-kind ()
                   (eikonal.editor.surface:focus-target-kind
                    (eikonal.editor.surface:focus-target frame)))
                 (expanded ()
                   (and (eikonal.editor.chat::frame-chat-composer-expanded-p frame) t))
                 (snap (label)
                   (list label :focus (focus-kind) :expanded (expanded))))
          (unwind-protect
               (progn
                 (setf (eikonal.chat:chat-session-state session) :running)
                 (eikonal.editor.chat:chat-composer-set-expanded frame nil)
                 ;; 1) 输入框收字的状态：打字 → 发出（收起）
                 (eikonal.editor.chat:chat-layout-intent frame :type)
                 (sleep 0.1)
                 (push (snap :typing) result)
                 (eikonal.editor.chat::chat-composer-collapse frame)
                 (sleep 0.1)
                 (push (snap :after-collapse) result)
                 ;; 2) 思考中光标挪到对话区 → 回合结束
                 (eikonal.editor.chat:chat-layout-intent frame :to-transcript)
                 (sleep 0.1)
                 (push (snap :reading) result)
                 (eikonal.editor.chat:chat-layout-intent frame :turn-end)
                 (sleep 0.1)
                 (push (snap :after-turn-end) result)
                 ;; 3) 光标在编辑区 → 回合结束仍留在编辑区
                 (eikonal.editor.chat:chat-layout-intent frame :to-editor)
                 (eikonal.editor.chat:chat-layout-intent frame :turn-end)
                 (sleep 0.1)
                 (push (snap :editor-turn-end) result)
                 (setf cl-user::*out* (nreverse result)))
            (setf (eikonal.chat:chat-session-state session) :idle)
            (eikonal.editor.chat:chat-composer-set-expanded frame t)
            (eikonal.editor.chat:chat-layout-intent frame :to-editor))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat focus stay probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-focus-stay))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "焦点停留探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let* ((typing (find :typing *out* :key #'first))
              (collapse (find :after-collapse *out* :key #'first))
              (reading (find :reading *out* :key #'first))
              (turn-end (find :after-turn-end *out* :key #'first))
              (editor-end (find :editor-turn-end *out* :key #'first)))
         (check "起点：焦点在输入框、卡片展开"
                (and typing
                     (eq (getf (rest typing) :focus) :input)
                     (getf (rest typing) :expanded))
                (format nil "~s" typing))
         (check "发出（卡片收起）后焦点仍留在输入框"
                (and collapse
                     (eq (getf (rest collapse) :focus) :input)
                     (not (getf (rest collapse) :expanded)))
                (format nil "~s" collapse))
         (check "思考中光标在对话区"
                (and reading (eq (getf (rest reading) :focus) :transcript))
                (format nil "~s" reading))
         (check "回合结束不把焦点拉回输入框：仍在对话区，卡片放回来"
                (and turn-end
                     (eq (getf (rest turn-end) :focus) :transcript)
                     (getf (rest turn-end) :expanded))
                (format nil "~s" turn-end))
         (check "回合结束不抢编辑区焦点"
                (and editor-end (eq (getf (rest editor-end) :focus) :editor))
                (format nil "~s" editor-end))
         (format t "~&@@@ 状态 = ~s~%" *out*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 焦点停留探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
