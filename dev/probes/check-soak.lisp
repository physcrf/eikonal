;;; F4 soak：离屏 frame 里开 50 个缓冲区、连续插入/撤销/重做，看内存/fd/线程曲线。
;;;
;;;   EIKONAL_SOAK_SECONDS=180 sbcl --non-interactive --load dev/probes/check-soak.lisp
;;;   make soak            # 默认 120s；季度/发布前可用 1800–3600
;;;
;;; 判据（宽松）：线程不涨超过 4，打开 fd 不涨超过 16；RSS 曲线打印出来供人看。
;;; 不是门禁：短 soak 只抓「每轮必泄漏」，长期漂移仍要真跑 30–60 分钟。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defparameter *duration*
  (let ((value (uiop:getenv "EIKONAL_SOAK_SECONDS")))
    (or (and value (plusp (length value))
             (ignore-errors (parse-integer value)))
        120)))
(defparameter *dir* (merge-pathnames "eikonal-soak/" (uiop:temporary-directory)))
(defparameter *files*
  (let ((files '()))
    (when (uiop:directory-exists-p *dir*)
      (uiop:delete-directory-tree *dir* :validate t))
    (ensure-directories-exist *dir*)
    (dotimes (index 50 (nreverse files))
      (let ((path (merge-pathnames (format nil "soak-~2,'0d.txt" index) *dir*)))
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :external-format :utf-8)
          (write-string (format nil "buffer ~d" index) out))
        (push path files)))))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal soak"))

(defun surface-session ()
  (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
         (session (and surface (eikonal.editor.api:document-surface-session surface))))
    session))

(defun roundtrip (path)
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring path))
    (let ((session (surface-session)))
      (when session
        (eikonal.editor.api:session-edit
         session :insert-text
         :nodes (list (eikonal.document:make-text-run "x")))
        (eikonal.editor.api:session-undo session)
        (eikonal.editor.api:session-redo session)))))

(unwind-protect
     (progn
       (unless (and (wait-until (lambda () (and *frame*
                                                (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (ignore-errors
                                             (eikonal.clim:frame-panes *frame*)))))
         (error "离屏 frame 没起来"))
       (sleep 0.3)
       ;; 预热：把 50 个文件都打开一次。
       (dolist (path *files*)
         (let ((eikonal.clim:*application-frame* *frame*))
           (eikonal.editor.api:open-path (namestring path))))
       (sleep 0.3)
       ;; 采样间隔用默认 30s、上限升到 256：1800s 长跑 = 60 条，不会像 5s 那样
       ;; 在 128 条处截断曲线（第一版就踩了这个坑：30 分钟只剩前 10.5 分钟）。
       (let ((eikonal.editor.base::*resource-sample-interval-seconds* 30)
             (eikonal.editor.base::*resource-history-limit* 256)
             (threads-before (eikonal.editor.base::%resource-thread-count))
             (fds-before (eikonal.editor.base::%resource-fd-count))
             (start (get-internal-real-time)))
         (eikonal.editor.base::record-resource-sample :force t)
         (loop while (< (/ (- (get-internal-real-time) start)
                           internal-time-units-per-second)
                        *duration*)
               do (dolist (path *files*)
                    (roundtrip path)))
         (eikonal.editor.base::record-resource-sample :force t)
         (let* ((threads-after (eikonal.editor.base::%resource-thread-count))
                (fds-after (eikonal.editor.base::%resource-fd-count))
                (summary (eikonal.editor.base::resource-history-summary)))
           (format t "~&soak ~ds: threads ~a->~a, fds ~a->~a~%"
                   *duration* threads-before threads-after fds-before fds-after)
           (format t "~&soak history: ~s~%" summary)
           (format t "~&soak final: rss=~aMB fds=~a threads=~a~%"
                   (eikonal.editor.base::%resource-rss-mb)
                   fds-after threads-after)
           (assert (or (null threads-before) (null threads-after)
                       (<= (- threads-after threads-before) 4))
                   () "threads leaked: ~a -> ~a" threads-before threads-after)
           (assert (or (null fds-before) (null fds-after)
                       (<= (- fds-after fds-before) 16))
                   () "file descriptors leaked: ~a -> ~a" fds-before fds-after))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ SOAK-OK~%")
