;;; 实时思考行的活窗口探针：真开一个编辑器窗口，往会话的实时槽里灌思考，看面板上那行
;;; 「⚛ 思考（实时） · 最新那一行」**不画框、只占一行**、刷新只局部重画这一条记录（不整段
;;; 重放对话面板），槽清空之后那行收掉；再看**回合跑着时过程内容也折、只是先不并串**（每条
;;; 过程各占一行摘要，收尾回 :idle 才并成最终那一条总账）。
;;;
;;;   sbcl --non-interactive --load probe-live-reasoning.lisp
;;;   # 不占屏幕：SDL_VIDEODRIVER=offscreen DISPLAY=:0 sbcl --non-interactive --load …
;;;
;;; 为什么要有它：无窗审计（DEV/AUDITS/CHECK-CHAT-FOLD.LISP 第 5c 节）验的是「回合跑着时
;;; 折哪些、什么时候并串」这条纯逻辑，碰不到「画出来的框是不是一行、会不会局部重画、收尾后
;;; 真并起来」这件事。这里真开窗、真灌料，把面板的整段重画函数包一层计数：
;;;
;;;   * 框第一次出现要一次整段重画（那时还没记录可局部重画）；
;;;   * 之后每次灌新内容都应当**0 次整段重放**，只 REDISPLAY 框那一条记录
;;;     （`REFRESH-LIVE-REASONING`）；
;;;   * 记录里的文本要能抠出来核对：只有最后那一行（跟随结尾）。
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

(defun record-has-border-p (record)
  "RECORD 这棵树里有没有「带边框」的记录（类名里含 BORDER）。

用户 2026-10-16 要实时行「不显式把框画出来」：实现上直接不再调
SURROUNDING-OUTPUT-WITH-BORDER，所以记录树里一个 BORDER 记录都不该有 —— 这条比数像素
便宜，也正好钉住「那一笔不画」这件事。"
  (labels ((walk (r)
             (or (search "BORDER" (symbol-name (class-name (class-of r))))
                 (some #'walk (ignore-errors (eikonal.clim:output-record-children r))))))
    (walk record)))

(defun transcript-text ()
  "把对话区最近一帧画出来的文本按顺序拼起来（抠整段面板用）。"
  (output-record-strings (eikonal.clim:stream-output-history (transcript-pane))))

(defun count-occurrences (needle haystack)
  "NEEDLE 在 HAYSTACK 里出现几次（不重叠）。"
  (let ((count 0) (start 0) (n (length needle)))
    (loop for hit = (search needle haystack :start2 start)
          while hit
          do (incf count)
             (setf start (+ hit n)))
    count))

(defun refresh-live ()
  "请 frame 线程走一遍实时框刷新的那条路（第一次回落整段重画，之后局部）。"
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh-live)))

(defun refresh-all ()
  (eikonal.clim:execute-frame-command *climacs* '(eikonal.clim.base::com-chat-refresh)))

(defun show-text (count &key (from 1))
  "COUNT 行「line-NN」，每行短得不会折行（整段行数才好数）。"
  (with-output-to-string (out)
    (loop for index from from below (+ from count)
          do (format out "line-~2,'0d~%" index))))

;;; ---------------------------------------------------------------------------
;;; 灌料与核对
;;; ---------------------------------------------------------------------------

(ensure-session)
(eikonal.chat:chat-append-message (frame-session) :assistant "先摆一条正式回答，面板别是空的。")

;; 12 行长料：框固定一行、只显示最新那一行，所以只有 line-12 在，line-01 不该在。
(eikonal.chat:chat-session-note-live-reasoning (frame-session) (show-text 12))
(refresh-all)
(sleep 0.5)
(check "实时行画出来了（记录在、标题在）"
       (let ((text (live-text)))
         (and text (search "思考（实时）" text)))
       (format nil "~s" (live-text)))
(check "不显式画框：记录树里没有一个带边框的记录"
       (let ((record (live-record)))
         (and record (not (record-has-border-p record))))
       (format nil "~s" (live-record)))
(check "标题与内容同一行（「思考（实时） · line-12」整串在）"
       (let ((text (live-text)))
         (and text (search "思考（实时） · line-12" text)))
       (format nil "~s" (live-text)))
(check "行里只有最新一行：line-12 在、line-01 不在"
       (let ((text (live-text)))
         (and text
              (search "line-12" text)
              (null (search "line-01" text))))
       (format nil "~s" (live-text)))

(check "正文只画一行（固定高度，不跟着内容长）"
       (let ((text (or (live-text) "")))
         ;; 不从换行切：抠出来的文本记录不一定带换行（实测拼成一串），数「line-」出现几次
         ;; 更稳。
         (= 1 (count-occurrences "line-" text)))
       (format nil "~s" (live-text)))

;; 局部重画：之后每灌一次都该是 0 次整段重放（框内容滚动也不整段重放）。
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
  (check "又长一行：换成 line-13、line-12 让位（跟随结尾）"
         (let ((text (live-text)))
           (and text (search "line-13" text) (null (search "line-12" text))))
         (format nil "~s" (live-text))))

;; 再灌一大段，确认仍旧是 0 次整段重放、仍旧只画最后一行。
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
  (check "仍旧只有最新一行：line-23 在、line-01 不在"
         (let ((text (live-text)))
           (and text
                (search "line-23" text)
                (null (search "line-01" text))))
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

;; 回合跑着时也折、只是先不并串：放一条长的思考，状态 :running 时面板应当把它折成**自己
;; 那一行**（那一行在有提供方时显示模型生成的一句总结，默认没有提供方，所以显示的是
;; **本机预览** = 正文第一句「思考 · line-40」（这一段没有句末标点，第一句就是第一行）；
;; 正文抠不出来），而且**先不并串**；收尾回 :idle 后相邻的过程内容才并成最终那一条总账。规则
;; 本身在无窗审计里（dev/audits/check-chat-fold.lisp 第 5c 节 + check-chat-summary.lisp），
;; 这里验画出来的样子。
(let ((session (frame-session)))
  (eikonal.chat:chat-append-message session :assistant (show-text 12 :from 40)
                                    :kind :reasoning)
  (setf (eikonal.chat:chat-session-state session) :running)
  (refresh-all)
  (sleep 0.6)
  (check "跑着时思考折成自己那一行：摘要（思考 · 第一行预览）在、正文不在"
         (let ((text (transcript-text)))
           (and text
                (search "思考 · line-40" text)
                (null (search "line-51" text))))
         (format nil "~s" (transcript-text)))
  (check "跑着时折叠区间记下来了（一行高、点得中）"
         (plusp (length (gethash (transcript-pane)
                                 eikonal.clim.base::*chat-folded-regions*)))
         (format nil "~s" (gethash (transcript-pane) eikonal.clim.base::*chat-folded-regions*)))
  ;; 再挨着放一条工具行：跑着时应当**各占一行、先不并串**。
  (eikonal.chat:chat-append-message session :assistant "bash {\"command\":\"echo hi\"}"
                                    :kind :tool-call)
  (refresh-all)
  (sleep 0.6)
  (check "跑着时两条过程各占一行、先不并串（没有总账那一行）"
         (let ((text (transcript-text))
               (regions (gethash (transcript-pane)
                                 eikonal.clim.base::*chat-folded-regions*)))
           (and text
                (search "思考 · line-40" text)
                (search "Bash · bash {\"command\":\"echo hi\"}" text)
                (null (search "次工具调用" text))
                (= 2 (length regions))))
         (format nil "~s / ~s" (transcript-text)
                 (gethash (transcript-pane) eikonal.clim.base::*chat-folded-regions*)))
  (setf (eikonal.chat:chat-session-state session) :idle)
  (refresh-all)
  (sleep 0.6)
  (check "收尾之后才并成最终那一条总账：全文收掉、总账在、只剩一个框"
         (let ((text (transcript-text))
               (regions (gethash (transcript-pane)
                                 eikonal.clim.base::*chat-folded-regions*)))
           (and text
                ;; 收尾后的总账文案照 DSH 默认：只报非零计数（见 CHAT-PROCESS-GROUP-SUMMARY）。
                (search "1 次工具调用 · 2 条消息" text)
                (null (search "line-51" text))
                (= 1 (length regions))))
         (format nil "~s / ~s" (transcript-text)
                 (gethash (transcript-pane) eikonal.clim.base::*chat-folded-regions*))))

;; 那口钟自己驱动：状态设成 :running，灌料之后**不手动刷新**，等钟把框带上来。
;; （真回合里就是这个样子：回合在别的线程上跑，槽一直长，钟每 0.25 秒看一次。）
(let ((session (frame-session)))
  (setf (eikonal.chat:chat-session-state session) :running)
  (eikonal.clim.base::start-chat-clock *climacs* session)
  (eikonal.chat:chat-session-note-live-reasoning session (show-text 4 :from 30))
  (check "那口钟自己把最新一行思考带上屏（不手动刷新）"
         (wait-tightly (lambda ()
                         (let ((text (live-text)))
                           (and text (search "line-33" text))))
                       :seconds 15)
         (format nil "~s" (live-text)))
  ;; 停钟（回合结束就是这个样子）：状态回 :idle，那口钟自己退出。
  (setf (eikonal.chat:chat-session-state session) :idle)
  (sleep 0.6))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ PROBE-DONE~%" *checks* *failures*)
(finish-output)
(uiop:quit 0)
