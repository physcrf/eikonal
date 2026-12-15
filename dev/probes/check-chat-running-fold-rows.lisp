;;; check-chat-running-fold-rows.lisp --- 思考中过程项各自成折叠行，不并成一个总账
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-running-fold-rows.lisp
;;;
;;; 用户 2026-12-15：eikonal 思考的时候，折叠行不见了，只剩下思考框。
;;; UD3.5（526df1de / 64b93425）之后，跑着时最后一段过程内容也并成一个过程组，默认折着，
;;; 思考中就只剩一条总账 + 实时思考框。恢复 2026-10-13 的口径：跑着时不并串，每条过程
;;; 消息各成自己的折叠行；回合收尾才并成一条。UD3.5 的单条过程组块模型保留。
;;;
;;; 手动探针，不进 make test。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (finish-output))

(let ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "q")
  (eikonal.chat:chat-append-message session :assistant "think" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "call"
                                     :kind :tool-call :tool-name "bash")
  (eikonal.chat:chat-append-message session :assistant "ok"
                                     :kind :tool-result :tool-name "bash")
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (running-items (eikonal.chat:chat-transcript-items messages :running t))
         (idle-items (eikonal.chat:chat-transcript-items messages :running nil))
         (running-groups (remove-if-not #'consp running-items))
         (idle-groups (remove-if-not #'consp idle-items)))
    (check "跑着时过程项不并串：每项都是单条过程组"
           (and (= (length running-groups) 2)
                (every (lambda (group) (= (length group) 1)) running-groups))
           (format nil "groups=~s" (mapcar #'length running-groups)))
    (check "跑着时第一条过程消息（思考）单独成组"
           (let ((group (first running-groups)))
             (and group
                  (eq (eikonal.chat:chat-message-kind (first group))
                      :reasoning)))
           (format nil "~s" running-groups))
    (check "收尾（不跑着）时相邻过程项并成一条总账"
           (= (length idle-groups) 1)
           (format nil "groups=~s" (mapcar #'length idle-groups)))
    (check "RUNNING 时默认折/并串谓词对过程项回答 NIL"
           (let ((message (find :reasoning messages
                                :key #'eikonal.chat:chat-message-kind)))
             (and (not (eikonal.chat:chat-message-foldable-p message :running t))
                  t)))))

(format t "~&@@@ 思考中折叠行探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
