;;; check-startup-first-paint-budget.lisp --- 启动首帧：恢复出来的长会话第一次画上去要多久。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-startup-first-paint-budget.lisp
;;;
;;; 用户 2026-12-14 报「刚启动 eikonal 的时候输入框会很卡顿，打字都卡，等一会就好了」。
;;;
;;; 冷启动实测（看门狗，boot-4006207387，见 startup-frame.txt）：
;;;   ((:AT-MS 1738 :LATE-MS 1688) (:AT-MS 1964 :LATE-MS 176)
;;;    (:AT-MS 9078 :LATE-MS 1003) (:AT-MS 14548 :LATE-MS 4907))
;;; 第一条 = 窗口起来后 frame 线程连着忙了约 1.7s，而那段时间正是首帧像素从「全白、对话区
;;; 没字」（0.4s 采样）走到「整片黑字盖住 (21 35)-(1106 693)」（1.6s 采样）的区间。
;;; 之后稳态（流式 RUNNING、2100 条记录）再测 8 秒只有一次 229ms，所以不是流式的锅，
;;; 是「把恢复出来的会话第一次铺上去」这一趟。
;;;
;;; 这个探针就量这一趟的绝对成本：2000 条消息、全新 pane、第一次整段刷新。
;;;
;;; 判据：
;;;   A. 首次铺满 <500ms（frame 线程一次不超过半秒，用户打字不会整句丢掉）；
;;;   B. 铺完之后内容没变的刷新仍然几乎免费（<15ms），第一次的优化不能把去重弄坏。
;;;
;;; 手动探针，不进 make test。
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

(defun probe-ms (thunk)
  (let ((t0 (get-internal-real-time)))
    (funcall thunk)
    (round (/ (- (get-internal-real-time) t0) 1000))))

(defun probe-message-count ()
  "Fixture 大小；PROBE_MESSAGES 可改（缩放测量用），默认 2000。"
  (or (ignore-errors
        (parse-integer (or (uiop:getenv "PROBE_MESSAGES") "") :junk-allowed t))
      2000))

(defun probe-reset-throttle (frame)
  (remhash frame (symbol-value (find-symbol "*CHAT-TRANSCRIPT-REFRESH-STATE*"
                                            "EIKONAL.EDITOR.CHAT"))))

(define-internal-command (com-probe-startup-first-paint :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (eikonal.editor.chat::frame-chat-session frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        ;; 默认 2000 条 —— 和用户冷启动时恢复出来的会话同一个量级。
        (dotimes (i (probe-message-count))
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        ;; 这一趟就是冷启动时 frame 线程上那次首帧：全新 pane，第一次整段刷新。
        (let ((first (probe-ms
                      (lambda ()
                        (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)))))
          (sleep 0.1)
          (probe-reset-throttle frame)
          (let ((nochange (probe-ms
                           (lambda ()
                             (eikonal.editor.chat:refresh-chat-transcript frame :follow t))))
                (second (probe-ms
                         (lambda ()
                           (eikonal.editor.surface:document-surface-refresh pane)))))
            (setf cl-user::*out* (list :first-ms first :nochange-ms nochange
                                       :second-paint-ms second)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "startup first paint probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-startup-first-paint))
       (wait-until (lambda () (or *out* *error*)) :seconds 180)
       (check "探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ ~a 条会话首次铺满 ~a ms / 内容没变再刷 ~a ms / 热了再整块重画 ~a ms~%"
               (eikonal.editor.base::probe-message-count)
               (getf *out* :first-ms) (getf *out* :nochange-ms)
               (getf *out* :second-paint-ms))
       (check "首次铺满 <500ms"
              (and (getf *out* :first-ms) (< (getf *out* :first-ms) 500))
              (format nil "~a ms" (getf *out* :first-ms)))
       (check "铺完之后内容没变的刷新仍然几乎免费（<15ms）"
              (and (getf *out* :nochange-ms) (< (getf *out* :nochange-ms) 15))
              (format nil "~a ms" (getf *out* :nochange-ms)))
       ;; 只报数，不设门禁：~195ms 是「一页的整块重画」的固定价（与消息数无关），
       ;; LP1.2/LP1.3 的 <50ms 目标还没达到，别让这条探针替它们红。
       (format t "~&@@@ 参考：热了之后一页整块重画 ~ams（固定成本，与条数无关）~%"
               (getf *out* :second-paint-ms)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 启动首帧预算探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
