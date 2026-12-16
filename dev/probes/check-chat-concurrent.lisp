;;; check-chat-concurrent.lisp --- several conversations may run at once.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-chat-concurrent.lisp
;;;
;;; No model, no network: this checks the session registry and the shared
;;; source-checkpoint turn counter, not actual model turns.

(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-chat-concurrent/"
                                   (uiop:temporary-directory))))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defclass counting-backend (eikonal.chat:chat-backend)
  ((closed :initform nil :accessor counting-backend-closed))
  (:documentation "A backend whose close hook records sessions."))

(defmethod eikonal.chat:chat-backend-name ((backend counting-backend))
  "counting")

(defmethod eikonal.chat:chat-backend-close ((backend counting-backend) session)
  (push session (counting-backend-closed backend))
  nil)

(let* ((anchor (uiop:ensure-directory-pathname
                (merge-pathnames "workspace/" (uiop:getenv "EIKONAL_STATE_DIR"))))
       (backend (make-instance 'counting-backend))
       (first (eikonal.chat:make-chat-session
               :id "concurrent-first" :anchor anchor :backend backend)))
  (ensure-directories-exist anchor)
  (eikonal.chat:register-chat-session first)
  (setf (eikonal.chat:chat-session-state first) :running)

  ;; 1. Starting a new conversation while the current one is running must
  ;;    keep the old backend alive, so the old turn can finish in background.
  (let ((second (eikonal.chat:new-chat-session anchor)))
    (check "当前对话在跑时可以开新对话"
           (and second (not (eq second first))))
    (check "旧对话保持运行中"
           (eq (eikonal.chat:chat-session-state first) :running))
    (check "旧对话的后端没有被关闭"
           (null (counting-backend-closed backend)))
    (check "新对话复用了旧后端"
           (eq (eikonal.chat:chat-session-backend second) backend))
    (check "新对话成为当前会话"
           (eq (eikonal.chat:find-chat-session anchor) second))

    ;; 2. Switching away from a running current conversation is allowed.
    (setf (eikonal.chat:chat-session-state second) :running)
    (check "当前对话在跑时可以切走"
           (eq (eikonal.chat:switch-chat-session first) first))
    (check "切走后旧对话重新成为当前会话"
           (eq (eikonal.chat:find-chat-session anchor) first))

    ;; 3. Multiple conversations can all be in :running concurrently.
    (let ((sessions (list first second)))
      (dotimes (i 4)
        (setf (eikonal.chat:chat-session-state (first sessions)) :running)
        (let ((next (eikonal.chat:new-chat-session anchor)))
          (check (format nil "并发开第 ~d 条新对话" (+ i 3))
                 (and next (not (member next sessions))))
          (setf (eikonal.chat:chat-session-state next) :running)
          (push next sessions)))
      (check "并发运行中的对话数为 6"
             (= (count-if (lambda (session)
                            (eq (eikonal.chat:chat-session-state session) :running))
                          sessions)
                6)))))

;; A session that is compacting is also still using its backend; opening a new
;; conversation must not close that backend either.
(let* ((anchor (uiop:ensure-directory-pathname
                (merge-pathnames "workspace-compacting/"
                                 (uiop:getenv "EIKONAL_STATE_DIR"))))
       (backend (make-instance 'counting-backend))
       (old (eikonal.chat:make-chat-session
             :id "concurrent-compacting" :anchor anchor :backend backend)))
  (ensure-directories-exist anchor)
  (eikonal.chat:register-chat-session old)
  (setf (eikonal.chat:chat-session-compacting-p old) t)
  (let ((new (eikonal.chat:new-chat-session anchor)))
    (check "压缩中的当前对话可以开新对话"
           (and new (not (eq new old))))
    (check "压缩中的旧对话后端没有被关闭"
           (null (counting-backend-closed backend)))
    (check "新对话不会清掉旧对话的压缩状态"
           (eikonal.chat:chat-session-compacting-p old))))

;; 4. The shared source-checkpoint flag must stay armed until the last
;;    concurrent turn unwinds (otherwise one background finish would disarm
;;    recording for the others).
(eikonal.editor.platform:begin-source-checkpoint-turn)
(eikonal.editor.platform:begin-source-checkpoint-turn)
(check "两个回合活跃时记录仍 armed"
       eikonal.editor.platform:*source-checkpoint-armed-p*)
(eikonal.editor.platform:end-source-checkpoint-turn)
(check "结束一个回合后仍 armed"
       eikonal.editor.platform:*source-checkpoint-armed-p*)
(eikonal.editor.platform:end-source-checkpoint-turn)
(check "最后一个回合结束后 disarm"
       (not eikonal.editor.platform:*source-checkpoint-armed-p*))

(format t "~&@@@ 并发探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(ignore-errors
  (uiop:delete-directory-tree
   (uiop:ensure-directory-pathname (uiop:getenv "EIKONAL_STATE_DIR"))
   :validate t))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
