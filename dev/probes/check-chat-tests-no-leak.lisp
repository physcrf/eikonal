;;; check-chat-tests-no-leak.lisp --- store 测试不能把临时会话漏到真实 state
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-tests-no-leak.lisp
;;;
;;; 用户 2026-12-15 发现 ~/.eikonal.d/chats 里有 workspace-<hash>/round-trip.sexp 和
;;; workspace.sexp。store 测试的 with-state-directory 只切 EIKONAL_STATE_DIR，没恢复
;;; 全局 *CHAT-SESSIONS*：测试里 chat-store-load-session-files 注册的 /tmp 锚点会话留在
;;; 登记表里，宏恢复 env 后下一次 chat-store-save 会把它写进用户真实的 state。
;;;
;;; 手动探针，不进 make test。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat/tests" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (finish-output))

(let* ((state (merge-pathnames
               (format nil "eikonal-test-state-~a-~a/"
                       (get-universal-time) (random 1000000))
               (uiop:temporary-directory)))
       (old (uiop:getenv "EIKONAL_STATE_DIR")))
  (ensure-directories-exist state)
  (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring state))
  (unwind-protect
       (progn
         (check "chat store 测试通过"
                (eikonal.chat.tests:run-chat-store-tests))
         (check "测试后登记表里没有临时锚点会话"
                (zerop (length (eikonal.chat:all-chat-sessions)))
                (format nil "sessions=~d"
                        (length (eikonal.chat:all-chat-sessions))))
         (eikonal.chat::chat-store-save)
         (let ((leaked (directory (merge-pathnames "chats/*/" state))))
           (check "测试后保存也不会往真实 state 写 workspace-*"
                  (null leaked)
                  (format nil "leaked=~s"
                          (mapcar #'file-namestring leaked)))))
    (if old
        (setf (uiop:getenv "EIKONAL_STATE_DIR") old)
        (sb-posix:unsetenv "EIKONAL_STATE_DIR"))
    (ignore-errors (uiop:delete-directory-tree state :validate t))))

(format t "~&@@@ 测试不泄漏 state 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
