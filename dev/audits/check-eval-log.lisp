;;; 审计：RP1 A5 共享 eval log。
;;;
;;;   sbcl --non-interactive --load check-eval-log.lisp
;;;
;;; 把 EIKONAL_STATE_DIR 指到临时目录，验：开启后 ok/失败 form 都进日志、
;;; 关闭后不写、batch 记一条、socket 的 :eval-log 能读回 socket 自己的 eval。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(require :sb-posix)
(require :sb-bsd-sockets)

(defparameter *state-dir*
  (merge-pathnames "eikonal-eval-log-probe/" (uiop:temporary-directory)))
(defparameter *saved-state* nil)
(defparameter *saved-log* nil)
(defparameter *saved-max* nil)
(defparameter *socket-path* (merge-pathnames "log-probe.sock" *state-dir*))

(defun set-env (name value)
  (sb-posix:setenv name (or value "") 1))

(defun delete-log-files ()
  "Remove the current log and its rotated backup.

The audit reuses a fixed state directory; a `.1` left by an earlier run would
otherwise leak into the next run's entry counts."
  (dolist (path (list (eikonal.editor.base::eval-log-path)
                      (eikonal.editor.base::eval-log-backup-path)))
    (when (probe-file path) (ignore-errors (delete-file path)))))

(defun entries ()
  (eikonal.editor.base::eval-log-entries :limit 20))

(defun socket-request (request)
  "One request per connection, like the protocol."
  (let ((socket (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (sb-bsd-sockets:socket-connect socket (namestring *socket-path*))
    (let ((stream (sb-bsd-sockets:socket-make-stream
                   socket :input t :output t :buffering :full
                   :external-format :utf-8)))
      (unwind-protect
           (let ((*read-eval* nil))
             (write request :stream stream)
             (terpri stream)
             (force-output stream)
             (read stream nil :eof))
        (close stream)
        (sb-bsd-sockets:socket-close socket)))))

(unwind-protect
     (progn
       (setf *saved-state* (uiop:getenv "EIKONAL_STATE_DIR")
             *saved-log* (uiop:getenv "EIKONAL_EVAL_LOG")
             *saved-max* (uiop:getenv "EIKONAL_EVAL_LOG_MAX_BYTES"))
       (set-env "EIKONAL_STATE_DIR" (namestring *state-dir*))
       (set-env "EIKONAL_EVAL_LOG" "1")
       (ensure-directories-exist *state-dir*)
       (delete-log-files)
       (eikonal.editor.base:eval-string "(+ 1 2)")
       (let ((rows (entries)))
         (check "ok eval 进日志"
                (and (= 1 (length rows))
                     (eq :ok (getf (first rows) :status))
                     (eq :none (getf (first rows) :approval))
                     (search "(+ 1 2)" (getf (first rows) :form)))))
       (eikonal.editor.base:eval-string "(error \"log-boom\")")
       (let ((rows (entries)))
         (check "失败 eval 也进日志"
                (and (= 2 (length rows))
                     (eq :failed (getf (second rows) :status))
                     (search "log-boom" (getf (second rows) :condition)))))
       (eikonal.editor.base:eval-batch '((+ 1 2) (+ 3 4)))
       (check "batch 记一条"
              (let ((rows (entries)))
                (and (= 3 (length rows))
                     (eq :ok (getf (third rows) :status)))))
       (set-env "EIKONAL_EVAL_LOG" "0")
       (eikonal.editor.base:eval-string "(+ 9 9)")
       (check "关闭后不再写"
              (= 3 (length (entries))))
       (set-env "EIKONAL_EVAL_LOG" "1")
       (set-env "EIKONAL_EVAL_LOG_MAX_BYTES" "250")
       (dotimes (index 10)
         (eikonal.editor.base:eval-string (format nil "(+ ~d 1)" index)))
       (check "超过上限后轮转出 .1 备份"
              (probe-file (eikonal.editor.base::eval-log-backup-path)))
       (check "轮转后仍能读回最近的记录"
              (let ((rows (entries)))
                (and (plusp (length rows))
                     (some (lambda (row) (eq :ok (getf row :status))) rows))))
       (eikonal.editor.base::start-eval-socket :path *socket-path*)
       (check "socket 的 eval 成功"
              (eq :ok (getf (socket-request
                             '(:op :eval :form "(+ 5 6)" :profile "core"))
                            :status)))
       (let* ((row (socket-request '(:op :eval-log :limit 5)))
              (logged (getf row :entries)))
         (check "socket :eval-log 读回记录"
                (and (eq :ok (getf row :status))
                     (plusp (length logged))
                     (search "(+ 5 6)"
                             (getf (car (last logged)) :form)))))
       ;; LV1：会话授权下的 live eval 在日志里记 :session，而不是谎报 :ask。
       (let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
         (unwind-protect
              (progn
                (set-env "EIKONAL_AGENT_RUNTIME_WRITE" "1")
                (eikonal.editor.base::%platform-lisp-eval "(+ 40 2)" nil :approval :session)
                (let* ((row (eikonal.editor.base::platform-query
                             :eval-log '(:limit 1)))
                       (entry (first (getf row :entries))))
                  (check "会话授权的 live eval 记 :approval :session"
                         (and entry
                              (eq :session (getf entry :approval))
                              (search "(+ 40 2)" (getf entry :form))))))
           (set-env "EIKONAL_AGENT_RUNTIME_WRITE" (or old ""))))
       (check "平台 :eval-log 读回记录"
              (let ((row (eikonal.editor.base::platform-query
                          :eval-log '(:limit 5))))
                (and (getf row :path)
                     (plusp (length (getf row :entries))))))
       (eikonal.editor.base::stop-eval-socket))
  (eikonal.editor.base::stop-eval-socket)
  (delete-log-files)
  (when *saved-state* (set-env "EIKONAL_STATE_DIR" *saved-state*))
  (when *saved-log* (set-env "EIKONAL_EVAL_LOG" *saved-log*))
  (when *saved-max* (set-env "EIKONAL_EVAL_LOG_MAX_BYTES" *saved-max*)))

(unless (report-audit :label "eval log 检查")
  (uiop:quit 1))
(format t "~&@@@ EVAL-LOG-OK~%")
(finish-output)
(uiop:quit 0)
