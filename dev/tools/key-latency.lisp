;;; 量一次按键的真实成本（不是检查，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/tools/key-latency.lisp
;;;   EIKONAL_KEY_TRANSCRIPT=60 SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;       --load dev/tools/key-latency.lisp
;;;
;;; 「打字有点卡」这类报告先跑到数字再说。这里开一个真 frame（离屏 SDL），把字打进
;;; 聊天输入框（默认焦点就在那儿；编辑区默认收着），逐键量两样：
;;;
;;; 注意：没有 DEEPSEEK_API_KEY 时聊天输入框是被禁用的，键不会进入 buffer，
;;; 每键会等到 30s 超时。没有真实凭据的环境用一次性 dummy key 启用输入即可
;;; （本工具只测键入，不发送消息、不联网）：
;;;
;;;   DEEPSEEK_API_KEY=dummy SDL_VIDEODRIVER=offscreen \
;;;     sbcl --non-interactive --load dev/tools/key-latency.lisp
;;;
;;;   端到端  发键 -> document 里真的多了一个字（事件投递 + 命令 + 编辑）
;;;   命令    一次 execute-frame-command 的耗时（含命令边界后的整帧重画），
;;;           由 eikonal.clim.esa 的 EIKONAL_PROFILE_KEYS 探针自己打到 stderr
;;;
;;; 2026-11-12 用它定位过「每次输入之后略有卡顿」：端到端 52ms/键，其中命令本身
;;; 47ms，而打字只占 2.7ms —— 其余是整帧重画里对每个窗格各合成一次
;;; pointer-motion-event（SDL 后端上一次 2.1ms × 20 个窗格）。修在 eikonal.clim 的
;;; REDISPLAY-FRAME-PANES（见那边的 `perf(redisplay)` 提交）。
;;;
;;; 数字随机器/驱动变化，看量级：聊天输入框在 10ms 上下、命令 5~8ms 是正常；
;;; 命令又回到 4x ms 就是那条路又退化了。EIKONAL_KEY_TRANSCRIPT 造 N 条消息，
;;; 用来确认「与正文字数无关」——有关的话问题在排版/绘制，不在这条命令边界。
(cl:in-package #:cl-user)
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-key-latency/")
(load (merge-pathnames "dev/bootstrap.lisp" *default-pathname-defaults*))
(load (merge-pathnames "dev/probes/audit-gui.lisp" *default-pathname-defaults*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))
(ignore-errors (eikonal.theme:load-theme :eikonal-chat-dsh))

(defparameter *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
(defparameter *keys* (or (ignore-errors
                           (parse-integer (uiop:getenv "EIKONAL_KEY_COUNT")))
                         20))
(defparameter *messages* (or (ignore-errors
                               (parse-integer (uiop:getenv "EIKONAL_KEY_TRANSCRIPT")))
                             0))

(defun push-key (character)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0
                  :key-name (intern (string-upcase (string character)) :keyword)
                  :key-character character)))

(defun text-length (buffer)
  (length (eikonal.document:document-plain-text buffer)))

(defun pace-keys (buffer count)
  "逐键量端到端往返，返回每键毫秒的列表。"
  (loop repeat count
        collect (let ((before (text-length buffer))
                      (start (get-internal-real-time)))
                  (push-key #\a)
                  (wait-until (lambda () (> (text-length buffer) before))
                              :seconds 30 :interval 0.0005)
                  (* 1000.0 (/ (- (get-internal-real-time) start)
                               internal-time-units-per-second)))))

(eikonal.clim.sys:make-process
 (lambda () (eikonal.clim:run-frame-top-level *frame*))
 :name "key-latency")
(wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))
(wait-until (lambda () (member (ignore-errors (eikonal.clim:frame-state *frame*))
                               '(:enabled :shrunk))))
(sleep 1.0)

(let* ((eikonal.clim:*application-frame* *frame*)
       (session (eikonal.chat:make-chat-session))
       (input (eikonal.editor.base::frame-chat-input-buffer *frame*)))
  (eikonal.editor.chat:show-chat-session *frame* session)
  (loop for i below *messages*
        do (eikonal.chat:chat-append-message
            session :assistant
            (format nil "第~d条：这是一段用来压对话区的正文，中文大约一百个字，带标点、数字 12345 和 English words。" i)
            :kind :text))
  (eikonal.editor.chat:refresh-chat-transcript *frame*)
  (sleep 0.8)
  (eikonal.editor.chat:chat-input-focus *frame*)
  (sleep 0.5)
  ;; 热身：首帧、字体、版面都要建一次
  (dotimes (i 5) (declare (ignore i)) (push-key #\x) (sleep 0.15))
  (eikonal.editor.chat:chat-input-clear input)
  (sleep 0.4)

  (let* ((times (pace-keys input *keys*))
         (sorted (sort times #'<)))
    (format t "~&=== 聊天输入框，对话 ~d 条 ===~%" *messages*)
    (format t "~&端到端每键：中位 ~,1fms  最小 ~,1fms  最大 ~,1fms（~d 键）~%"
            (nth (floor (length sorted) 2) sorted)
            (first sorted) (car (last sorted)) (length sorted))
    (format t "~&命令耗时要看 stderr 的 `@@@ CMD` 行（EIKONAL_PROFILE_KEYS=1）。~%"))
  (finish-output)
  (sleep 0.2)
  (eikonal.clim:frame-exit *frame*))
(sleep 1.0)
(uiop:quit 0)
