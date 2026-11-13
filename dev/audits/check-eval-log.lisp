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
       (let ((log (eikonal.editor.base::eval-log-path)))
         (when (probe-file log) (delete-file log)))
       (eikonal.editor.base:eval-string "(+ 1 2)")
       (let ((rows (entries)))
         (check "ok eval 进日志"
                (and (= 1 (length rows))
                     (eq :ok (getf (first rows) :status))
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
       (check "平台 :eval-log 读回记录"
              (let ((row (eikonal.editor.base::platform-query
                          :eval-log '(:limit 5))))
                (and (getf row :path)
                     (plusp (length (getf row :entries))))))
       (eikonal.editor.base::stop-eval-socket))
  (eikonal.editor.base::stop-eval-socket)
  (let ((log (eikonal.editor.base::eval-log-path)))
    (when (probe-file log) (ignore-errors (delete-file log))))
  (when *saved-state* (set-env "EIKONAL_STATE_DIR" *saved-state*))
  (when *saved-log* (set-env "EIKONAL_EVAL_LOG" *saved-log*))
  (when *saved-max* (set-env "EIKONAL_EVAL_LOG_MAX_BYTES" *saved-max*)))

(unless (report-audit :label "eval log 检查")
  (uiop:quit 1))
(format t "~&@@@ EVAL-LOG-OK~%")
(finish-output)
(uiop:quit 0)
