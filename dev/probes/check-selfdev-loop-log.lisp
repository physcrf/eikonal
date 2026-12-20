;;; check-selfdev-loop-log.lisp --- SE2.5: 本地自开发回路记录。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-selfdev-loop-log.lisp
;;;
;;; 验证 repair-attempt / repair-verify 实际写入 loop-log，并且摘要能回答回滚率、
;;; 重启次数、live/cold 与常见失败形态；原始记录是本地可读 sexp，无网络。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defvar *se25-state*
  (merge-pathnames (format nil "eikonal-se25-~d-~d/" (get-universal-time)
                           (random 1000000))
                   (uiop:temporary-directory)))
(defvar *se25-old-state* (uiop:getenv "EIKONAL_STATE_DIR"))
(ensure-directories-exist (merge-pathnames "dummy" *se25-state*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *se25-state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.selfmod" :silent t)
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun cleanup ()
  (if *se25-old-state*
      (setf (uiop:getenv "EIKONAL_STATE_DIR") *se25-old-state*)
      (sb-posix:unsetenv "EIKONAL_STATE_DIR"))
  (ignore-errors (uiop:delete-directory-tree *se25-state* :validate t)))

(defvar *fake-replace-calls* 0)
(defun fake-platform-query (op args exec)
  (declare (ignore exec))
  (case op
    (:lisp-source-form
     (list :status :ok :index 0 :name "attempt-sample" :kind :defun
           :start 0 :end 28 :text "(defun attempt-sample () 1)"))
    (:read-file
     (list :source :disk :path "fake-sample.lisp"))
    (:lisp-source-replace-form
     (incf *fake-replace-calls*)
     (list :status :ok :dry-run nil :index 0 :name "attempt-sample"
           :revision-before 1 :revision-after (1+ *fake-replace-calls*)
           :old-text "(defun attempt-sample () 1)"
           :new-text (getf args :new-text)))
    (otherwise
     (error "unexpected fake platform op: ~s" op))))

(defun call-attempt (probe rollback)
  (let ((original (symbol-function 'eikonal.chat.harness::%platform-query)))
    (setf *fake-replace-calls* 0)
    (unwind-protect
         (progn
           (setf (symbol-function 'eikonal.chat.harness::%platform-query)
                 #'fake-platform-query)
           (eikonal.chat.harness::%repair-attempt-text
            (list "path" "fake-sample.lisp"
                  "name" "attempt-sample"
                  "revision" 1
                  "old" "1" "new" "2"
                  "probe" probe
                  "live" t
                  "rollback" rollback)
            nil))
      (setf (symbol-function 'eikonal.chat.harness::%platform-query) original))))

(defun attempt-sample () 1)

(unwind-protect
     (progn
       (check "初始 loop-log 为空"
              (null (eikonal.selfmod:selfmod-loop-log)))
       (call-attempt "check-live-probe-fail-smoke.lisp" t)
       (check "失败的 repair-attempt 写入 loop-log"
              (let ((event (first (eikonal.selfmod:selfmod-loop-log))))
                (and (eq :repair-attempt (getf event :kind))
                     (null (getf event :probe-pass))
                     (getf event :rolled-back)
                     t)))
       (let* ((pass-text (call-attempt "check-live-probe-smoke.lisp" t))
              (events (eikonal.selfmod:selfmod-loop-log)))
         (check "loop-log 有两条 repair-attempt"
                (= 2 (length events))
                (format nil "events=~d text=~s" (length events) pass-text))
         (check "记录包含 live/回滚/状态/耗时"
                (every (lambda (event)
                         (and (eq :repair-attempt (getf event :kind))
                              (getf event :live)
                              (getf event :rollback-status)
                              (getf event :elapsed-ms)
                              t))
                       events)))
       (let ((text (eikonal.chat.harness::%repair-verify-text
                    (list "probe" "check-util.lisp"
                          "parent_rev" "none"
                          "skip_tests" t)
                    nil)))
         (check "repair-verify PASS 写入 loop-log"
                (and (search "VERIFY: PASS" text)
                     (= 3 (length (eikonal.selfmod:selfmod-loop-log)))
                     (eq :repair-verify
                         (getf (car (last (eikonal.selfmod:selfmod-loop-log)))
                               :kind))
                     t))
         (check "verify 记录含头绿/父跳过/测试跳过/ok"
                (let ((event (car (last (eikonal.selfmod:selfmod-loop-log)))))
                  (and (getf event :head-pass)
                       (getf event :parent-skipped)
                       (getf event :tests-ok)
                       (getf event :ok)
                       t))))
       (let ((summary (eikonal.selfmod:selfmod-loop-summary)))
         (check "摘要能回答回滚率/live-cold/事件数"
                (and (= 3 (getf summary :events))
                     (= 2 (getf summary :repair-attempts))
                     (= 1 (getf summary :repair-verifies))
                     (= 1 (getf summary :rollbacks))
                     (= 1/2 (getf summary :rollback-rate))
                     (= 2 (getf summary :live-attempts))
                     (zerop (getf summary :cold-attempts))
                     (plusp (length (getf summary :by-rollback-status)))
                     ;; the first attempt failed and rolled back; the second passed
                     (plusp (getf summary :rollbacks))
                     t)))
       ;; A supervisor-consumed request is counted as a restart.
       (let ((dir (eikonal.selfmod:selfmod-audit-directory)))
         (ensure-directories-exist dir)
         (with-open-file (out (merge-pathnames "restart-request-20261220-000001.sexp"
                                               dir)
                              :direction :output :if-exists :supersede
                              :external-format :utf-8)
           (write '(:pending t :reasons ("probe")) :stream out))
         (check "摘要统计重启次数"
                (= 1 (getf (eikonal.selfmod:selfmod-loop-summary) :restarts))))
       (let ((text (eikonal.selfmod:selfmod-loop-summary-text)))
         (check "摘要文本可读"
                (and (search "SELF-DEV LOOP" text)
                     (search "rollback:" text)
                     (search "restarts observed:" text)
                     (search "raw log:" text)
                     t)))
       (check "self 快照带 loop 摘要"
              (search "SELF-DEV LOOP"
                      (getf (eikonal.selfmod:selfmod-self-snapshot) :loop-summary)))
       (check "原始 loop-log 是本地可读文件"
              (probe-file (eikonal.selfmod:selfmod-loop-log-file))))
  (cleanup))

(format t "~&@@@ 自开发回路记录：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
