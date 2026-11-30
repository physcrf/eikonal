;;; RD1.3 公式键入/删除刷新耗时探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-rd1-formula.lisp
;;;
;;; 打开一段长文本，在光标处插一条 display 公式，再连打 30 个字符、连删 15 个。
;;; 记录每次编辑引发的 layout 与整块刷新毫秒数，报告 p50/p95；判据沿用 RD1.3：
;;; 键入/删除 p95 ≤ 30ms。scene 默认开，所以这里同时验证 scene 绘制路径。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load #P"/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun percentile (values p)
  (let* ((sorted (sort (copy-list values) #'<))
         (index (min (1- (length sorted))
                     (max 0 (floor (* p (length sorted)))))))
    (nth index sorted)))

(defun median (values) (percentile values 0.5))

(defparameter *dir* (merge-pathnames "eikonal-rd1-formula/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(defparameter *path* (merge-pathnames "formula.eikon" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
  (format out "(eikonal.base:document~%")
  (dotimes (i 200)
    (format out "  (eikonal.base:make-block-page :paragraph (list ~s))~%"
            (if (evenp i)
                (format nil "~d The quick brown fox jumps over the lazy dog; formula typing probe."
                        (1+ i))
                (format nil "~d 中文段落：公式键入时版面与重画都应保持在 30ms 以内。"
                        (1+ i)))))
  (format out ")~%"))

(defparameter *frame* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal rd1 formula probe"))

(defun on-frame (thunk)
  (eikonal.editor.base::editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 25))))
       (funcall thunk)))
   :seconds 20))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))

(defun %measure (thunk)
  "跑一次编辑，返回 (list layout-ms refresh-ms)。"
  (let ((eikonal.editor.base::*document-surface-refresh-instrumentation* t))
    (funcall thunk)
    (list eikonal.editor.base::*document-surface-last-layout-ms*
          eikonal.editor.base::*document-surface-last-refresh-ms*)))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.5)
       (check "打开了 eikon 文档"
              (let* ((surface (pane))
                     (session (eikonal.editor.api:document-surface-session surface))
                     (document (and session
                                    (eikonal.editor.api:session-document session))))
                (and document
                     (> (length (eikonal.document:document-nodes document)) 100))))
       (let* ((inserted
                (on-frame
                 (lambda ()
                   (let ((eikonal.clim:*application-frame* *frame*))
                     (let* ((surface (pane))
                            (session (eikonal.editor.api:document-surface-session
                                      surface))
                            (formula (eikonal.math:insert-formula-at-caret
                                      :session session :expression
                                      (eikonal.math:empty))))
                       (and formula t)))))))
         (check "插入了 display 公式" inserted))
       (let ((layout-ms '())
             (refresh-ms '()))
         (dotimes (i 30)
           (let* ((surface (pane))
                  (result
                    (on-frame
                     (lambda ()
                       (%measure
                        (lambda ()
                          (eikonal.editor.base::
                           document-surface-try-inline-object-insert
                           (pane) #\x)))))))
             (push (first result) layout-ms)
             (push (second result) refresh-ms)))
         (let ((l50 (median layout-ms)) (l95 (percentile layout-ms 0.95))
               (r50 (median refresh-ms)) (r95 (percentile refresh-ms 0.95)))
           (format t "~&@@@ 公式连打 30 字：layout p50 ~ams / p95 ~ams；refresh p50 ~ams / p95 ~ams~%"
                   l50 l95 r50 r95)
           (check "公式键入 refresh p95 ≤ 30ms" (<= r95 30) r95)))
       (let ((layout-ms '())
             (refresh-ms '()))
         (dotimes (i 15)
           (let* ((result
                    (on-frame
                     (lambda ()
                       (%measure
                        (lambda ()
                          (eikonal.editor.base::
                           document-surface-try-inline-object-delete
                           (pane) :backward)))))))
             (push (first result) layout-ms)
             (push (second result) refresh-ms)))
         (let ((l50 (median layout-ms)) (l95 (percentile layout-ms 0.95))
               (r50 (median refresh-ms)) (r95 (percentile refresh-ms 0.95)))
           (format t "~&@@@ 公式连删 15 字：layout p50 ~ams / p95 ~ams；refresh p50 ~ams / p95 ~ams~%"
                   l50 l95 r50 r95)
           (check "公式删除 refresh p95 ≤ 30ms" (<= r95 30) r95))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ RD1 formula 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD1-FORMULA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD1-FORMULA-FAILED~%") (uiop:quit 1)))
