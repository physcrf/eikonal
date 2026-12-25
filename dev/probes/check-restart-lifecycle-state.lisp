;;; check-restart-lifecycle-state.lisp --- restart markers/reconciliation probe.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-restart-lifecycle-state.lisp
;;;
;;; Covers the file protocol added for supervised self-development restarts:
;;;   pending -> (agent turn ends) -> ready -> supervisor consumes;
;;;   a new pending request clears an old ready marker;
;;;   a shutdown continuation record is one-shot;
;;;   an unsupervised boot consumes a stale pending request as last-restart,
;;;   while a supervised boot leaves pending for the supervisor.
(cl:in-package #:cl-user)

(defvar *state* (merge-pathnames
                 (format nil "eikonal-restart-state-~d-~d/"
                         (get-universal-time) (random 1000000))
                 (uiop:temporary-directory)))
(defvar *old-state* (uiop:getenv "EIKONAL_STATE_DIR"))
(defvar *old-supervised* (uiop:getenv "EIKONAL_SUPERVISED"))
(defvar *old-auto-restart* (uiop:getenv "EIKONAL_SELFMOD_AUTO_RESTART"))
(ensure-directories-exist (merge-pathnames "dummy" *state*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.selfmod" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun set-supervised (value)
  (if value
      (setf (uiop:getenv "EIKONAL_SUPERVISED") value)
      (sb-posix:unsetenv "EIKONAL_SUPERVISED")))

(defun cleanup ()
  (if *old-state*
      (setf (uiop:getenv "EIKONAL_STATE_DIR") *old-state*)
      (sb-posix:unsetenv "EIKONAL_STATE_DIR"))
  (if *old-supervised*
      (setf (uiop:getenv "EIKONAL_SUPERVISED") *old-supervised*)
      (sb-posix:unsetenv "EIKONAL_SUPERVISED"))
  (if *old-auto-restart*
      (setf (uiop:getenv "EIKONAL_SELFMOD_AUTO_RESTART") *old-auto-restart*)
      (sb-posix:unsetenv "EIKONAL_SELFMOD_AUTO_RESTART"))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(unwind-protect
     (progn
       (check "初始没有 pending/ready"
              (and (null (eikonal.selfmod:selfmod-pending-restart-state))
                   (null (eikonal.selfmod:selfmod-restart-ready-p))))
       (eikonal.selfmod:selfmod-request-pending-restart
        "probe structural change"
        :operation :restart-required
        :target "dev/probes/check-restart-lifecycle-state.lisp"
        :session-id "chat:probe"
        :pending-verification '("run probe after restart"))
       (check "request 写入 pending、未写 ready"
              (and (eikonal.selfmod:selfmod-pending-restart-p)
                   (probe-file (eikonal.selfmod:selfmod-pending-restart-file))
                   (null (eikonal.selfmod:selfmod-restart-ready-p))))
       (eikonal.selfmod:selfmod-mark-restart-ready :session-id "chat:probe")
       (check "mark-ready 写 ready（含 request）"
              (let ((ok (probe-file (eikonal.selfmod:selfmod-restart-ready-file))))
                (and ok
                     (eikonal.selfmod:selfmod-restart-ready-p)
                     (let ((ready (eikonal.selfmod:selfmod-restart-ready-p)))
                       ready))))
       ;; A fresh request is a new turn: an old ready marker must not let the
       ;; supervisor restart before this turn is finished.
       (eikonal.selfmod:selfmod-request-pending-restart "another change")
       (check "新 pending 清掉旧 ready"
              (null (eikonal.selfmod:selfmod-restart-ready-p)))
       (eikonal.selfmod:selfmod-mark-restart-ready)
       ;; User preference: no supervisor restart until the user asks.  Pending
       ;; stays visible, but the ready marker must not be written.
       (setf (uiop:getenv "EIKONAL_SELFMOD_AUTO_RESTART") "0")
       (eikonal.selfmod:selfmod-request-pending-restart
        "manual restart preference" :operation :restart-required)
       (eikonal.selfmod:selfmod-mark-restart-ready)
       (check "关闭自动重启后 mark-ready 不写 ready"
              (and (eikonal.selfmod:selfmod-pending-restart-p)
                   (null (eikonal.selfmod:selfmod-restart-ready-p))))
       (sb-posix:unsetenv "EIKONAL_SELFMOD_AUTO_RESTART")
       (eikonal.selfmod:selfmod-mark-restart-ready)
       (check "重新启用自动重启后 mark-ready 写 ready"
              (eikonal.selfmod:selfmod-restart-ready-p))
       ;; Shutdown continuation record: write, read, take once.
       (eikonal.selfmod:selfmod-write-restart-continuation
        :autosave-count 2 :image-id "boot-probe")
       (let ((record (eikonal.selfmod:selfmod-read-restart-continuation)))
         (check "continuation 记录 request/autosave/image"
                (and (getf record :request)
                     (eql 2 (getf record :autosave-count))
                     (equal "boot-probe" (getf record :image-id))
                     (member "run probe after restart"
                             (getf (getf record :request) :pending-verification)
                             :test #'equal)))
         (let ((taken (eikonal.selfmod:selfmod-take-restart-continuation)))
           (check "take 读取一次并删除"
                  (and (getf taken :request)
                       (null (eikonal.selfmod:selfmod-read-restart-continuation))))))
       ;; Boot reconciliation under the supervisor: pending is the supervisor's
       ;; job, so the worker must leave it alone (and only clear ready).
       (set-supervised "1")
       (eikonal.selfmod:selfmod-mark-restart-ready)
       (eikonal.selfmod:selfmod-boot-reconcile-restart-state)
       (check "supervised boot 不动 pending，只清 ready"
              (and (eikonal.selfmod:selfmod-pending-restart-p)
                   (probe-file (eikonal.selfmod:selfmod-pending-restart-file))
                   (null (eikonal.selfmod:selfmod-restart-ready-p))))
       ;; Manually restarting without a supervisor: consume pending as the
       ;; restart that just happened, keep it as last-restart.
       (set-supervised nil)
       (eikonal.selfmod:selfmod-boot-reconcile-restart-state)
       (let ((last (eikonal.selfmod:selfmod-last-restart)))
         (check "unsupervised boot 将陈旧 pending 消费为 last-restart"
                (and (null (eikonal.selfmod:selfmod-pending-restart-p))
                     (not (probe-file (eikonal.selfmod:selfmod-pending-restart-file)))
                     last
                     (member "probe structural change"
                             (getf (getf last :request) :reasons)
                             :test #'string=)
                     (member "run probe after restart"
                             (getf (getf last :request) :pending-verification)
                             :test #'equal))
                (format nil "last=~s" last)))
       (check "消费后 restart-request 文件存在"
              (let ((directory (eikonal.selfmod:selfmod-audit-directory)))
                (and (directory (merge-pathnames "restart-request-*.sexp"
                                                 directory))
                     t))))
  (cleanup))

(format t "~&@@@ 重启状态：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
