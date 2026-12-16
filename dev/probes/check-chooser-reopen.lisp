;;; check-chooser-reopen.lisp --- GM2.2: 重复打开选择卡不能留下孤儿 pane。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-reopen.lisp
;;;
;;; 用户 2026-12-15：快速点两下身份标签后窗口像卡住。CHOOSER 每次打开都新建
;;; sheet，而 OPEN-OVERLAY 替换同 kind 的逻辑项时不摘旧 pane；第二张卡关掉后
;;; 第一张仍留在页面上挡住点击。这里验证新开选择卡会先取消并摘掉旧卡，同一层
;;; 永远只有一张。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chooser-reopen-~a/" (random 1000000)))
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
(defvar *first* nil)
(defvar *second* nil)
(defvar *first-calls* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))
(defun chooser-pane-count ()
  (labels ((walk (sheet)
             (+ (if (typep sheet 'eikonal.editor.base::chooser-pane) 1 0)
                (loop for child in (eikonal.clim:sheet-children sheet)
                      sum (walk child)))))
    (walk (eikonal.clim:sheet-parent
           (eikonal.clim:frame-standard-input *frame*)))))

(defparameter *items*
  (list (list :label "auto" :value nil)
        (list :label "Lisp master" :value :lisp-master)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chooser reopen probe"))
       (check "offline editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (call-on-frame
        (lambda ()
          (setf *first*
                (eikonal.editor.base::choose-from-list
                 *items* :eyebrow "身份" :title "选择对话身份"
                 :callback (lambda (value cancelled)
                             (declare (ignore value))
                             (push cancelled *first-calls*))))
          (setf *second*
                (eikonal.editor.base::choose-from-list
                 *items* :eyebrow "身份" :title "选择对话身份"
                 :callback (lambda (value cancelled)
                             (declare (ignore value cancelled)))))))
       (check "相同请求连点直接复用现有卡，不关闭重开"
              (and *first*
                   (eq *second* *first*)
                   (not (eikonal.editor.base::chooser-pane-done-p *first*))
                   (null *first-calls*)))
       (check "同一层只留一张选择卡" (= 1 (chooser-pane-count))
              (format nil "count=~d" (chooser-pane-count)))
       (call-on-frame
        (lambda ()
          (setf *second*
                (eikonal.editor.base::choose-from-list
                 *items* :eyebrow "身份" :title "换一个请求标题"
                 :callback (lambda (value cancelled)
                             (declare (ignore value cancelled)))))))
       (check "请求不同才取消旧卡并重开"
              (and *second*
                   (not (eq *second* *first*))
                   (eikonal.editor.base::chooser-pane-done-p *first*)
                   (eikonal.editor.base::chooser-pane-cancelled-p *first*)
                   (equal *first-calls* '(t))
                   (not (eikonal.editor.base::chooser-pane-done-p *second*))))
       (check "换卡后仍只有一张" (= 1 (chooser-pane-count))
              (format nil "count=~d" (chooser-pane-count)))
       (call-on-frame
        (lambda ()
          (eikonal.editor.base::chooser-pane-finish *second* :cancel t)))
       (check "关掉最后一张后页面干净" (= 0 (chooser-pane-count))
              (format nil "count=~d" (chooser-pane-count))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 选择卡重开探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
