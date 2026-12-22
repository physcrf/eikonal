;;; check-task-bar-ghost.lisp --- 待办任务条刷新后不能留旧字（2026-12-21）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-task-bar-ghost.lisp
;;;
;;; 用户 2026-12-21 截图：底部输入卡片里的「待办」条叠着两条待办正文（旧字 + 新字），
;;; 顶栏的待办计数已经是新值。两个独立的问题叠在一起：
;;;
;;;   1. 任务条内容变了，`REFRESH-CHAT-TASK-BAR` 走 `CHAT-COMPOSER-REPAINT`，后者对
;;;      `OVERLAY-PANE` 调 `REDISPLAY-FRAME-PANE` —— 没有显示函数的窗格默认什么都不做，
;;;      所以那一拍根本没重画；新内容要等某次别的局部重画才顺带落笔。
;;;   2. 装饰 pass 为了补圆角故意不按脏区裁剪，任务条又直接用 `DRAW-TEXT*` 写像素；
;;;      局部重画时只清了脏区，却把整条任务条重画一遍，脏区外的旧字就留在原地，和
;;;      新字叠成重影。
;;;
;;; 探针在同一 frame 回调里直接比对镜像像素：刷新后卡片必须变成新内容；换内容后只重画
;;; 卡片左端一小条，结果必须与整张重画一模一样（不留旧字）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-taskbar-ghost-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
(defvar *out* *standard-output*)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push name *failed*))
  (format *out* "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output *out*)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun snapshot (frame)
  (eikonal.editor.platform::%copy-frame-mirror frame))

(defun sheet-rect (sheet)
  "窗格在整幅镜像里的 (x y w h)。"
  (multiple-value-bind (tx ty)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) 0 0)
    (list (round tx) (round ty)
          (round (eikonal.clim:bounding-rectangle-width sheet))
          (round (eikonal.clim:bounding-rectangle-height sheet)))))

(defun rect-diff-count (a b rect)
  "两张镜像在 RECT (x y w h) 内不同的像素数。"
  (destructuring-bind (x y w h) rect
    (let* ((pa (getf a :pixels))
           (pb (getf b :pixels))
           (width (getf a :width))
           (height (getf a :height))
           (x1 (max 0 x))
           (y1 (max 0 y))
           (x2 (min width (+ x w)))
           (y2 (min height (+ y h))))
      (loop for py from y1 below y2
            sum (loop for px from x1 below x2
                      count (not (eql (aref pa py px) (aref pb py px))))))))

(defun task-bar-status (content)
  "假的待办状态：两条待办、一条 in-progress；计数保持不变，只有正文不同。"
  (list :todos (list (list :content content :status :in-progress)
                     (list :content "另一条" :status :pending))
        :plan nil
        :goal nil))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-task-bar-ghost :command-table global-table) ()
  (setf cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (composer (eikonal.editor.chat::frame-chat-composer frame))
             (session (eikonal.editor.chat::frame-chat-session frame))
             (old-text "确认32面板底部待排序的图例（左数+示意图）")
             (new-text "编辑待排序的图例（左数+示意图）")
             (rect nil))
        (unless (and composer session)
          (error "没有 composer / chat session"))
        (labels
            ((set-status (content)
               (setf (eikonal.editor.chat::frame-chat-status-cache frame)
                     (list :time (get-internal-real-time)
                           :session session
                           :status (cl-user::task-bar-status content))))
             (paint-full ()
               (eikonal.clim:repaint-sheet composer
                                           (eikonal.clim:sheet-region composer))
               (sleep 0.02))
             (snap ()
               (eikonal.clim:repaint-sheet composer
                                           (eikonal.clim:sheet-region composer))
               (sleep 0.02)
               (cl-user::snapshot frame))
             (partial-paint ()
               (eikonal.clim:repaint-sheet
                composer
                (eikonal.clim:make-rectangle*
                 0 0 40 (eikonal.clim:bounding-rectangle-height composer)))
               (sleep 0.02)
               (cl-user::snapshot frame)))
          ;; 收起卡片 → 任务条占住一行。
          (set-status old-text)
          (eikonal.editor.chat::chat-composer-set-expanded frame nil)
          (sleep 0.05)
          (setf rect (cl-user::sheet-rect composer))
          (let ((shown (eikonal.editor.chat::chat-task-bar-visible-p frame :peek t))
                (shown-model (eikonal.editor.chat::chat-task-bar-model frame :peek t)))
            (cl-user::check "任务条占位、卡片没有展开"
                            (and shown
                                 (null (eikonal.editor.chat::frame-chat-composer-expanded-p frame)))
                            (format nil "visible=~s expanded=~s model=~s"
                                    shown
                                    (eikonal.editor.chat::frame-chat-composer-expanded-p frame)
                                    shown-model)))
          ;; 1. 内容变化后 REFRESH-CHAT-TASK-BAR 本身就要把新内容画上去。
          (set-status old-text)
          (setf (eikonal.editor.chat::frame-chat-task-bar-signature frame) nil)
          (paint-full)
          (let* ((before (snap)))
            (set-status new-text)
            (eikonal.editor.chat:refresh-chat-task-bar frame)
            (sleep 0.02)
            (let* ((refreshed (snap))
                   (expected (snap)))
              (cl-user::check "刷新任务条确实重画了卡片（内容与旧内容不同）"
                              (plusp (cl-user::rect-diff-count before refreshed rect))
                              (format nil "diff=~d"
                                      (cl-user::rect-diff-count before refreshed rect)))
              (cl-user::check "刷新后与整张重画一致"
                              (zerop (cl-user::rect-diff-count refreshed expected rect))
                              (format nil "diff=~d"
                                      (cl-user::rect-diff-count refreshed expected rect)))))
          ;; 2. 旧内容在屏、新内容只做一次局部重画：不能留下旧字。
          (set-status old-text)
          (setf (eikonal.editor.chat::frame-chat-task-bar-signature frame) nil)
          (paint-full)
          (set-status new-text)
          (let* ((partial (partial-paint))
                 (expected (snap)))
            (cl-user::check "局部重画不留旧字（与整张重画一致）"
                            (zerop (cl-user::rect-diff-count partial expected rect))
                            (format nil "diff=~d"
                                    (cl-user::rect-diff-count partial expected rect)))))
        (setf cl-user::*result* :ok))
    (error (condition)
      (setf cl-user::*result* (list :error (format nil "~a" condition))))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal task bar ghost probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (check "聊天列与会话已经就位"
              (wait-until (lambda ()
                            (and (eikonal.editor.chat::frame-chat-composer *frame*)
                                 (eikonal.editor.chat::frame-chat-session *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-task-bar-ghost))
       (wait-until (lambda () *result*) :seconds 10)
       (check "探针命令没有报错" (eq *result* :ok) (format nil "~s" *result*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(when *failed*
  (format *out* "~&@@@ 失败的检查：~{~a~^ | ~}~%" (reverse *failed*)))
(format *out* "~&@@@ TASK-BAR-GHOST：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output *out*)
(if (zerop *failures*)
    (progn (format *out* "~&@@@ TASK-BAR-GHOST-OK~%") (uiop:quit 0))
    (progn (format *out* "~&@@@ TASK-BAR-GHOST-FAILED~%") (uiop:quit 1)))
