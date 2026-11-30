;;; 审计：eval socket 的客户端中途断线不能打死编辑器。
;;;
;;; 2026-11-30 的现场：客户端在求值期间超时/被杀，服务端写响应时拿到
;;; BROKEN-PIPE；这个条件从 `eikonal eval socket client` 线程漏到调试器，
;;; RUN.LISP 的 debugger hook 直接 `UIOP:QUIT 3`，整个窗口闪退。
;;;
;;; 这里验四件事：
;;;   * 对端已关的流上写响应只回答 NIL，不把条件抛给调用者；
;;;   * 请求已经躺在接收队列、对端已关闭时，SERVE-EVAL-SOCKET-CONNECTION
;;;     仍能正常返回（这条在旧代码里确定地抛 BROKEN-PIPE）；
;;;   * 健康连接上写响应仍然可读，修复没有把正常路径一起吞掉；
;;;   * start-eval-socket 下，一个 abrupt 客户端之后，监听线程还活着，
;;;     下一个客户端照样拿到 :PING 响应。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-eval-socket-disconnect.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *audit-directory*
  (merge-pathnames (format nil "eikonal-socket-audit-~d/" (sb-posix:getpid))
                   (uiop:default-temporary-directory)))

(defun audit-path (name)
  (merge-pathnames name *audit-directory*))

(defun make-listener (path)
  (let ((listener (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (sb-bsd-sockets:socket-bind listener (namestring path))
    (sb-bsd-sockets:socket-listen listener 4)
    listener))

(defun connect-client (path)
  (let ((client (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (sb-bsd-sockets:socket-connect client (namestring path))
    client))

(defun stream-for (connection)
  (sb-bsd-sockets:socket-make-stream
   connection :input t :output t :buffering :full :external-format :utf-8))

;; 连接一旦包成 stream，就只 CLOSE stream（fd 由它拥有）；再
;; SOCKET-CLOSE 同一个连接会把可能已被回收的 fd 关第二次。
(defun close-quietly (stream)
  (ignore-errors (close stream)))

(defun write-request (stream request)
  (let ((*print-circle* t) (*print-readably* t) (*print-escape* t)
        (*print-pretty* nil))
    (write request :stream stream)
    (terpri stream))
  (finish-output stream))

(defun ping-request ()
  (let ((token eikonal.editor.base::*eval-socket-token*))
    (if token
        (list :op :ping :token token)
        (list :op :ping))))

(defun ping-once (path &key (timeout 10))
  "Connect, send :PING, answer the response sexp; NIL when the client side fails."
  (let* ((client (connect-client path))
         (stream (stream-for client)))
    (unwind-protect
         (handler-case
             (bt:with-timeout (timeout)
               (write-request stream (ping-request))
               (read stream nil :eof))
           (error (condition)
             (format t "~&@@@ ping error: ~a~%" condition)
             nil))
      (close-quietly stream))))

(defun ping-ok-p (response)
  (and (listp response)
       (eq (getf response :status) :ok)
       (eq (getf response :pong) t)))

(handler-case
    (progn
      (ensure-directories-exist (audit-path "x"))

      ;;; ---------------------------------------------------------------------
      ;;; 1. 健康连接：写仍然成功，客户端读得到同一份响应
      ;;; ---------------------------------------------------------------------
      (let* ((path (audit-path "healthy.sock"))
             (listener (make-listener path))
             (client (connect-client path))
             (server (sb-bsd-sockets:socket-accept listener))
             (server-stream (stream-for server))
             (client-stream (stream-for client))
             (response '(:version 1 :status :ok :pong t))
             (written nil)
             (read-back :unread))
        (unwind-protect
             (progn
               (setf written (eikonal.editor.base::send-eval-socket-response
                              server-stream response))
               (setf read-back (read client-stream nil :eof))
               (check "健康连接上写响应回答 T" written)
               (check "客户端读到原样的响应" (equal read-back response)
                      (format nil "~s" read-back)))
          (close-quietly server-stream)
          (close-quietly client-stream)
          (ignore-errors (sb-bsd-sockets:socket-close listener))))

      ;;; ---------------------------------------------------------------------
      ;;; 2. 对端已关：写响应只回答 NIL
      ;;; ---------------------------------------------------------------------
      (let* ((path (audit-path "gone.sock"))
             (listener (make-listener path))
             (client (connect-client path))
             (client-stream (stream-for client))
             (server (sb-bsd-sockets:socket-accept listener))
             (server-stream (stream-for server))
             (result :unset))
        (unwind-protect
             (progn
               (close-quietly client-stream)
               (sleep 0.05)
               (setf result
                     (handler-case
                         (eikonal.editor.base::send-eval-socket-response
                          server-stream '(:version 1 :status :ok))
                       (error (condition)
                         (format t "~&@@@ 不应抛出：~a~%" condition)
                         :signaled)))
               (check "对端已关时写响应不抛条件、回答 NIL" (null result)
                      (format nil "~s" result)))
          (close-quietly server-stream)
          (ignore-errors (sb-bsd-sockets:socket-close listener))))

      ;;; ---------------------------------------------------------------------
      ;;; 3. 请求已入队、对端已关：SERVE 仍要正常返回
      ;;;    （旧代码在这里抛 BROKEN-PIPE，是这次闪退的最短复现）
      ;;; ---------------------------------------------------------------------
      (let* ((path (audit-path "serve.sock"))
             (listener (make-listener path))
             (client (connect-client path))
             (client-stream (stream-for client))
             (result :unset))
        (unwind-protect
             (progn
               (write-request client-stream (ping-request))
               (close-quietly client-stream)
               (sleep 0.05)
               ;; 客户端完全关闭之后再 ACCEPT：收到的请求还在队列里，
               ;; 读得出来，但回写时对端已经不在了。
               (let ((connection (sb-bsd-sockets:socket-accept listener)))
                 ;; 不要 SOCKET-CLOSE：SERVE 内部的 stream 关闭时已带走 fd。
                 (setf result
                       (handler-case
                           (eikonal.editor.base::serve-eval-socket-connection
                            connection)
                         (error (condition)
                           (format t "~&@@@ 不应抛出：~a~%" condition)
                           :signaled))))
               (check "对端已关的请求处理完不抛 BROKEN-PIPE" (null result)
                      (format nil "~s" result)))
          (ignore-errors (sb-bsd-sockets:socket-close listener))))

      ;;; ---------------------------------------------------------------------
      ;;; 4. 端到端：一个 abrupt 客户端之后，socket 还在服务
      ;;; ---------------------------------------------------------------------
      (let* ((path (audit-path "live.sock"))
             (started (eikonal.editor.base::start-eval-socket :path path)))
        (unwind-protect
             (progn
               (check "start-eval-socket 回答 socket 路径" (not (null started)))
               (let ((first (ping-once path)))
                 (check "启动后 :PING 回答 :ok" (ping-ok-p first)
                        (format nil "~s" first)))
               (let* ((client (connect-client path))
                      (stream (stream-for client)))
                 (unwind-protect
                      (progn
                        (write-request stream (ping-request))
                        ;; 请求写完立刻消失，不给服务端读/写的顺序任何保证。
                        (close-quietly stream))
                   (close-quietly stream)))
               (sleep 0.3)
               (check "abrupt 客户端之后监听线程还活着"
                      (let ((thread eikonal.editor.base::*eval-socket-thread*))
                        (and thread (bt:thread-alive-p thread))))
               (check "abrupt 客户端之后监听 socket 还在"
                      (not (null eikonal.editor.base::*eval-socket*)))
               (let ((second (ping-once path)))
                 (check "abrupt 客户端之后 :PING 仍然回答 :ok" (ping-ok-p second)
                        (format nil "~s" second))))
          (check "stop-eval-socket 正常收尾"
                 (eikonal.editor.base::stop-eval-socket)))))
  (error (condition)
    (check "审计自身没有未处理错误" nil (format nil "~a" condition))))

(ignore-errors (uiop:delete-directory-tree *audit-directory* :validate t))

(report-audit :label "eval socket 断线检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
