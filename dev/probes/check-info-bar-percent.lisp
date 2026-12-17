;;; check-info-bar-percent.lisp --- 编辑面板 info 栏在行号后面显示全文百分比（用户 2026-12-17）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-info-bar-percent.lisp
;;;
;;; 报告：「编辑面板的 info 栏 L31 后面应该显示百分比」。树文档（`.eikon` / `.md`）
;;; 的行号段以前只画 `L31`，现在应当画 `L31 19%` —— 光标视觉行 / 全文视觉总行数。
;;; 探针开一个四行的 `.eikon` 页，分别把光标放到第 1、2 行，看 info 栏算出来的
;;; 行号段就是 `L1 25%`、`L2 50%`。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir*
  (uiop:ensure-directory-pathname
   (merge-pathnames "eikonal-info-percent/" (uiop:temporary-directory))))
(defparameter *page* (merge-pathnames "four-lines.eikon" *dir*))

(defun write-fixture ()
  (ensure-directories-exist *page*)
  (with-open-file (out *page* :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string "(preamble :version 1 :requires ())
(document
\"one\"
:line
\"two\"
:line
\"three\"
:line
\"four\")
"
                  out)))

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal info percent probe"))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 20))))
       (funcall thunk)))
   :seconds 20))

(defun surface () (eikonal.editor.api:frame-main-surface-pane *frame*))

(defun cursor-segment-at-line (line)
  "把光标放到视觉行 LINE，返回 info 栏算出的光标段字符串。"
  (let ((result nil))
    (on-frame
     (lambda ()
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.surface:document-surface-goto-position
          (surface) (eikonal.document:make-document-position 0 0) :direction :up)
         (dotimes (i line)
           (eikonal.editor.surface:document-surface-move-caret (surface) :down))
         (setf result
               (fourth (multiple-value-list
                        (eikonal.editor.base::editor-status-segments *frame*)))))))
    result))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame* (surface))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (write-fixture)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *page*)))
       (check "打开了四行测试页"
              (wait-until
               (lambda ()
                 (let* ((pane (surface))
                        (session (and pane
                                      (eikonal.editor.api:document-surface-session pane)))
                        (document (and session
                                       (eikonal.editor.api:session-document session)))
                        (layout (and pane
                                     (eikonal.editor.surface:document-surface-layout pane))))
                   (and document
                        (= 7 (length (eikonal.document:document-nodes document)))
                        layout
                        (= 4 (length (eikonal.typesetting:layout-lines layout)))))))
              (namestring *page*))
       (on-frame (lambda ()
                   (let ((eikonal.clim:*application-frame* *frame*))
                     (eikonal.editor.surface:focus-frame-on *frame* :editor))))
       (let ((c1 (cursor-segment-at-line 0))
             (c2 (cursor-segment-at-line 1)))
         (check "第 1 行的 info 段是 L1 25%" (equal "L1 25%" c1)
                (format nil "~s" c1))
         (check "第 2 行的 info 段是 L2 50%" (equal "L2 50%" c2)
                (format nil "~s" c2))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ info 栏百分比探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ INFO-BAR-PERCENT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ INFO-BAR-PERCENT-FAILED~%") (uiop:quit 1)))
