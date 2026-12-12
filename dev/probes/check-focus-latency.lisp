;;; check-focus-latency.lisp --- FM1.6：真实离屏 frame 上的焦点操作延迟预算。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-latency.lisp
;;;
;;; 记录（不是门禁，但预算明显超了会失败）：
;;;   * 分窗点击换焦点；
;;;   * 问题框打开/关闭；
;;;   * 问题框内移动一行（局部重画）；
;;;   * M-x binding 打开/关闭。
;;; 用 sb-unix:clock-gettime 取 ns；p50/p95/max 都打印。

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
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun now-ns ()
  (multiple-value-bind (seconds nanoseconds)
      (sb-unix:clock-gettime sb-unix:clock-monotonic-raw)
    (+ (* seconds 1000000000) nanoseconds)))

(defun percentile (vector fraction)
  (let* ((sorted (sort (copy-seq vector) #'<))
         (index (min (1- (length sorted))
                     (floor (* fraction (length sorted))))))
    (aref sorted index)))

(defun report-timing (label vector)
  (let ((p50 (/ (percentile vector 0.50) 1000.0))
        (p95 (/ (percentile vector 0.95) 1000.0))
        (worst (/ (reduce #'max vector) 1000.0)))
    (format t "~&@@@ ~a: p50=~,2fµs p95=~,2fµs max=~,2fµs（n=~d）~%"
            label p50 p95 worst (length vector))
    (list :label label :p50 p50 :p95 p95 :max worst)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-focus-latency :command-table global-table) ()
  (setf cl-user::*result* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (port (eikonal.clim:port frame))
             (main (frame-main-surface-pane frame))
             (timings '()))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.focus:handle-frame-focus frame :active)
        ;; 1. 分窗点击换焦点（20 次开/关）。
        (let ((samples (make-array 20)))
          (dotimes (index 20)
            (declare (ignore index))
            (eikonal.editor.base::split-window-in-frame frame :horizontal main)
            (let* ((extra (second (eikonal.clim.esa.frame:windows frame)))
                   (start (cl-user::now-ns)))
              (eikonal.editor.surface::document-surface-click extra 20 20)
              (setf (aref samples index) (- (cl-user::now-ns) start)))
            (delete-window-in-frame frame))
          (push (cl-user::report-timing "分窗点击换焦点" samples) timings))
        ;; 2. 问题框打开/关闭（10 次）。
        (let ((open-samples (make-array 10))
              (close-samples (make-array 10)))
          (dotimes (index 10)
            (declare (ignore index))
            (let* ((request '(:questions #((:question "Latency?"
                                            :options #((:label "A") (:label "B"))))))
                   (pending (eikonal.editor.chat::%make-pending-question request nil))
                   (question (aref (getf request :questions) 0))
                   (start (cl-user::now-ns))
                   (state (eikonal.editor.chat::%open-question-overlay
                           frame pending question '("A" "B")))
                   (opened (cl-user::now-ns)))
              (setf (aref open-samples index) (- opened start))
              (let ((close-start (cl-user::now-ns)))
                (eikonal.editor.chat::%question-overlay-cancel state)
                (setf (aref close-samples index)
                      (- (cl-user::now-ns) close-start)))))
          (push (cl-user::report-timing "问题框打开" open-samples) timings)
          (push (cl-user::report-timing "问题框关闭" close-samples) timings))
        ;; 3. 问题框内移动一行（局部重画 40 次）。
        (let* ((request '(:questions #((:question "Move?"
                                        :options #((:label "A") (:label "B")
                                                   (:label "C"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question '("A" "B" "C")))
               (samples (make-array 40)))
          (dotimes (index 40)
            (let ((start (cl-user::now-ns)))
              (eikonal.editor.chat::%question-overlay-move
               state (if (evenp index) 1 -1))
              (setf (aref samples index) (- (cl-user::now-ns) start))))
          (eikonal.editor.chat::%question-overlay-cancel state)
          (push (cl-user::report-timing "问题框移动一行（局部重画）" samples) timings))
        ;; 4. M-x binding 打开/关闭（10 次）。
        (let ((open-samples (make-array 10))
              (close-samples (make-array 10))
              (pane (eikonal.clim:frame-standard-input frame))
              (session (eikonal.smex:smex-session-for-frame frame :create t)))
          (eikonal.smex:smex-session-reset session 'probe-table "M-x ")
          (setf (eikonal.smex:smex-session-candidates session)
                (list (eikonal.smex:make-smex-candidate "alpha" 'alpha)
                      (eikonal.smex:make-smex-candidate "beta" 'beta)))
          (dotimes (index 10)
            (declare (ignore index))
            (let* ((start (cl-user::now-ns))
                   (cursor (eikonal.smex::smex-session-cursor session)))
              (eikonal.smex::smex-focus-open frame pane cursor)
              (setf (aref open-samples index) (- (cl-user::now-ns) start)))
            (let ((start (cl-user::now-ns)))
              (eikonal.smex::smex-focus-close frame)
              (setf (aref close-samples index) (- (cl-user::now-ns) start))))
          (push (cl-user::report-timing "M-x binding 打开" open-samples) timings)
          (push (cl-user::report-timing "M-x binding 关闭" close-samples) timings))
        (setf cl-user::*result* (list :timings (nreverse timings) :done t)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "focus-latency probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-focus-latency))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "焦点延迟探针没报错" nil (princ-to-string *error*))
           (let ((timings (getf *result* :timings)))
             (check "六组延迟都有记录" (= 6 (length timings)))
             (dolist (entry timings)
               (check (format nil "~a p95 < 200ms" (getf entry :label))
                      (< (getf entry :p95) 200000.0)
                      (format nil "p95=~,2fµs" (getf entry :p95)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ FOCUS-LATENCY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-LATENCY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-LATENCY-FAILED~%") (uiop:quit 1)))
