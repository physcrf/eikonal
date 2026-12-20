;;; check-restart-continuation.lisp --- SE2.3: 重启后的续验信息。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-restart-continuation.lisp
;;;
;;; 模拟一次结构改动请求 → supervisor 消费（pending-restart.sexp 移到
;;; restart-request-*.sexp）→ 新 image 的 last-restart / self 快照 / 模式提示。
;;; 检查原因、操作、目标、session 与待验证项都还在，并验证旧式 last-restart.sexp
;;; 回退路径。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defvar *se23-state*
  (merge-pathnames (format nil "eikonal-se23-~d-~d/" (get-universal-time)
                           (random 1000000))
                   (uiop:temporary-directory)))
(defvar *se23-old-state* (uiop:getenv "EIKONAL_STATE_DIR"))
(ensure-directories-exist (merge-pathnames "dummy" *se23-state*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *se23-state*))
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
  (if *se23-old-state*
      (setf (uiop:getenv "EIKONAL_STATE_DIR") *se23-old-state*)
      (sb-posix:unsetenv "EIKONAL_STATE_DIR"))
  (ignore-errors (uiop:delete-directory-tree *se23-state* :validate t)))

(unwind-protect
     (progn
       (check "初始没有 last-restart"
              (null (eikonal.selfmod:selfmod-last-restart)))
       (eikonal.selfmod:selfmod-request-pending-restart
        "probe structural change"
        :operation :restart-required
        :target "dev/probes/check-util.lisp"
        :session-id "chat:probe"
        :pending-verification '("run check-util.lisp after restart"
                                "verify finish evidence"))
       (let ((pending (eikonal.selfmod:selfmod-pending-restart-state)))
         (check "pending 状态保留 session 与待验证项"
                (and (member "chat:probe" (getf pending :session-ids)
                             :test #'equal)
                     (member "run check-util.lisp after restart"
                             (getf pending :pending-verification)
                             :test #'equal)
                     (equal "dev/probes/check-util.lisp"
                            (first (getf pending :targets)))
                     t))
         (check "pending 摘要列出待验证项"
                (search "pending verification:" 
                        (eikonal.selfmod:selfmod-pending-restart-summary))))
       ;; Supervisor consumption: move pending-restart.sexp to the request file.
       (let* ((dir (eikonal.selfmod:selfmod-audit-directory))
              (pending (eikonal.selfmod:selfmod-pending-restart-file))
              (consumed (merge-pathnames "restart-request-20261220-000001.sexp"
                                         dir)))
         (rename-file pending consumed)
         (eikonal.selfmod:selfmod-clear-pending-restart)
         (let* ((last (eikonal.selfmod:selfmod-last-restart))
                (request (getf last :request))
                (summary (eikonal.selfmod:selfmod-last-restart-summary last))
                (snapshot (eikonal.selfmod:selfmod-self-snapshot))
                (prompt-text
                  (eikonal.chat.harness::%selfmod-live-snapshot-text)))
           (check "last-restart 保留原因/操作/目标/session/待验证项"
                  (and (member "probe structural change" (getf request :reasons)
                               :test #'equal)
                       (member :restart-required (getf request :operations)
                               :test #'equal)
                       (member "dev/probes/check-util.lisp" (getf request :targets)
                               :test #'equal)
                       (member "chat:probe" (getf request :session-ids)
                               :test #'equal)
                       (member "run check-util.lisp after restart"
                               (getf request :pending-verification)
                               :test #'equal)
                       t)
                  (format nil "~s" last))
           (check "last-restart 摘要含各字段与下一步"
                  (and (search "reasons:" summary)
                       (search "operations:" summary)
                       (search "targets:" summary)
                       (search "sessions:" summary)
                       (search "pending verification:" summary)
                       (search "next:" summary)
                       t))
           (check "self 快照与模式提示带续验信息"
                  (and (equal summary (getf snapshot :last-restart-summary))
                       (search "Last restart:" prompt-text)
                       (search "pending verification:" prompt-text)
                       t))
           ;; Old-style last-restart.sexp without a restart-request file still
           ;; reads as a restart notice.
           (delete-file consumed)
           (let ((writer
                   (merge-pathnames "last-restart.sexp" dir)))
             (with-open-file (out writer :direction :output
                                         :if-exists :supersede
                                         :external-format :utf-8)
               (let ((*print-readably* t))
                 (write '(:format 1 :at 1 :reasons ("legacy reason")
                          :session-ids ("chat:legacy")
                          :pending-verification ("legacy verification"))
                        :stream out)
                 (terpri out)))
             (let* ((last (eikonal.selfmod:selfmod-last-restart))
                    (request (getf last :request)))
               (check "last-restart.sexp 回退路径保留原因与待验证项"
                      (and (member "legacy reason" (getf request :reasons)
                                   :test #'equal)
                           (member "legacy verification"
                                   (getf request :pending-verification)
                                   :test #'equal)
                           t)))))))
  (cleanup))

(format t "~&@@@ 重启续验：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
