;;; check-transcript-refresh-skips-unchanged.lisp --- 内容没变的整段刷新必须几乎免费。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-transcript-refresh-skips-unchanged.lisp
;;;
;;; 用户 2026-12-14 报「刚启动 eikonal 的时候输入框会很卡顿，打字都卡，等一会就好了」。
;;;
;;; 实测：一次转录区整段刷新在 frame 线程上 ≈200ms（投影 ≈89ms + 重放 ≈100ms），而流式
;;; 期间同一份内容会被反复请求（补拍时钟、显隐同步、切焦点）。内容没变就不该重排。
;;;
;;; 判据：
;;;   A. 内容没变时再请求一次刷新，必须几乎免费（<15ms）—— 父提交上是一次完整的
;;;      整段重排（≥40ms，200 条消息的会话）。
;;;   B. 追加一条消息之后再请求，必须真的重排（≥15ms）—— 防止缓存把新内容挡住。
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

(defun probe-reset-throttle (frame)
  "清掉流式限流状态。

**必须清**：限流按「上次刷新耗时 × 2」自适应，一次真的重排之后紧接着的那次调用会
被限流直接跳过（0ms）—— 那和「内容没变所以跳过」在时间上分不开，父提交上就冒充成
通过了。判据只允许有内容指纹这一个变量。"
  (remhash frame (symbol-value (find-symbol "*CHAT-TRANSCRIPT-REFRESH-STATE*"
                                            "EIKONAL.EDITOR.CHAT"))))

(define-internal-command (com-probe-refresh-skips :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (eikonal.editor.chat::frame-chat-session frame)))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 200)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        ;; 先整段刷一次，把内容指纹落定。
        (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
        (sleep 0.1)
        ;; A：内容没变。清掉限流，剩下的唯一差别就是内容指纹。
        (probe-reset-throttle frame)
        (let ((nochange (probe-ms
                         (lambda ()
                           (eikonal.editor.chat:refresh-chat-transcript frame :follow t)))))
          ;; B：追加一条。同样先清限流（追加本身会排刷新，别让它把这一次限掉）。
          (eikonal.chat:chat-append-message chat :assistant "one more message appended by the probe")
          (sleep 0.1)
          (probe-reset-throttle frame)
          (let ((changed (probe-ms
                          (lambda ()
                            (eikonal.editor.chat:refresh-chat-transcript frame :follow t)))))
            (setf cl-user::*out* (list :nochange-ms nochange :changed-ms changed)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "refresh skip probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-refresh-skips))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ 内容没变 ~a ms / 追加一条后 ~a ms~%"
               (getf *out* :nochange-ms) (getf *out* :changed-ms))
       (check "内容没变的一次刷新几乎免费（<15ms）"
              (and (getf *out* :nochange-ms) (< (getf *out* :nochange-ms) 15))
              (format nil "~a ms" (getf *out* :nochange-ms)))
       (check "追加消息之后仍然真的重排（>=15ms）"
              (and (getf *out* :changed-ms) (>= (getf *out* :changed-ms) 15))
              (format nil "~a ms" (getf *out* :changed-ms))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 转录区刷新去重探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
