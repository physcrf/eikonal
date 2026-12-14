;;; check-chat-caret-stream-sync.lisp --- 对话区光标：流式刷新不许把它拽回消息开头。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-caret-stream-sync.lisp
;;;
;;; 用户 2026-12-14 报：「输入框输入内容之后，光标在对话区会突然弹到最上面」。
;;;
;;; 机制：转录 document 是**原地改**的（SYNC-DOCUMENT-NODES 先把变过的那条消息的节点删掉、
;;; 再按新正文补回来）。删的那一下是一次真事务，DOCUMENT-TRANSACTION-COMMIT 的 after 方法
;;; 顺手把挂在这个 document 上的 session 光标夹到「临时末尾」——流式正文永远在末尾，于是每片
;;; 分片都把转录区光标拽回那条消息的开头（= 对话最上面）。
;;;
;;; 这里用离屏真窗口复现同一条路：一组历史消息 + 一条正在生长的助手回答，光标跟到底，然后把
;;; 回答正文加长再刷新。判据两条：
;;;   * 流式刷新后光标**不许倒退**（旧代码退到那条消息的第一个节点）；
;;;   * 光标仍然在文档末尾（跟底时它该继续贴着最新一条）。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-caret-index (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (and caret (eikonal.document:document-position-index caret))))

(defun probe-end-index (pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session))))
    (and document (eikonal.document:document-position-index
                   (eikonal.document:document-end-position document)))))

(defun probe-grow-last-answer (session pane)
  "把最后一条助手回答的正文加长一大截，再走**真投影**；返回 (:before :after :end :nodes)。

  第二步不能用 REFRESH-CHAT-TRANSCRIPT :FOLLOW：流式限流会把这一帧吞掉（按耗时自适应），
  探针就测不到 PROJ 这一步。CHAT-TRANSCRIPT-SURFACE-DOCUMENT 就是流式分片走的那条投影。"
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (answer (car (last messages))))
    (eikonal.editor.chat:refresh-chat-transcript (eikonal.clim:pane-frame pane) :force-follow t)
    (sleep 0.2)
    (let ((before (probe-caret-index pane))
          (before-nodes (probe-end-index pane)))
      (setf (slot-value answer 'eikonal.chat::text)
            (format nil "~a ~a"
                    (eikonal.chat:chat-message-text answer)
                    (make-string 600 :initial-element #\x)))
      (eikonal.editor.chat::chat-transcript-surface-document
       (eikonal.clim:pane-frame pane))
      (sleep 0.3)
      (list :before before :after (probe-caret-index pane)
            :nodes-before before-nodes :nodes-after (probe-end-index pane)))))

(defun probe-append-while-following (session pane)
  "跟底时文档在光标下面长出来：光标也必须贴到新末尾，否则视图贴底、光标留在上面。

  与上面那条是两半：投影不许把光标往回夹（夹取），跟底时也不许让它在原地掉队（贴末尾）。"
  (eikonal.editor.chat:refresh-chat-transcript (eikonal.clim:pane-frame pane) :force-follow t)
  (sleep 0.2)
  (let ((before (probe-caret-index pane))
        (before-end (probe-end-index pane)))
    (eikonal.chat:chat-append-message session :assistant "probe extra chunk after following")
    (eikonal.editor.chat::chat-transcript-surface-document (eikonal.clim:pane-frame pane))
    (sleep 0.3)
    (list :before before :after (probe-caret-index pane)
          :nodes-before before-end :nodes-after (probe-end-index pane))))

(define-internal-command (com-probe-chat-caret-stream :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (session (eikonal.editor.chat::frame-chat-session frame)))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        ;; 历史：几条消息撑开文档，让「被改的那条」离文首很远（旧代码的夹取会落在它开头）。
        (eikonal.chat:chat-append-message session :user "probe question")
        (dotimes (i 6)
          (eikonal.chat:chat-append-message
           session :assistant
           (format nil "probe history ~d: a line of already-committed answer text" i)))
        (eikonal.chat:chat-append-message session :user "probe follow-up question")
        (eikonal.chat:chat-append-message session :assistant "probe streaming answer")
        (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
        (sleep 0.2)
        (let ((pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
          (setf cl-user::*out*
                (list (probe-grow-last-answer session pane)
                      (probe-append-while-following session pane)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat caret stream probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-chat-caret-stream))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "流式刷新探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (dolist (entry *out*)
         (format t "~&@@@ 加长回答之后：光标 ~s -> ~s，文档末尾 ~s -> ~s~%"
                 (getf entry :before) (getf entry :after)
                 (getf entry :nodes-before) (getf entry :nodes-after))
         (check "流式刷新后光标没有倒退到消息开头"
                (and (getf entry :after) (getf entry :before)
                     (>= (getf entry :after) (getf entry :before)))
                (format nil "before=~s after=~s" (getf entry :before) (getf entry :after)))
         (check "流式刷新后光标仍在文档末尾（跟底）"
                (and (getf entry :after)
                     (= (getf entry :after) (getf entry :nodes-after)))
                (format nil "after=~s end=~s" (getf entry :after) (getf entry :nodes-after)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 对话区流式光标探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
