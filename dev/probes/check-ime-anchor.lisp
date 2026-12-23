;;; check-ime-anchor.lisp --- 输入法候选窗锚点在组合串变化时保持稳定（2026-12-23）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ime-anchor.lisp
;;;
;;; 用户报「聊天输入框打字时候选框会颤抖」。同一个组合事件里
;;; `NOTE-TEXT-INPUT-POSITION` 被上报两次：一次是 CLIM decoration 层的
;;; `PROJECTION-CARET-REGION`（光标格 + 2px 余量），一次是 eikonal 自己用
;;; decoration region（含组合串宽度）再报一次；两个矩形交替送给 SDL，候选窗
;;; 就在两个位置之间抖。
;;;
;;; 这个探针捕获每次上报的矩形：组合同一次重画里的矩形必须一致，而且组合串从
;;; "n" 变长到 "nihao" 时，锚点不能跟着变宽。
;;;
;;; 手工探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
;; 输入窗格在没有 DEEPSEEK_API_KEY 时是停用的；这个探针只验 IME 锚点，用假 key。
(setf (uiop:getenv "DEEPSEEK_API_KEY") "ime-anchor-probe-key")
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
(defvar *ime-calls* nil)

(defmethod eikonal.clim:note-text-input-position :around
    ((port eikonal.clim.sdl3::sdl3.port) sheet x y width height)
  (push (list sheet x y width height) cl-user::*ime-calls*)
  (call-next-method))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-ime-anchor :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-input frame))
             (port (and pane (eikonal.clim:port pane)))
             (results '()))
        (unless (and pane port) (error "离屏 frame 没有聊天输入框/port"))
        (eikonal.editor.chat:chat-layout-intent frame :type)
        (sleep 0.1)
        (eikonal.editor.chat:chat-input-set-text
         (eikonal.editor.chat::frame-chat-input-buffer frame) "abc")
        (eikonal.editor.chat:chat-input-refresh-full frame)
        (sleep 0.1)
        (dolist (composition '("n" "ni" "nihao"))
          (setf cl-user::*ime-calls* nil)
          (eikonal.clim:note-text-editing port pane composition (length composition))
          (sleep 0.1)
          (let* ((calls (remove-if-not
                         (lambda (call) (eq (first call) pane))
                         cl-user::*ime-calls*))
                 (rects (mapcar #'rest calls))
                 (anchor (eikonal.editor.base:frame-ime-anchor frame)))
            (push (list composition
                        :rects rects
                        :frame (getf anchor :rect))
                  results)))
        (eikonal.clim:note-text-editing port pane "" 0)
        (sleep 0.1)
        (setf cl-user::*out* (nreverse results)))
    (error (condition)
      (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (eikonal.editor.base::load-configured-theme)
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "ime anchor probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-ime-anchor))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "IME 锚点探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let* ((by-name (lambda (name)
                         (cdr (find name *out* :key #'first :test #'string=))))
              (n (funcall by-name "n"))
              (ni (funcall by-name "ni"))
              (nihao (funcall by-name "nihao")))
         (dolist (pair (list (cons "n" n) (cons "ni" ni) (cons "nihao" nihao)))
           (let* ((name (car pair))
                  (entry (cdr pair))
                  (rects (getf entry :rects))
                  (frame (getf entry :frame)))
             (check (format nil "组合 ~a 的上报矩形一致" name)
                    (and rects
                         (every (lambda (rect) (equalp rect (first rects)))
                                rects))
                    (format nil "rects=~s" rects))
             (check (format nil "组合 ~a 的 frame 锚点与 port 一致" name)
                    (and frame rects
                         (equalp (mapcar #'round frame) (first rects)))
                    (format nil "frame=~s port=~s" frame rects))))
         (let ((rect0 (first (getf n :rects)))
               (rect1 (first (getf ni :rects)))
               (rect2 (first (getf nihao :rects))))
           (check "组合串变长时 IME 锚点不变宽"
                  (and rect0 rect1 rect2
                       (equalp rect0 rect1)
                       (equalp rect0 rect2))
                  (format nil "n=~s ni=~s nihao=~s" rect0 rect1 rect2)))
         (format t "~&@@@ 锚点状态 = ~s~%" *out*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ IME 锚点探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
