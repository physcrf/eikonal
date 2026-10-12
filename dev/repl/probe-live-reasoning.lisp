;;; 实时思考框的活窗口探针：真开一个编辑器窗口，往会话的实时槽里灌思考，看面板上那个
;;; 「▾ 思考（实时）」框真画出来、只留最新 6 行（往上滚）、刷新只局部重画这一条记录
;;; （不整段重放对话面板），槽清空之后框收掉。
;;;
;;;   sbcl --non-interactive --load probe-live-reasoning.lisp
;;;   # 不占屏幕：SDL_VIDEODRIVER=offscreen DISPLAY=:0 sbcl --non-interactive --load …
;;;
;;; 为什么要有它：无窗审计（DEV/AUDITS/CHECK-CHAT-LIVE-REASONING.LISP）验的是流式分片怎么
;;; 折进会话的槽（纯逻辑），碰不到「画出来的框是不是固定高度、往上滚、局部重画」这件事。
;;; 这里真开窗、真灌料，把面板的整段重画函数包一层计数：
;;;
;;;   * 框第一次出现要一次整段重画（那时还没记录可局部重画）；
;;;   * 之后每次灌新内容都应当**0 次整段重放**，只 REDISPLAY 框那一条记录
;;;     （`REFRESH-LIVE-REASONING`）；
;;;   * 记录里的文本要能抠出来核对：最新那行在、滚出去的老行不在，且正文不超过 6 行。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-live-reasoning-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

(defun wait-tightly (predicate &key (seconds 20))
  "等到 PREDICATE 为真，1MS 看一次（量小数字用）。"
  (let ((deadline (+ (get-internal-real-time)
                     (* seconds internal-time-units-per-second))))
    (loop until (funcall predicate)
          until (> (get-internal-real-time) deadline)
          do (sleep 0.001))
    (funcall predicate)))

;;; ---------------------------------------------------------------------------
;;; 整段重放计数
;;; ---------------------------------------------------------------------------

(defparameter *transcript-replays* 0
  "显示函数 DISPLAY-CHAT-TRANSCRIPT 被调了几次（每次都是一遍整段重放）。")

(let ((original (fdefinition 'eikonal.clim.base::display-chat-transcript)))
  (setf (fdefinition 'eikonal.clim.base::display-chat-transcript)
        (lambda (frame pane)
          (incf *transcript-replays*)
          (funcall original frame pane))))

;;; ---------------------------------------------------------------------------
;;; 开窗
;;; ---------------------------------------------------------------------------

(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "live reasoning probe")

(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *climacs* 'eikonal.clim:application-frame)))
       (format nil "~s" *climacs*))
(sleep 3)

(defun frame-session ()
  (eikonal.clim.base::frame-chat-session *climacs*))

(defun ensure-session ()
  (or (frame-session)
      (let ((session (eikonal.chat:make-chat-session)))
        (setf (eikonal.clim.base::frame-chat-session *climacs*) session)
        session)))

(defun transcript-pane ()
  (eikonal.clim.base::frame-chat-transcript *climacs*))

(defun live-record ()
  (gethash (transcript-pane) eikonal.clim.base::*chat-live-reasoning-records*))

(defun output-record-strings (record)
  "把 RECORD 这棵树里的文本按顺序拼起来（只认文本记录，别的子记录跳过）。"
  (let ((out (make-string-output-stream)))
    (labels ((walk (r)
               (when (eikonal.clim:text-displayed-output-record-p r)
                 (write-string (eikonal.clim:text-displayed-output-record-string r) out))
               (map nil #'walk (eikonal.clim:output-record-children r))))
      (walk record))
    (get-output-stream-string out)))

(defun live-text ()
  (let ((record (live-record)))
    (and record (output-record-strings record))))

(defun refresh-live ()
  "请 frame 线程走一遍实时框刷新的那条路（第一次回落整段重画，之后局部）。"
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh-live)))

(defun refresh-all ()
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh)))

(defun show-text (count &key (from 1))
  "COUNT 行「line-NN」，每行短得不会折行（固定高度那件事才好数）。"
  (with-output-to-string (out)
    (loop for index from from below (+ from count)
          do (format out "line-~2,'0d~%" index))))

;;; ---------------------------------------------------------------------------
;;; 灌料与核对
;;; ---------------------------------------------------------------------------

(ensure-session)
(eikonal.chat:chat-append-message (frame-session) :assistant "先摆一条正式回答，面板别是空的。")

;; 12 行长料：固定高度 6 行，所以应当只剩最后 6 行（line-07 .. line-12）。
(eikonal.chat:chat-session-note-live-reasoning (frame-session) (show-text 12))
(refresh-all)
(sleep 0.5)
(check "实时思考框画出来了（记录在、标题在）"
       (let ((text (live-text)))
         (and text (search "思考（实时）" text)))
       (format nil "~s" (live-text)))
(check "框里是最新那 6 行：line-12 在、line-07 在、line-01/06 滚出去了"
       (let ((text (live-text)))
         (and text
              (search "line-12" text)
              (search "line-07" text)
              (null (search "line-01" text))
              (null (search "line-06" text))))
       (format nil "~s" (live-text)))

(check "正文行数不超过 6（固定高度视口）"
       (let* ((text (or (live-text) ""))
              (lines (remove "" (uiop:split-string text :separator '(#\Newline))
                             :test #'string=)))
         ;; 去掉标题那一行「▾ 思考（实时）」。
         (<= (length (remove-if (lambda (line) (search "思考（实时）" line)) lines)) 6))
       (format nil "~s" (live-text)))

;; 局部重画：之后每灌一次都该是 0 次整段重放。
(let ((replays-before *transcript-replays*))
  (eikonal.chat:chat-session-note-live-reasoning (frame-session) (show-text 1 :from 13))
  (refresh-live)
  (wait-tightly (lambda ()
                  (let ((text (live-text)))
                    (and text (search "line-13" text)))))
  (sleep 0.2)
  (check "灌新内容之后局部刷新：0 次整段重放"
         (= *transcript-replays* replays-before)
         (format nil "replays +~d" (- *transcript-replays* replays-before)))
  (check "往上滚了一行：line-13 在、line-07 出去了"
         (let ((text (live-text)))
           (and text (search "line-13" text) (null (search "line-07" text))))
         (format nil "~s" (live-text))))

;; 再灌一大段，确认仍旧是 0 次整段重放、仍旧只留最新 6 行。
(let ((replays-before *transcript-replays*))
  (eikonal.chat:chat-session-note-live-reasoning (frame-session) (show-text 10 :from 14))
  (refresh-live)
  (wait-tightly (lambda ()
                  (let ((text (live-text)))
                    (and text (search "line-23" text)))))
  (sleep 0.2)
  (check "再灌 10 行仍旧 0 次整段重放"
         (= *transcript-replays* replays-before)
         (format nil "replays +~d" (- *transcript-replays* replays-before)))
  (check "只留最新 6 行：line-23 在、line-18 在、line-17 不在"
         (let ((text (live-text)))
           (and text
                (search "line-23" text)
                (search "line-18" text)
                (null (search "line-17" text))))
         (format nil "~s" (live-text))))

;; 清空：那一步落成正式消息之后就是这个样子，框要收掉（回落整段重画）。
(eikonal.chat:chat-session-clear-live-reasoning (frame-session))
(refresh-live)
(check "清空之后框收掉了（记录被摘掉、面板上没有实时标题）"
       (wait-tightly (lambda ()
                       (let ((text (live-text)))
                         (and (null (live-record))
                              (or (null text) (null (search "思考（实时）" text)))))))
       (format nil "record=~s text=~s" (live-record) (live-text)))

;; 那口钟自己驱动：状态设成 :running，灌料之后**不手动刷新**，等钟把框带上来。
;; （真回合里就是这个样子：回合在别的线程上跑，槽一直长，钟每 0.25 秒看一次。）
(let ((session (frame-session)))
  (setf (eikonal.chat:chat-session-state session) :running)
  (eikonal.clim.base::start-chat-clock *climacs* session)
  (eikonal.chat:chat-session-note-live-reasoning session (show-text 4 :from 30))
  (check "那口钟自己把新思考带上屏（不手动刷新）"
         (wait-tightly (lambda ()
                         (let ((text (live-text)))
                           (and text (search "line-30" text))))
                       :seconds 15)
         (format nil "~s" (live-text)))
  ;; 停钟（回合结束就是这个样子）：状态回 :idle，那口钟自己退出。
  (setf (eikonal.chat:chat-session-state session) :idle)
  (sleep 0.6))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ PROBE-DONE~%" *checks* *failures*)
(finish-output)
(uiop:quit 0)
