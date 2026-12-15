;;; check-chat-thinking-esc.lisp --- 思考中连按 Esc 只开/收编辑区，不收聊天列
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-thinking-esc.lisp
;;;
;;; 用户 2026-12-15：eikonal 思考时，连着按 Esc 的行为不太对。
;;; 焦点在编辑区时，旧路径第一下走 TOGGLE-CHAT 把聊天列整列收掉，第二下又放回来并把
;;; 焦点搬进对话区，第三下才变成开/收编辑区。思考中（输入卡片收着）Esc 应该始终只
;;; 开/收编辑区。
;;;
;;; 手动探针，不进 make test。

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

(define-internal-command (com-probe-thinking-esc :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (session (eikonal.editor.chat::frame-chat-session frame))
             (result '()))
        (unless session (error "离屏 frame 没有聊天会话"))
        (labels ((focus-kind ()
                   (eikonal.editor.surface:focus-target-kind
                    (eikonal.editor.surface:focus-target frame)))
                 (snap (label)
                   (list label
                         :focus (focus-kind)
                         :chat (and (frame-chat-visible-p frame) t)
                         :editor (and (frame-editor-visible-p frame) t)
                         :input-focusable
                         (eikonal.editor.chat:chat-layout-input-focusable-p frame)))
                 (press (index)
                   (let ((command (eikonal.editor.base::focus-escape frame)))
                     (list index
                           :command command
                           :focus (focus-kind)
                           :chat (and (frame-chat-visible-p frame) t)
                           :editor (and (frame-editor-visible-p frame) t)
                           :input-focusable
                           (eikonal.editor.chat:chat-layout-input-focusable-p frame)))))
          (unwind-protect
               (progn
                 (eikonal.editor.base::set-chat-visible frame t)
                 (setf (eikonal.chat:chat-session-state session) :running)
                 (eikonal.editor.chat:chat-composer-set-expanded frame nil)
                 (eikonal.editor.chat:chat-layout-intent frame :to-editor)
                 (sleep 0.2)
                 (push (snap :start) result)
                 (dotimes (index 5)
                   (push (press (1+ index)) result))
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
              :name "chat thinking esc probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-thinking-esc))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "思考中 Esc 探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let* ((start (find :start *out* :key #'first))
              (presses (remove-if-not (lambda (entry) (numberp (first entry)))
                                      *out*)))
         (check "起点：聊天列可见、编辑区可见、焦点在编辑区、输入收不了字"
                (and start
                     (getf (rest start) :chat)
                     (getf (rest start) :editor)
                     (eq (getf (rest start) :focus) :editor)
                     (not (getf (rest start) :input-focusable)))
                (format nil "~s" start))
         (check "五下 Esc 都只开/收编辑区"
                (and (= (length presses) 5)
                     (every (lambda (entry)
                              (eql (getf (rest entry) :command)
                                   'eikonal.editor.chat:com-chat-toggle-editor))
                            presses))
                (format nil "~s" (mapcar (lambda (entry) (getf (rest entry) :command))
                                         presses)))
         (check "五下 Esc 期间聊天列始终可见"
                (and (= (length presses) 5)
                     (every (lambda (entry) (getf (rest entry) :chat)) presses))
                (format nil "~s" (mapcar (lambda (entry) (getf (rest entry) :chat))
                                         presses)))
         (check "编辑区来回开/收（1 关、2 开、3 关、4 开、5 关）"
                (equal (mapcar (lambda (entry) (getf (rest entry) :editor)) presses)
                       '(nil t nil t nil))
                (format nil "~s" (mapcar (lambda (entry) (getf (rest entry) :editor))
                                         presses)))
         (format t "~&@@@ 状态 = ~s~%" *out*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 思考中 Esc 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
