;;; check-composer-decoration-recursion.lisp --- 2026-12-13: 装饰 pass 不能递归。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-composer-decoration-recursion.lisp
;;;
;;; 现场：输入「继续」回车后，CHAT-DRAW-COMPOSER-DECORATION →
;;; CHAT-COMPOSER-SYNC-TASK-BUTTONS（移动动作按钮）→ REPAINT-SHEET →
;;; CHAT-RESTROKE-COMPOSER-DECORATION → … 栈爆（SBCL fatal）。
;;;
;;; 用假的 task-bar 绘制把按钮区固定住，再调一次 RESTROKE；旧代码会一路
;;; 递归（计数器超过 20 就报错），修后只应画一轮。不依赖真实目标/后端。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil)
(defvar *draws* 0)
(defvar *result* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-composer-decoration-recursion
                          :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*result* nil cl-user::*draws* 0)
  (let* ((frame eikonal.clim:*application-frame*)
         (composer (eikonal.editor.chat::frame-chat-composer frame))
         (visible (symbol-function 'eikonal.editor.chat:chat-task-bar-visible-p))
         (draw (symbol-function 'eikonal.editor.chat:chat-task-bar-draw)))
    (unwind-protect
         (handler-case
             (progn
               (setf (symbol-function 'eikonal.editor.chat:chat-task-bar-visible-p)
                     (lambda (frame &key peek)
                       (declare (ignore frame peek))
                       t)
                     (symbol-function 'eikonal.editor.chat:chat-task-bar-draw)
                     (lambda (pane frame x1 y1 x2 y2 &key measure)
                       (declare (ignore pane frame x1 y1 x2 y2 measure))
                       (incf cl-user::*draws*)
                       (when (> cl-user::*draws* 20)
                         (error "decoration recursion"))
                       (list (list 10 10 34 34 :pause)
                             (list 40 10 64 34 :edit)
                             (list 70 10 94 34 :clear))))
               (eikonal.editor.chat::chat-restroke-composer-decoration composer)
               (setf cl-user::*result* cl-user::*draws*))
           (error (condition) (setf cl-user::*error* condition)))
      (setf (symbol-function 'eikonal.editor.chat:chat-task-bar-visible-p) visible
            (symbol-function 'eikonal.editor.chat:chat-task-bar-draw) draw))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "composer-decoration-recursion probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-composer-decoration-recursion))
       (wait-until (lambda () (or *result* *error*)) :seconds 10)
       (check "装饰 pass 不递归、不报错"
              (null *error*)
              (and *error* (format nil "~a" *error*)))
       (check "装饰只画一轮（不是 20+）"
              (and (numberp *result*) (<= *result* 2))
              (format nil "draws=~s" *result*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 装饰递归探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ COMPOSER-DECORATION-RECURSION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMPOSER-DECORATION-RECURSION-FAILED~%") (uiop:quit 1)))
