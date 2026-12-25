;;; RD1.3 / RD8 公式键入/删除刷新耗时探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-rd1-formula.lisp
;;;
;;; 打开一段长文本，在光标处插一条公式，再连打 30 个字符、连删 15 个。
;;; RD8.0 起同时跑 display 与 inline 两个变体，并记录：
;;;   - layout 毫秒；
;;;   - 局部行带重画（band）次数与耗时；
;;;   - 整窗刷新（full refresh）次数；
;;;   - 回退整窗（fallback）次数；
;;;   - 虚拟 pending 的连打尾帧必须走行带，不得落回整窗。
;;; 判据沿用 RD1.3：公式键入/删除 refresh p95 ≤ 30ms；接受路径出现整窗 fallback、
;;; 或最后一个键根本没有落帧（读到旧指标）一律判红。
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

(defparameter *dir* (merge-pathnames "eikonal-rd8-formula/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-probe-document (name)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (format out "(preamble :version 1 :requires ())~%")
      (format out "(document~%")
      (dotimes (i 200)
        (format out "  (block :paragraph (list ~s))~%"
                (if (evenp i)
                    (format nil "~d The quick brown fox jumps over the lazy dog; formula typing probe."
                            (1+ i))
                    (format nil "~d 中文段落：公式键入时版面与重画都应保持在 30ms 以内。"
                            (1+ i)))))
      (format out ")~%"))
    path))

(defparameter *frame* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal rd8 formula probe"))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 25))))
       (funcall thunk)))
   :seconds 20))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))

(defun %counts ()
  (list eikonal.editor.surface:*document-surface-refresh-count*
        eikonal.editor.surface:*document-surface-band-repaint-count*
        eikonal.editor.surface:*document-surface-repaint-fallback-count*
        eikonal.editor.surface:*document-surface-refresh-defer-count*))

(defun %measure (thunk)
  "跑一次编辑，返回 (list layout-ms repaint-ms band-delta full-delta fallback-delta)。"
  (let* ((before (%counts))
         (eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
         (layout nil)
         (band nil) (full nil) (fallback nil))
    (funcall thunk)
    (setf layout eikonal.editor.surface:*document-surface-last-layout-ms*)
    (let ((after (%counts)))
      (setf band (- (second after) (second before))
            full (- (first after) (first before))
            fallback (- (third after) (third before)))
      (list layout
            (cond ((plusp band) eikonal.editor.surface:*document-surface-last-band-ms*)
                  ((plusp full) eikonal.editor.surface:*document-surface-last-refresh-ms*)
                  (t nil))
            band full fallback))))

(defun report-and-check (label style layout-ms repaint-ms band-count full-count fallback-count)
  (let ((l50 (median layout-ms)) (l95 (percentile layout-ms 0.95))
        (r50 (median repaint-ms)) (r95 (percentile repaint-ms 0.95)))
    (format t "~&@@@ ~a（~(~a~)）：layout p50 ~ams / p95 ~ams；repaint p50 ~ams / p95 ~ams；band ~d，full ~d，fallback ~d~%"
            label style l50 l95 r50 r95 band-count full-count fallback-count)
    (check (format nil "~a repaint p95 ≤ 30ms" label) (<= r95 30) r95)
    (check (format nil "~a 接受路径不出现整窗回退" label)
           (and (zerop full-count) (zerop fallback-count))
           (format nil "full=~d fallback=~d" full-count fallback-count))
    (check (format nil "~a 每键都落局部行带" label)
           (= band-count (length repaint-ms))
           (format nil "band=~d keys=~d" band-count (length repaint-ms)))))

(defun measure-run (label style insert-count delete-count)
  (let ((layout-ms '()) (repaint-ms '()) (bands 0) (fulls 0) (fallbacks 0))
    (dotimes (i insert-count)
      (let* ((result
               (on-frame
                (lambda ()
                  (%measure
                   (lambda ()
                     (eikonal.editor.surface:document-surface-try-inline-object-insert
                      (pane) #\x)))))))
        (push (first result) layout-ms)
        (push (second result) repaint-ms)
        (incf bands (third result))
        (incf fulls (fourth result))
        (incf fallbacks (fifth result))))
    (report-and-check (format nil "公式连打 ~d 字" insert-count) label
                      layout-ms repaint-ms bands fulls fallbacks)
    (let ((layout-ms '()) (repaint-ms '()) (bands 0) (fulls 0) (fallbacks 0))
      (dotimes (i delete-count)
        (let* ((result
                 (on-frame
                  (lambda ()
                    (%measure
                     (lambda ()
                       (eikonal.editor.surface:document-surface-try-inline-object-delete
                        (pane) :backward)))))))
          (push (first result) layout-ms)
          (push (second result) repaint-ms)
          (incf bands (third result))
          (incf fulls (fourth result))
          (incf fallbacks (fifth result))))
      (report-and-check (format nil "公式连删 ~d 字" delete-count) label
                        layout-ms repaint-ms bands fulls fallbacks))))

(defun check-pending-tail (label)
  "虚拟 pending：前 5 键只改模型，第 6（尾）键必须用屏幕版面做行带重画。"
  (let ((original (symbol-function
                   'eikonal.editor.surface:document-surface-input-pending-p))
        (force-pending t))
    (unwind-protect
         (progn
           (setf (symbol-function
                  'eikonal.editor.surface:document-surface-input-pending-p)
                 (lambda (pane)
                   (declare (ignore pane))
                   force-pending))
           (let ((before (%counts))
                 (layout-ms '()) (repaint-ms '()) (bands 0) (fulls 0) (deferred 0))
             (dotimes (i 6)
               (setf force-pending (< i 5))
               (let* ((pre (%counts))
                      (result
                        (on-frame
                         (lambda ()
                           (let ((eikonal.editor.surface:*document-surface-refresh-instrumentation* t))
                             (eikonal.editor.surface:document-surface-try-inline-object-insert
                              (pane) #\y))))))
                 (declare (ignore result))
                 (let ((post (%counts)))
                   (push eikonal.editor.surface:*document-surface-last-layout-ms* layout-ms)
                   (push eikonal.editor.surface:*document-surface-last-band-ms* repaint-ms)
                   (incf bands (- (second post) (second pre)))
                   (incf fulls (- (first post) (first pre)))
                   (incf deferred (- (fourth post) (fourth pre))))))
             (let ((after (%counts)))
               (format t "~&@@@ ~a：虚拟 pending 5 键 + 尾帧：band ~d，full ~d，deferred ~d，last band ~ams~%"
                       label bands fulls deferred eikonal.editor.surface:*document-surface-last-band-ms*)
               (check (format nil "~a 尾帧落局部行带" label)
                      (and (= bands 1) (= fulls 0) (plusp deferred))
                      (format nil "band=~d full=~d deferred=~d" bands fulls deferred))
               (check (format nil "~a 中间键全部合并" label)
                      (= (fourth after) (+ (fourth before) 5))
                      (format nil "deferred delta=~d" (- (fourth after) (fourth before)))))))
      (setf (symbol-function
             'eikonal.editor.surface:document-surface-input-pending-p)
            original))))

(defun run-variant (style path label)
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring path)))
  (sleep 0.4)
  (check (format nil "~a 打开了文档" label)
         (let* ((surface (pane))
                (session (eikonal.editor.api:document-surface-session surface))
                (document (and session
                               (eikonal.editor.api:session-document session))))
           (and document
                (> (length (eikonal.document:document-nodes document)) 100))))
  (let ((inserted
          (on-frame
           (lambda ()
             (let ((eikonal.clim:*application-frame* *frame*))
               (let* ((surface (pane))
                      (session (eikonal.editor.api:document-surface-session surface))
                      (formula (eikonal.math:insert-formula-at-caret
                                :session session :style style
                                :expression (eikonal.math:empty))))
                 (and formula t)))))))
    (check (format nil "~a 插入了公式" label) inserted))
  ;; 固定预热，不计入 p50/p95。
  (dotimes (i 5)
    (on-frame
     (lambda ()
       (eikonal.editor.surface:document-surface-try-inline-object-insert
        (pane) #\w))))
  (measure-run label style 30 15)
  (check-pending-tail (format nil "~a " label)))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (run-variant :display (write-probe-document "formula-display.eikon") "display")
       (run-variant :inline (write-probe-document "formula-inline.eikon") "inline"))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ RD1/RD8 formula 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD8-FORMULA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD8-FORMULA-FAILED~%") (uiop:quit 1)))
