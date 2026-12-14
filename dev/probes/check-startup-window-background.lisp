;;; check-startup-window-background.lisp --- 启动第一帧露出来的底就得是主题底色。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-startup-window-background.lisp
;;;
;;; 用户 2026-12-14 报：「刚启动 eikonal 的时候，背景偏灰色，动两下就正常了」。
;;;
;;; 窗口自己那张 top-level sheet 是「窗格缝里、首帧还没画到的地方」露出来的颜色。它留在
;;; 构造时的 white-smoke，而主题正文底色是 white —— 启动看到一片灰，动两下（一次整帧
;;; 重画）被窗格盖掉才正常。判据：ADOPT-FRAME 之后（也就 APPLY-THEME-TO-FRAME 之后）
;;; top-level sheet 的底色必须等于主题 `default' 的底色，不能还是 white-smoke。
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
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-startup-background :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (top (eikonal.clim:frame-top-level-sheet frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (setf cl-user::*out*
              (list :theme-background (eikonal.theme:face-background-ink :default nil)
                    :window-background (and top (eikonal.clim:pane-background top))
                    :window-medium-background (and top (eikonal.clim:medium-background top))
                    :pane-background (and pane (eikonal.clim:pane-background pane)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "startup background probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-startup-background))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "启动底色探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((theme (getf *out* :theme-background))
              (window (getf *out* :window-background))
              (medium (getf *out* :window-medium-background))
              (pane (getf *out* :pane-background))
              (same (lambda (a b) (eikonal.editor.base::theme-color-equal-p a b))))
         (format t "~&@@@ 参考：主题底 ~a / 窗口底 ~a / 窗口 medium 底 ~a / 转录窗格底 ~a~%"
                 theme window medium pane)
         (check "窗口那张 sheet 的底色 = 主题正文底色（不是构造时的 white-smoke）"
                (and window theme (funcall same window theme))
                (format nil "window=~a theme=~a" window theme))
         (check "窗口 medium 底色 = 主题正文底色"
                (and medium theme (funcall same medium theme))
                (format nil "medium=~a theme=~a" medium theme))
          (check "转录窗格底色 = 主题正文底色"
                 (and pane theme (funcall same pane theme))
                 (format nil "pane=~a theme=~a" pane theme))
          ;; 布局容器（VRACK/HRACK/CLIPPING-SLOT）铺满整窗，它露出来的地方就是用户看到
          ;; 的「背景」。它们留在端口默认 white-smoke 时，启动第一帧没被窗格盖住的地方
          ;; 整片发灰，动两下（一次重画）才正常。
          (let ((offenders
                  (let ((bad '()))
                    (labels ((walk (pane)
                               (when pane
                                 (when (or (typep pane 'eikonal.clim:vrack-pane)
                                           (typep pane 'eikonal.clim:hrack-pane)
                                           (typep pane 'eikonal.clim:clipping-slot-pane)
                                           (typep pane 'eikonal.clim:scroller-pane)
                                           (typep pane 'eikonal.clim.extensions:viewport-pane))
                                   (dolist (bg (list (ignore-errors (eikonal.clim:pane-background pane))
                                                     (ignore-errors (eikonal.clim:medium-background pane))))
                                     (unless (and theme bg (funcall same bg theme))
                                       (push (list (class-name (class-of pane)) bg) bad))))
                                 (dolist (child (ignore-errors (eikonal.clim:sheet-children pane)))
                                   (walk child)))))
                      (walk (eikonal.clim:frame-top-level-sheet *frame*)))
                    (nreverse bad))))
            (check "布局容器（VRACK/HRACK/CLIPPING-SLOT）底色 = 主题正文底色"
                   (null offenders)
                   (format nil "残留 ~a" offenders)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 启动底色探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
