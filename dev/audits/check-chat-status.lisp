;;; 审计 19：面板底下那行状态（回合跑着时的耗时、跑完的 token 用量与总时间）。
;;;
;;; 用户要的是：AI 框最下面跑着的时候显示「深想」了多久，回合结束显示 token 用量与总时间。
;;; 这一份验的是**不开窗就能验的**那一半：
;;;
;;;   1. 两种写法：秒数（不到一分钟一位小数、过了分钟写分秒）与用量（输入 / 输出 / 合计，
;;;      有思考与缓存那几项也带上）；
;;;   2. 那行文字：没跑过是空的、跑着写「深度求索中，用时 N 秒」、跑完写用量与「用时」；
;;;   3. 生命期：开回合立时钟并清掉上一回合的用量与秒数，收尾记下总秒数、状态回 :IDLE；
;;;      用量由后端在回合里报（这里用一个自己报用量的假后端演那一步）。
;;;
;;; 「画在面板最下面那一行、字真的出现在窗口里」要真窗口，在 dev/repl/probe-chat-transcript-pane.lisp 里。
;;;
;;;   sbcl --non-interactive --load check-chat-status.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun status-text (session)
  (eikonal.editor.base::chat-status-text session))

;;; ---------------------------------------------------------------------------
;;; 1. 两种写法
;;; ---------------------------------------------------------------------------

(check "秒数：不到一分钟写一位小数"
       (string= "12.3 秒" (eikonal.editor.base::chat-format-duration 12.34))
       (eikonal.editor.base::chat-format-duration 12.34))

(check "秒数：过了分钟写分秒（秒数补零）"
       (string= "1 分 05 秒" (eikonal.editor.base::chat-format-duration 65))
       (eikonal.editor.base::chat-format-duration 65))

(check "秒数：负数当 0（时钟不会倒着走，但不该写出负数）"
       (string= "0.0 秒" (eikonal.editor.base::chat-format-duration -3)))

(check "用量：输入 / 输出 / 合计"
       (string= "输入 1,200 / 输出 340 / 合计 1,540"
                (eikonal.editor.base::chat-format-usage
                 (list :uncached-input-tokens 1200 :output-tokens 340 :total-tokens 1540)))
       (eikonal.editor.base::chat-format-usage
        (list :uncached-input-tokens 1200 :output-tokens 340 :total-tokens 1540)))

(check "用量：有思考与缓存那几项就一起写"
       (string= "输入 10 / 输出 20 / 合计 30 / 思考 7 / 缓存读 100 / 缓存写 5"
                (eikonal.editor.base::chat-format-usage
                 (list :uncached-input-tokens 10 :output-tokens 20 :total-tokens 30
                       :reasoning-tokens 7 :cache-read-tokens 100 :cache-write-tokens 5))))

(check "用量：没有用量就什么都不写" (null (eikonal.editor.base::chat-format-usage nil)))

;;; ---------------------------------------------------------------------------
;;; 2. 一个自己报用量的假后端（真后端在 CHAT-BACKEND-SEND 里把用量记到会话上）
;;; ---------------------------------------------------------------------------

(defclass usage-backend (eikonal.chat:chat-backend)
  ((usage :initarg :usage :initform nil :accessor usage-backend-usage)))

(defmethod eikonal.chat:chat-backend-name ((backend usage-backend))
  "usage-test")

(defmethod eikonal.chat:chat-backend-model ((backend usage-backend))
  (declare (ignore backend))
  "Test-Model")

(defmethod eikonal.chat:chat-backend-reasoning-effort ((backend usage-backend))
  (declare (ignore backend))
  "high")

(defmethod eikonal.chat:chat-backend-send ((backend usage-backend) session prompt
                                           &key on-message)
  (declare (ignore prompt on-message))
  (setf (eikonal.chat:chat-session-turn-usage session) (usage-backend-usage backend))
  (sleep 0.05)
  (list (eikonal.chat:make-chat-message :assistant "答")))

;;; ---------------------------------------------------------------------------
;;; 3. 那行文字与生命期
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.chat:make-chat-session
                :backend (make-instance 'usage-backend))))
  (check "没跑过：那行是空的" (string= "" (status-text session)))
  (check "没跑过：耗时是 NIL" (null (eikonal.chat:chat-session-turn-elapsed session))))

(let* ((backend (make-instance 'usage-backend
                               :usage (list :uncached-input-tokens 1200
                                            :output-tokens 340
                                            :total-tokens 1540)))
       (session (eikonal.chat:make-chat-session :backend backend))
       (prompt (eikonal.chat:chat-begin-turn session "问")))
  (check "开回合：状态转 :RUNNING、时钟立起来了"
         (and (eq (eikonal.chat:chat-session-state session) :running)
              (eikonal.chat::chat-session-turn-started-at session)))
  (check "跑着：那行写「深度求索中，用时 N 秒」"
         (let ((text (status-text session)))
           (and (search "深度求索中" text) (search "用时" text) (search "秒" text)))
         (status-text session))
  (eikonal.chat:chat-finish-turn session prompt)
  (check "收尾：状态回 :IDLE" (eq (eikonal.chat:chat-session-state session) :idle))
  (check "收尾：总秒数记下来了（这一回合睡了 0.05 秒）"
         (let ((elapsed (eikonal.chat:chat-session-turn-elapsed session)))
           (and elapsed (>= elapsed 0.04) (< elapsed 5)))
         (format nil "~s" (eikonal.chat:chat-session-turn-elapsed session)))
  (check "收尾：那行有速度、总 token、结束时间"
         (let ((text (status-text session)))
           (and (search "tok/s" text) (search "1.5k tok" text)
                (search ":" text)))
         (status-text session))
  ;; 跑完那一行**必须写「用时」**：dsh web 的统计行里它是主角。以前只在完全没有其它
  ;; 统计时才写，真回合永远看不到自己跑了多久（用户 2026-11-02 报）。
  (check "收尾：那行写「用时 N 秒」"
         (let ((text (status-text session)))
           (and (search "用时" text) (search "秒" text)))
         (status-text session))
  ;; 再开一个回合：上一个回合的用量与秒数先清掉，那行从「这一回合跑了多久」重新开始。
  (eikonal.chat:chat-begin-turn session "再问")
  (check "新回合开始：上一回合的用量不再显示、那行回到「深度求索中」"
         (and (null (eikonal.chat:chat-session-turn-usage session))
              (search "深度求索中" (status-text session)))
         (status-text session)))

;;; 步数 / 缓存命中 / 上下文占用 / 结束时间都齐的时候，那一行把这些拼起来。
(let* ((backend (make-instance 'usage-backend
                               :usage (list :uncached-input-tokens 1200
                                            :output-tokens 340
                                            :total-tokens 1540
                                            :cache-read-tokens 800
                                            :cache-write-tokens 100)))
       (session (eikonal.chat:make-chat-session :backend backend))
       (prompt (eikonal.chat:chat-begin-turn session "问")))
  (eikonal.chat:chat-finish-turn session prompt)
  (setf (eikonal.chat:chat-session-turn-steps session) 3
        (eikonal.chat:chat-session-turn-context session)
        (list :used 12000 :window 64000))
  (check "全量统计：步数 / 速度 / 总 token / 缓存 / 上下文 / 结束时间"
         (let ((text (status-text session)))
           (and (search "3步" text) (search "tok/s" text)
                (search "1.5k tok" text) (search "缓存命中38%" text)
                (search "上下文19%" text) (search ":" text)))
         (status-text session)))

;; 「上下文」的分子是**最后一次请求**的 prompt 侧 token（见 HARNESS.LISP 的
;; TURN-LAST-PROMPT-TOKENS），本来就不该超过窗口；真超了也照 dsh web 的
;; `Math.min(100, …)' 封顶 —— 用户 2026-10-19 看到 >100% 是因为旧代码拿整回合合计当分子。
(check "上下文百分比：照常四舍五入"
       (eql 19 (eikonal.editor.base::chat-format-context-percent
                (list :used 12000 :window 64000)))
       (format nil "~s" (eikonal.editor.base::chat-format-context-percent
                         (list :used 12000 :window 64000))))
(check "上下文百分比：超了封顶 100（不写 102%）"
       (eql 100 (eikonal.editor.base::chat-format-context-percent
                 (list :used 131000 :window 128000)))
       (format nil "~s" (eikonal.editor.base::chat-format-context-percent
                         (list :used 131000 :window 128000))))
(check "上下文百分比：没有窗口 / 分子就不写"
       (and (null (eikonal.editor.base::chat-format-context-percent nil))
            (null (eikonal.editor.base::chat-format-context-percent
                   (list :used 10)))
            (null (eikonal.editor.base::chat-format-context-percent
                   (list :window 0)))))

;;; info 行的模型名后面跟思考强度（dsh 后端默认 high，配置覆盖再改）。
(let ((session (eikonal.chat:make-chat-session
                :backend (make-instance 'usage-backend))))
  (check "info 行的模型名带思考强度"
         (string= "Test-Model · 思考强度 高"
                  (eikonal.editor.base::chat-header-model-name session))
         (eikonal.editor.base::chat-header-model-name session)))

;;; 后端没报用量（假后端、或者模型没给）：那行只写用时，不假装知道 token。
(let* ((session (eikonal.chat:make-chat-session
                 :backend (make-instance 'usage-backend :usage nil)))
       (prompt (eikonal.chat:chat-begin-turn session "问")))
  (eikonal.chat:chat-finish-turn session prompt)
  (check "后端没报用量：仍写结束时间、不假装有 token"
         (let ((text (status-text session)))
           (and (search ":" text) (not (search "tok" text))
                (not (search "缓存" text))))
         (status-text session)))

;;; 一次失败的回合也要收尾记时间（CHAT-FINISH-TURN 的 handler-case 那条路）。
(defclass failing-backend (eikonal.chat:chat-backend) ())

(defmethod eikonal.chat:chat-backend-name ((backend failing-backend))
  "fail-test")

(defmethod eikonal.chat:chat-backend-send ((backend failing-backend) session prompt
                                           &key on-message)
  (declare (ignore session prompt on-message))
  (error "假装的失败"))

(let* ((session (eikonal.chat:make-chat-session
                 :backend (make-instance 'failing-backend)))
       (prompt (eikonal.chat:chat-begin-turn session "问")))
  (eikonal.chat:chat-finish-turn session prompt)
  (check "失败的回合：也记下用时、状态回 :IDLE"
         (and (eq (eikonal.chat:chat-session-state session) :idle)
              (eikonal.chat:chat-session-turn-elapsed session))))

;;; ---------------------------------------------------------------------------
;;; 4. 状态行那只鲸鱼的帧号（20 fps、60 帧、3 秒一轮，照 dsh web 的 APNG）
;;; ---------------------------------------------------------------------------
;;;
;;; 帧数据本身（每帧有墨、静止帧与静态 SVG 重合）在 check-chat-icons.lisp；
;;; 「那口钟真把它推起来」要真窗口，在 dev/repl/probe-chat-whale.lisp。
(flet ((index (elapsed)
         (eikonal.editor.base::chat-whale-frame-index-for-elapsed elapsed)))
  (check "鲸鱼：开回合是静止帧（第 0 帧）" (zerop (index 0)) (index 0))
  (check "鲸鱼：50 毫秒走一帧" (= 1 (index 0.05)) (index 0.05))
  (check "鲸鱼：快到 3 秒时是第 59 帧" (= 59 (index 2.95)) (index 2.95))
  (check "鲸鱼：3 秒整回到第 0 帧（一轮）" (zerop (index 3.0)) (index 3.0))
  (check "鲸鱼：没有用时按第 0 帧" (zerop (index nil)) (index nil)))

;;; APNG 直接复用 eikonal.image：60 帧、28×28、按状态墨色染色。
(let* ((ink (eikonal.rich-text:content-face-ink :link eikonal.clim:+blue+))
       (animation (eikonal.editor.base::chat-whale-animation ink))
       ;; 位图解码（opticl）是可选后端：没装时按设计退回 CHAT-WHALE-FRAMES 的向量帧，
       ;; 不装它的机器上这个审计不该红。
       (bitmap-backend-p (and (find-package "OPTICL") t)))
  (check "鲸鱼：有 OPTICL 时解码出 APNG，没装时按设计退回向量帧"
         (if bitmap-backend-p (not (null animation)) (null animation))
         (format nil "opticl=~a animation=~a"
                 (not (null bitmap-backend-p)) (not (null animation))))
  (when animation
    (let* ((frames (funcall (find-symbol "IMAGE-ANIMATION-FRAMES"
                                         "EIKONAL.IMAGE")
                            animation))
           (width (eikonal.clim:pattern-width (aref frames 0)))
           (height (eikonal.clim:pattern-height (aref frames 0))))
      (check "APNG 有 60 帧、28×28"
             (and (= 60 (length frames)) (= 28 width) (= 28 height))
             (format nil "~d 帧 ~dx~d" (length frames) width height)))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
