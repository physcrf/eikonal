;;; eval socket 的监听/连接生命周期（GB1：从 EVAL-SOCKET.LISP 拆出）。
(cl:in-package #:eikonal.editor.platform)

(defun send-eval-socket-response (stream response)
  "Write RESPONSE to STREAM; answer T, or NIL when the peer already went away.

A client can time out or be killed while a request is still being evaluated, so
its end of the socket is already closed when the answer is written; the write
then signals BROKEN-PIPE.  That is normal traffic on a development channel and
must stay local: an unhandled condition on this thread reaches RUN.LISP's
debugger hook, which quits the whole editor (2026-11-30 crash)."
  (handler-case
      (progn
        ;; The wire is Lisp data: print readably and let the client use a
        ;; real reader (it handles SBCL's #A base-string form).
        (let ((*print-circle* t) (*print-readably* t)
              (*print-escape* t) (*print-pretty* nil))
          (write response :stream stream)
          (terpri stream))
        (force-output stream)
        t)
    ((or sb-int:broken-pipe sb-bsd-sockets:socket-error) () nil)
    (error (condition)
      ;; Even an unexpected write failure is the connection's problem, not the
      ;; image's; report it and let the connection die.
      ; swallow-ok: eval socket 客户端错误日志/连接收尾；坏客户端不能带崩镜像
      (ignore-errors
        (format *error-output* "~&eikonal eval socket: response write failed: ~a~%"
                condition))
      nil)))

(defun serve-eval-socket-connection (connection)
  "Read one request, write one response, close."
  (let ((stream (sb-bsd-sockets:socket-make-stream
                 connection :input t :output t :buffering :full
                 :external-format :utf-8)))
    (unwind-protect
         ;; *PACKAGE* 只在校读请求时绑到 KEYWORD：请求里的符号都是关键字。
         ;; 这个绑定绝不能漏进求值，否则 "(+ 1 2)" 会被读成 (:+ 1 2)。
         (let ((request (let ((*read-eval* nil)
                              (*package* (find-package :keyword)))
                          (handler-case (read stream nil :eof)
                            (error () :eof)))))
           (when (eq request :eof)
             (return-from serve-eval-socket-connection nil))
           (let* ((body (cond
                          ((not (listp request))
                           (list :status :failed :error "request must be a plist"))
                          ((not (eval-socket-authorized-p request))
                           (list :status :failed :error "unauthorized"))
                          (t (handle-eval-socket-request request))))
                  (response (list* :version 1 body)))
             ;; The peer may be gone already; the answer is simply dropped.
             (send-eval-socket-response stream response)))
      (handler-case (close stream) (error () nil)))))

(defun accept-eval-socket-connections (server)
  "Accept connections until the server socket is closed.

Each connection gets its own thread: :cancel must be able to arrive while
another connection is still waiting on a child eval."
  (loop
    (let ((connection (handler-case (sb-bsd-sockets:socket-accept server)
                        (error () nil))))
      (unless connection
        (return))
      (bt:make-thread
       (lambda ()
         (unwind-protect
              ;; Last-resort boundary: a condition escaping an eval-socket client
              ;; thread invokes the debugger, and RUN.LISP's hook answers that by
              ;; quitting the image.  A bad client must never cost the editor.
              (handler-case (serve-eval-socket-connection connection)
                (error (condition)
                  ; swallow-ok: eval socket 客户端错误日志/连接收尾；坏客户端不能带崩镜像
                  (ignore-errors
                    (format *error-output*
                            "~&eikonal eval socket: client thread error: ~a~%"
                            condition))))
           (handler-case (sb-bsd-sockets:socket-close connection)
             (error () nil))))
       :name "eikonal eval socket client"))))

(defun start-eval-socket (&key path)
  "Start the local eval socket; answers its path, or NIL when already running."
  (when *eval-socket*
    (return-from start-eval-socket *eval-socket-path*))
  (let* ((path (or path (eval-socket-path)))
         (namestring (namestring path)))
    (ensure-directories-exist (uiop:pathname-directory-pathname path))
    (when (probe-file path)
      (handler-case (delete-file path) (error () nil)))
    (let ((server (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
      (sb-bsd-sockets:socket-bind server namestring)
      ;; Only the owner may connect; the directory is the user's state dir.
      (sb-posix:chmod namestring #o600)
      (sb-bsd-sockets:socket-listen server 8)
      (when (eval-socket-token-required-p)
        (setf *eval-socket-token* (%eval-socket-new-token))
        (let ((token-path (eval-socket-token-path)))
          (ensure-directories-exist (uiop:pathname-directory-pathname token-path))
          (with-open-file (out token-path :direction :output :if-exists :supersede
                                          :external-format :utf-8)
            (write-line *eval-socket-token* out))
          (sb-posix:chmod (namestring token-path) #o600)))
      (setf *eval-socket* server
            *eval-socket-path* path
            *eval-socket-thread* (bt:make-thread
                                  (lambda () (accept-eval-socket-connections server))
                                  :name "eikonal eval socket"))
      path)))

(defun stop-eval-socket ()
  "Close the listening socket and remove its file; NIL when not running."
  (when *eval-socket*
    ;; Linux 上只 CLOSE 不会唤醒别的线程里已经阻塞的 ACCEPT（fd 仍被那次
    ;; 系统调用引用），监听线程会一直等下去。先 SHUTDOWN：accept 立刻以
    ;; EINVAL 返回，循环退出，JOIN 才不用干等超时。
    (handler-case (sb-bsd-sockets:socket-shutdown *eval-socket* :direction :io)
      (error () nil))
    (handler-case (sb-bsd-sockets:socket-close *eval-socket*) (error () nil))
    (when *eval-socket-thread*
      ;; BT:WITH-TIMEOUT 抛的是 SB-EXT:TIMEOUT，不是 ERROR，要单独接。
      (handler-case (bt:with-timeout (5) (bt:join-thread *eval-socket-thread*))
        (error () nil)
        (sb-ext:timeout () nil)))
    (when *eval-socket-path*
      (handler-case (delete-file *eval-socket-path*) (error () nil)))
    (when *eval-socket-token*
      (handler-case (delete-file (eval-socket-token-path)) (error () nil)))
    (setf *eval-socket* nil *eval-socket-thread* nil *eval-socket-path* nil
          *eval-socket-token* nil)
    t))

(defun maybe-start-eval-socket ()
  "Start the socket only when EIKONAL_REPL_SOCKET asks for it."
  (when (eval-socket-enabled-p)
    (start-eval-socket)))
