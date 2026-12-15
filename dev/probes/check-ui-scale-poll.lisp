;;; check-ui-scale-poll.lisp --- FM1.7.6：桌面缩放的轮询 + 防抖 refresh-ui-scale。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ui-scale-poll.lisp
;;;
;;; 不依赖真窗口：把 EIKONAL_DESKTOP_SCALE 当“桌面值”，验证
;;;   * 第一次轮询只记桌面缩放基线，不改设计比例 *UI-SCALE*（默认 0.7 不是桌面值）；
;;;   * 基线建立后，读到新值只记 pending，不改 *UI-SCALE*（防抖）；
;;;   * 连续第二次相同才按「新/旧」的比值刷新；
;;;   * 值不变时不再动作；
;;;   * 改成另一个值重新走一轮；
;;;   * desktop-scale-factor 每次都读显式环境变量（不受 2s 缓存影响）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defvar *saved-env* (uiop:getenv "EIKONAL_DESKTOP_SCALE"))
(defvar *saved-scale* nil)
(defvar *saved-baseline* nil)

(defun approx= (left right)
  (< (abs (- left right)) 0.0001))

(unwind-protect
     (progn
       (setf *saved-scale* eikonal.editor.base::*ui-scale*)
       (setf *saved-baseline* eikonal.editor.base::*scale-poll-baseline*)
       (setf (uiop:getenv "EIKONAL_DESKTOP_SCALE") "1.0")
       (setf eikonal.editor.base::*scale-poll-pending* nil
             eikonal.editor.base::*scale-poll-baseline* nil
             eikonal.editor.base::*ui-scale* 0.7)
       (check "第一次轮询只记桌面缩放基线"
              (and (null (eikonal.editor.base:maybe-refresh-ui-scale))
                   (approx= 0.7 eikonal.editor.base::*ui-scale*)
                   (approx= 1.0 eikonal.editor.base::*scale-poll-baseline*))
              (format nil "ui=~s baseline=~s"
                      eikonal.editor.base::*ui-scale*
                      eikonal.editor.base::*scale-poll-baseline*))
       (setf (uiop:getenv "EIKONAL_DESKTOP_SCALE") "1.5")
       (check "显式环境变量每次即时读到"
              (approx= 1.5 (eikonal.editor.base::desktop-scale-factor))
              (format nil "~s" (eikonal.editor.base::desktop-scale-factor)))
       (check "轮询常量：5s / 连续 2 次"
              (and (= 5 eikonal.editor.base::+scale-poll-seconds+)
                   (= 2 eikonal.editor.base::+scale-poll-stable-count+)))
       (let ((first (eikonal.editor.base:maybe-refresh-ui-scale)))
         (check "第一次读到新值不动 UI scale（防抖）"
                (and (null first)
                     (approx= 0.7 eikonal.editor.base::*ui-scale*))
                (format nil "result=~s ui=~s" first eikonal.editor.base::*ui-scale*))
         (check "pending 记了一次"
                (and eikonal.editor.base::*scale-poll-pending*
                     (approx= 1.5 (car eikonal.editor.base::*scale-poll-pending*))
                     (= 1 (cdr eikonal.editor.base::*scale-poll-pending*)))))
       (let ((second (eikonal.editor.base:maybe-refresh-ui-scale)))
         (check "连续第二次相同值才按比值应用"
                (and second (approx= 1.05 second)
                     (approx= 1.05 eikonal.editor.base::*ui-scale*))
                (format nil "result=~s ui=~s" second eikonal.editor.base::*ui-scale*))
         (check "应用后 pending 清空、基线更新"
                (and (null eikonal.editor.base::*scale-poll-pending*)
                     (approx= 1.5 eikonal.editor.base::*scale-poll-baseline*))))
       (check "值稳定时不再动作"
              (and (null (eikonal.editor.base:maybe-refresh-ui-scale))
                   (approx= 1.05 eikonal.editor.base::*ui-scale*)))
       (setf (uiop:getenv "EIKONAL_DESKTOP_SCALE") "2.0")
       (check "换值后重新走防抖（第一次不动）"
              (and (null (eikonal.editor.base:maybe-refresh-ui-scale))
                   (approx= 1.05 eikonal.editor.base::*ui-scale*)))
       (check "换值后第二次应用"
              (and (approx= 1.4 (eikonal.editor.base:maybe-refresh-ui-scale))
                   (approx= 1.4 eikonal.editor.base::*ui-scale*))))
  ;; UIOP 的 getenv setter 只收字符串；空串在 %ENVIRONMENT-REAL 里等于未设。
  (setf (uiop:getenv "EIKONAL_DESKTOP_SCALE") (or *saved-env* ""))
  (when *saved-scale*
    (setf eikonal.editor.base::*ui-scale* *saved-scale*))
  (setf eikonal.editor.base::*scale-poll-baseline* *saved-baseline*)
  (setf eikonal.editor.base::*scale-poll-pending* nil))

(format t "~&@@@ UI-SCALE-POLL：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ UI-SCALE-POLL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ UI-SCALE-POLL-FAILED~%") (uiop:quit 1)))
