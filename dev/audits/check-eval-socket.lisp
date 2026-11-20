;;; 审计：RP1 A5 第一片——本地 eval socket 的协议与权限。
;;;
;;;   sbcl --non-interactive --load check-eval-socket.lisp
;;;
;;; 在临时目录起一个 socket，按外部客户端的姿势发请求：:ping / :image-status /
;;; :eval（child，core profile）/ 未知 op / 无 frame 的 :inspect；再验文件 0600
;;; 与 stop 后文件删除。
(cl:in-package #:cl-user)

(require :sb-bsd-sockets)
(require :sb-posix)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *socket-path*
  (merge-pathnames "eikonal-socket-probe.sock" (uiop:temporary-directory)))
(defparameter *state-dir*
  (merge-pathnames "eikonal-socket-probe-state/" (uiop:temporary-directory)))

;; Token 文件落在 EIKONAL_STATE_DIR；审计直接跑时也要可写。
(ensure-directories-exist *state-dir*)
(sb-posix:setenv "EIKONAL_STATE_DIR" (namestring *state-dir*) 1)

(defun socket-request (request)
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

(defun file-mode (path)
  (logand #o777 (sb-posix:stat-mode (sb-posix:stat (namestring path)))))

(unwind-protect
     (progn
       (eikonal.editor.base::start-eval-socket :path *socket-path*)
       (check "socket 文件存在" (probe-file *socket-path*))
       (check "socket 文件权限是 0600" (= #o600 (file-mode *socket-path*)))
       (check ":ping 有响应（带协议版本）"
              (let ((row (socket-request '(:op :ping))))
                (and (eq (getf row :status) :ok)
                     (eql 1 (getf row :version))
                     (getf row :pong))))
       (check ":image-status 返回 image plist"
              (let* ((row (socket-request '(:op :image-status)))
                     (image (getf row :image)))
                (and (eq (getf row :status) :ok)
                     (getf image :core)
                     (member :stale image))))
       (check ":eval 在 child 里跑并返回结构化结果"
              (let ((row (socket-request '(:op :eval :form "(+ 1 2)"
                                           :profile "core"))))
                (and (eq (getf row :status) :ok)
                     (equal "3" (getf row :printed)))))
       (check "未知 op 明确失败"
              (let ((row (socket-request '(:op :no-such-op))))
                (and (eq (getf row :status) :failed)
                     (search "unknown op" (getf row :error)))))
       (check "无 frame 时 :inspect 明确失败"
              (let ((row (socket-request '(:op :inspect :target :buffer))))
                (and (eq (getf row :status) :failed)
                     (stringp (getf row :error))
                     (plusp (length (getf row :error))))))
       ;; DL1：活窗口那几个 op 在没有 frame 时也必须明确失败，不能悄悄改到别处。
       (check "无 frame 时 :eval-frame 明确失败"
              (let ((row (socket-request '(:op :eval-frame :form "(+ 1 2)"))))
                (and (eq (getf row :status) :failed)
                     (search "no live frame" (getf row :error)))))
       (check "无 frame 时 :screenshot 明确失败"
              (let ((row (socket-request '(:op :screenshot))))
                (and (eq (getf row :status) :failed)
                     (search "no live frame" (getf row :error)))))
       (check "无 frame 时 :trace 明确失败"
              (let ((row (socket-request '(:op :trace :limit 5))))
                (and (eq (getf row :status) :failed)
                     (search "no live frame" (getf row :error)))))
       (let ((slow-result nil)
             (id "slow-eval"))
         (let ((client
                 (bt:make-thread
                  (lambda ()
                    (setf slow-result
                          (socket-request
                           (list :op :eval :id id :form "(sleep 5)"
                                 :profile "core" :timeout 30))))
                  :name "socket slow eval")))
           (let ((cancelled nil))
             (loop repeat 30
                   do (sleep 0.1)
                      (let ((row (socket-request (list :op :cancel :id id))))
                        (when (eq (getf row :status) :ok)
                          (setf cancelled row)
                          (return))))
             (check "cancel 命中在跑的 child"
                    (and cancelled (equal id (getf cancelled :cancelled)))))
           (bt:join-thread client)
           (check "被 cancel 的 eval 以失败返回"
                  (eq (getf slow-result :status) :failed))))
       (check "cancel 未知 id 明确失败"
              (let ((row (socket-request '(:op :cancel :id "nope"))))
                (eq (getf row :status) :failed)))
       (let ((saved (uiop:getenv "EIKONAL_REPL_LIVE"))
             (saved-write (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
         (unwind-protect
              (progn
                (sb-posix:setenv "EIKONAL_REPL_LIVE" "0" 1)
                (check "live 提升默认关"
                       (let ((row (socket-request '(:op :eval-live :form "(+ 1 2)"))))
                         (and (eq (getf row :status) :failed)
                              (search "disabled" (getf row :error)))))
                (sb-posix:setenv "EIKONAL_REPL_LIVE" "1" 1)
                ;; 2026-11-21：live 提升与镜像内写工具共用部署闸。
                (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" "0" 1)
                (check "live 提升要运行时写闸"
                       (let ((row (socket-request '(:op :eval-live :form "(+ 1 2)"))))
                         (and (eq (getf row :status) :failed)
                              (search "RUNTIME_WRITE" (getf row :error)))))
                (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" "1" 1)
                (check "live 提升执行 form"
                       (let ((row (socket-request '(:op :eval-live :form "(+ 1 2)"))))
                         (and (eq (getf row :status) :ok)
                              (equal "3" (getf row :printed)))))
                (check "live 提升失败带 condition"
                       (let ((row (socket-request '(:op :eval-live
                                                   :form "(error \"live-boom\")"))))
                         (and (eq (getf row :status) :failed)
                              (search "live-boom"
                                      (getf (getf row :condition) :message))))))
           (sb-posix:setenv "EIKONAL_REPL_LIVE" (or saved "") 1)
           (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" (or saved-write "") 1)))
       (check "EIKONAL_REPL_SOCKET 默认关"
              (let ((saved (uiop:getenv "EIKONAL_REPL_SOCKET")))
                (unwind-protect
                     (progn (sb-posix:setenv "EIKONAL_REPL_SOCKET" "0" 1)
                            (not (eikonal.editor.base::eval-socket-enabled-p)))
                  (sb-posix:setenv "EIKONAL_REPL_SOCKET" (or saved "") 1))))
       (check "EIKONAL_REPL_SOCKET=1 开"
              (let ((saved (uiop:getenv "EIKONAL_REPL_SOCKET")))
                (unwind-protect
                     (progn (sb-posix:setenv "EIKONAL_REPL_SOCKET" "1" 1)
                            (eikonal.editor.base::eval-socket-enabled-p))
                  (sb-posix:setenv "EIKONAL_REPL_SOCKET" (or saved "") 1)))))
  (eikonal.editor.base::stop-eval-socket))

(check "stop 之后 socket 文件被删掉" (not (probe-file *socket-path*)))

;;; ---------------------------------------------------------------------------
;;; 可选 token（EIKONAL_REPL_TOKEN=1）
;;; ---------------------------------------------------------------------------

(let ((saved (uiop:getenv "EIKONAL_REPL_TOKEN")))
  (unwind-protect
       (progn
         (sb-posix:setenv "EIKONAL_REPL_TOKEN" "1" 1)
         (eikonal.editor.base::start-eval-socket :path *socket-path*)
         (let* ((token-path (eikonal.editor.base::eval-socket-token-path))
                (token (and (probe-file token-path)
                            (string-trim '(#\Space #\Newline #\Return)
                                         (uiop:read-file-string token-path)))))
           (check "开启 token 时文件存在且 0600"
                  (and token (= #o600 (file-mode token-path))))
           (check "缺 token 的请求被拒"
                  (let ((row (socket-request '(:op :ping))))
                    (and (eq (getf row :status) :failed)
                         (search "unauthorized" (getf row :error)))))
           (check "错 token 的请求被拒"
                  (let ((row (socket-request '(:op :ping :token "wrong"))))
                    (and (eq (getf row :status) :failed)
                         (search "unauthorized" (getf row :error)))))
           (check "带对 token 的请求通过"
                  (let ((row (socket-request (list :op :ping :token token))))
                    (and (eq (getf row :status) :ok)
                         (eql 1 (getf row :version))))))
         (eikonal.editor.base::stop-eval-socket)
         (check "stop 删掉 token 文件"
                (not (probe-file (eikonal.editor.base::eval-socket-token-path)))))
    (eikonal.editor.base::stop-eval-socket)
    (sb-posix:setenv "EIKONAL_REPL_TOKEN" (or saved "") 1)))

(unless (report-audit :label "eval socket 检查")
  (uiop:quit 1))
(format t "~&@@@ EVAL-SOCKET-OK~%")
(finish-output)
(uiop:quit 0)
