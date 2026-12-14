;;; measure-transcript-projection.lisp --- LP1.0：把转录区投影拆成四段量出来。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/measure-transcript-projection.lisp
;;;
;;; LP1 的现状（2026-12-14，2181 条记录的真实会话）：一次整段刷新 ≈200ms，
;;; 其中「投影」`CHAT-TRANSCRIPT-SURFACE-DOCUMENT` ≈89ms、重放 ≈100ms，版面缓存
;;; 命中时只有 3ms。89ms 花在哪一段没有量过：`CHAT-TRANSCRIPT-ITEMS` 分组 /
;;; flat 节点走查 / `SYNC-DOCUMENT-NODES` 的删/插 / 版面。
;;;
;;; 这条探针只读、不改行为：造一份 2000 条消息的固定 fixture（400 组
;;; user+assistant+reasoning+tool-call+tool-result），整段刷新一次把文档与版面建好，
;;; 然后**追加一条**，再分别计时四段。fixture 构造在计时窗口之外。
;;;
;;; 关键点：`CHAT-SESSION-FLAT-NODES` 单独调时很快，但真实投影外面还套着
;;; `CHAT-SESSION-DOCUMENT-FOR-DISPLAY` 的显示绑定（折叠状态、摘要按窗格宽度截断
;;; 等）。所以分段计时也套**同一组绑定**（`WITH-PROBE-DISPLAY-BINDINGS`），否则会把
;;; 摘要拟合的耗时算进「其它」。
;;;
;;; 为量「只替换尾巴」的增量同步，另建一份同样停在 2000 条状态的文档（DOC-B）
;;; 专门给 `SYNC-DOCUMENT-NODES` 计时；主文档仍走真实路径。
;;;
;;; 数字只进 LP1 任务页 §6；断言的只是「四段都有数、总耗时为正」，不设门禁。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(unless (uiop:getenv "EIKONAL_STATE_DIR")
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (namestring (merge-pathnames "eikonal-projection-probe-state/"
                                     (uiop:temporary-directory)))))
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
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-time (thunk)
  "跑 THUNK，返回毫秒（实数，保留一位小数）。"
  (let ((start (get-internal-real-time)))
    (funcall thunk)
    (/ (round (* 1000.0 (- (get-internal-real-time) start))
              (/ internal-time-units-per-second 10.0))
       10.0)))

(defun probe-project-fixture (session)
  "400 组、每组 5 条 = 2000 条消息；组内相邻的 reasoning/tool-* 会并成折叠项。"
  (dotimes (i 400)
    (eikonal.chat:chat-append-message
     session :user
     (format nil "问题 ~d：这一条带一点长度，好在版面上占一行半左右。" i))
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "回答 ~d：这里是助手正文，会换行到第二行甚至第三行，用来让版面有真实的工作量。" i))
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "思考 ~d：先看看代码路径，再决定改哪里。" i)
     :kind :reasoning)
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "bash -c 'echo ~d'" i)
     :kind :tool-call :tool-name "bash")
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "输出 ~d" i)
     :kind :tool-result)))

(defmacro with-probe-display-bindings ((pane) &body body)
  "与 `CHAT-SESSION-DOCUMENT-FOR-DISPLAY` 同一组显示绑定（见
CHAT-TRANSCRIPT-FOLLOW.LISP）。分段计时套上它，才是真实投影看到的那一份输入。"
  `(let ((eikonal.chat:*message-expanded-p*
           #'eikonal.editor.chat:chat-message-expanded-p)
         (eikonal.chat:*group-expanded-p*
           #'eikonal.editor.chat:chat-group-expanded-p)
         (eikonal.chat:*meta-ink* (eikonal.editor.chat::chat-meta-ink))
         (eikonal.base::*clamp-session-carets-p* nil)
         (eikonal.chat:*process-summary-fitter*
           (and ,pane
                (lambda (message text)
                  (eikonal.editor.chat::chat-fit-process-summary
                   ,pane message text)))))
     ,@body))

(define-internal-command (com-probe-projection-cost :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             ;; 用锚点登记的那条会话：REFRESH-CHAT-PANEL 会按锚点重新取会话，
             ;; 自己另造一条会被换掉（消息在旧对象上，投影看到的是空的）。
             (session (or (eikonal.editor.chat::frame-chat-session frame)
                          (eikonal.chat:chat-session-for-anchor
                           (eikonal.editor.chat:frame-chat-anchor frame))))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (setf (eikonal.editor.chat::frame-chat-session frame) session)
        ;; 先有消息再接 surface（真实冷启动也是先恢复会话再 enable）。
        (probe-project-fixture session)
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        ;; 建好文档与版面（不进计时窗口）。
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t :full t)
        (sleep 0.3)
        (let* ((message-count (length (eikonal.chat:chat-session-messages session)))
               ;; DOC-B：和主文档一样停在 2000 条的状态，专供增量同步计时。
               (doc-b (eikonal.editor.chat::chat-session-document-for-display
                       session :pane pane :flat t :live nil))
               (doc-b-count (eikonal.document:document-node-count doc-b)))
          ;; 内容真变一次：追加一条。
          (eikonal.chat:chat-append-message session :assistant "追加的一条：内容真变一次。")
          (let* ((messages (eikonal.chat:chat-session-messages session))
                 (items nil)
                 (t-items
                   (with-probe-display-bindings (pane)
                     (probe-time
                      (lambda ()
                        (setf items (eikonal.chat:chat-transcript-items
                                     messages :running nil))))))
                 (nodes nil)
                 (t-flat
                   (with-probe-display-bindings (pane)
                     (probe-time
                      (lambda ()
                        (setf nodes (eikonal.chat:chat-session-flat-nodes
                                     session))))))
                 ;; `CHAT-SESSION-DOCUMENT` 在 FLAT 分支里还会先 MAPCAR 一遍
                 ;; `MAKE-MESSAGE-NODE`（结果只给非 FLAT 分支用）。单量它，看看
                 ;; 是不是「其它」那一段。
                 (message-nodes nil)
                 (t-message-nodes
                   (with-probe-display-bindings (pane)
                     (probe-time
                      (lambda ()
                        (setf message-nodes
                              (mapcar #'eikonal.chat:make-message-node messages))))))
                 (t-sync (probe-time
                          (lambda ()
                            (eikonal.document:sync-document-nodes doc-b nodes))))
                 (document nil)
                 (t-document
                   (probe-time
                    (lambda ()
                      (setf document
                            (eikonal.editor.chat:chat-transcript-surface-document
                             frame)))))
                 ;; 同一份内容紧接着再投影一次：内容没变、光标已在末尾，若
                 ;; 第二次明显更便宜，差价就是「贴末尾/增量同步」而不是 O(n) 走查。
                 (t-document-warm
                   (probe-time
                    (lambda ()
                      (eikonal.editor.chat:chat-transcript-surface-document
                       frame))))
                 (t-refresh
                   (probe-time
                    (lambda ()
                      (eikonal.editor.chat:refresh-chat-transcript
                       frame :follow t :force-follow t))))
                 ;; 版面：`document-surface-layout' 的缓存命中价。刷新路径里的
                 ;; 首次重算没有单独打点（旧 instrumentation 只装在 display 路径），
                 ;; 它算在 t-refresh 里。
                 (t-layout (probe-time
                            (lambda ()
                              (eikonal.editor.surface:document-surface-layout pane)))))
            (setf cl-user::*out*
                  (list :messages message-count
                        :items (length items)
                        :flat-nodes (length nodes)
                        :document-nodes (and document
                                             (eikonal.document:document-node-count document))
                        :doc-b-count doc-b-count
                        :t-items t-items
                        :t-flat t-flat
                        :flat-walk (max 0.0 (- t-flat t-items))
                        :t-sync t-sync
                        :t-message-nodes t-message-nodes
                        :message-node-count (length message-nodes)
                        :t-document t-document
                        :t-document-warm t-document-warm
                        :other (max 0.0 (- t-document t-flat t-sync))
                        :t-refresh t-refresh
                        :t-layout t-layout)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (eikonal.clim.sys:make-process
        (lambda () (setf *frame* (eikonal.editor.api:make-editor-frame))
          (eikonal.clim:run-frame-top-level *frame*)) :name "projection cost")
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-panes *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-projection-cost))
       (wait-until (lambda () (or *out* *error*)) :seconds 300)
       (check "投影测量没有报错" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (destructuring-bind (&key messages items flat-nodes document-nodes doc-b-count
                                t-items t-flat flat-walk t-sync t-message-nodes
                                message-node-count t-document t-document-warm
                                other t-refresh t-layout)
             *out*
           (format t "~&@@@ 参考：fixture 消息 ~d / items ~d / flat 节点 ~d / document 节点 ~d（DOC-B ~d）~%"
                   messages items flat-nodes document-nodes doc-b-count)
           (format t "~&@@@ 参考：投影总 ~ams = items 分组 ~ams + flat 走查（含摘要拟合）~ams + sync-document-nodes ~ams + 其它 ~ams~%"
                   t-document t-items flat-walk t-sync other)
           (format t "~&@@@ 参考：同一内容紧接着再投影 ~ams（第一次 ~ams）~%"
                   t-document-warm t-document)
           (format t "~&@@@ 参考：FLAT 下也用不上的 make-message-node 走查 ~ams（~d 条消息）~%"
                   t-message-nodes message-node-count)
           (format t "~&@@@ 参考：一次整次刷新（force-follow）~ams；版面（刷新后缓存命中）~ams~%"
                   t-refresh t-layout)
           (check "四段都有数" (and (numberp t-items) (numberp flat-walk)
                                    (numberp t-sync) (numberp t-document)))
           (check "投影总耗时为正" (and (numberp t-document) (plusp t-document)))
           (check "整次刷新耗时为正" (and (numberp t-refresh) (plusp t-refresh)))
           (check "LP1.1：追加一条后的投影 < 20ms"
                  (and (numberp t-document) (< t-document 20))
                  (format nil "投影 ~ams" t-document)))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (sleep 0.2))
  (let ((state (uiop:getenv "EIKONAL_STATE_DIR")))
    (when (and state (search "eikonal-projection-probe-state" state))
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname state) :validate t)))))

(format t "~&@@@ 投影测量：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ 注意：这一条是只读测量探针，不设门禁；数字抄进 LP1 任务页 §6。~%")

(uiop:quit (if (zerop *failures*) 0 1))
