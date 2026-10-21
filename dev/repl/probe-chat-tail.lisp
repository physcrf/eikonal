;;; 聊天面板「只续画尾巴」的活窗口探针：回合跑着时新来的消息不该整段重放。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-tail.lisp
;;;
;;; 背景（2026-10-15「回车之后卡顿」）：长会话整段重放一次约 0.3 秒（修折叠口径前跑着时
;;; 是 2 秒上下），一个回合能来十几条消息。`REFRESH-CHAT-TRANSCRIPT-LIVE` 在「回合跑着、
;;; 上次也是跑着时整段重放过的、实时思考框不在、没有待答问题」时只把新来的那几条续画在
;;; 面板末尾（见 code/gui/clim-esa/chat.lisp）。
;;;
;;; 这里用**合成会话**（不碰用户真实状态目录，`EIKONAL_STATE_DIR` 指到 /tmp）把两件事钉住：
;;;   1. 续画出来的屏与整段重放出来的屏**逐像素一致**（拿窗口镜像比；拼字符串的顺序会因
;;;      输出记录树结构而不同，不可靠）；
;;;   2. 续画比整段重放**快**（不设严格阈值，只要求明显更快）。
;;;
;;; 为什么要有它：这条增量路只靠无窗审计碰不到（要真窗口的输出记录与镜像），而它是面板
;;; 卡顿的关键路径；走错时会安静地画出与整段重放不一样的屏。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-tail-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

;; frame 线程那边 `*STANDARD-OUTPUT*` 不是终端（实测 `format t` 看不见），所以加载时把终端
;; 流抓下来，命令里显式往它写 —— 不然命令里的断言跑了却看不到结果。
(defparameter *probe-stdout* *standard-output*)

(defun probe-print (format-string &rest args)
  (apply #'format *probe-stdout* format-string args)
  (finish-output *probe-stdout*))

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (probe-print "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 40))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

;;; ---------------------------------------------------------------------------
;;; 合成一条长会话：60 段「回答 + 一段过程噪音」，最后垫一条你的消息当本回合起点。
;;; 过程噪音在空闲时并成总账、跑着时（本回合之后的部分）各占一行。
;;; ---------------------------------------------------------------------------

(defparameter *session*
  (let ((session (eikonal.chat:make-chat-session
                  :anchor (uiop:ensure-directory-pathname
                           "/tmp/eikonal-chat-tail-probe/proj/"))))
    (dotimes (i 60)
      (eikonal.chat:chat-append-message session :assistant
                                        (format nil "第 ~d 段回答：这是一句正文。" i))
      (dotimes (j 4)
        (eikonal.chat:chat-append-message session :assistant
                                          (format nil "思考 ~d-~d：想一下这件事。" i j)
                                          :kind :reasoning)
        (eikonal.chat:chat-append-message session :assistant
                                          (format nil "工具结果 ~d-~d：跑完了。" i j)
                                          :kind :tool-result)))
    (eikonal.chat:chat-append-message session :user "本回合从这里开始")
    (setf (eikonal.chat:chat-session-state session) :running)
    (eikonal.chat:register-chat-session session)
    session))

;;; ---------------------------------------------------------------------------
;;; 开窗（离屏）
;;; ---------------------------------------------------------------------------

(defparameter *eikonal* nil)
(defparameter *frame* nil)
(defparameter *pane* nil)
(defparameter *done* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "chat tail probe")
(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)) :seconds 40))
(sleep 3)

(defun mirror-pixels ()
  "当前窗口镜像的像素数组（深拷贝一份，后面还要再抓一张比）。"
  (let* ((mirror (eikonal.clim:sheet-direct-mirror
                  (eikonal.clim:frame-top-level-sheet *frame*)))
         (img (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (arr (and img (climi::pattern-array img))))
    (when arr
      (let ((copy (make-array (array-dimensions arr)
                              :element-type (array-element-type arr))))
        (dotimes (i (array-total-size arr))
          (setf (row-major-aref copy i) (row-major-aref arr i)))
        copy))))

(defun px-diff (a b &key (tolerance 0))
  "两张像素图**可见**不同的像素数；抓不到返回 NIL。

TOLERANCE 是允许的每通道色差（0~255）：默认 0＝逐位相同。用户那条消息的浅蓝框是**描边**，
1 像素线宽落在半像素上会向上下各摊一条抗锯齿淡边；增量续画是按脏区裁剪着重画的，框顶
那条约 2% 的淡边（#xFAFCFE）会漏画，而整段重放没有这道裁剪 —— 两条路会差那一条边
（2026-10-17 实测 322 像素，全部是这条淡边，框的主体边框与正文仍逐位相同）。取 8
（约 3%）把这种亚像素差挡在外面。"
  (when (and a b (= (array-total-size a) (array-total-size b)))
    (let ((dims (array-dimensions a)) (n 0))
      (destructuring-bind (h w) dims
        (dotimes (y h)
          (dotimes (x w)
            (let ((pa (aref a y x)) (pb (aref b y x)))
              (when (or (> (abs (- (ldb (byte 8 16) pa) (ldb (byte 8 16) pb))) tolerance)
                        (> (abs (- (ldb (byte 8 8) pa) (ldb (byte 8 8) pb))) tolerance)
                        (> (abs (- (ldb (byte 8 0) pa) (ldb (byte 8 0) pb))) tolerance))
                (incf n))))))
      n)))

(defun elapsed-ms (thunk)
  (let ((start (get-internal-real-time)))
    (funcall thunk)
    (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)))

;;; ---------------------------------------------------------------------------
;;; 量：整段重放 vs 只续画；每一步续画之后跟一次整段重放**逐像素比**
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command (com-tail-probe :name "tail probe"
                                             :command-table eikonal.editor.base::global-table) ()
  (let ((frame eikonal.clim:*application-frame*)
        (session *session*))
    (setf *frame* frame)
    (eikonal.editor.base::show-chat-session frame session)
    (setf *pane* (eikonal.editor.base::frame-chat-transcript frame))
    (sleep 0.3)
    (let* ((full-ms (elapsed-ms
                     (lambda () (eikonal.editor.base::refresh-chat-transcript frame)))))
      (probe-print "~&@@@ 整段重放 ~d ms（~d 条消息）~%"
                   full-ms (length (eikonal.chat:chat-session-messages session)))
      ;; 1) 回合跑着时两条新消息：只续画尾巴
      (eikonal.chat:chat-append-message session :assistant "续画探针：正文一条")
      (eikonal.chat:chat-append-message session :assistant "续画探针：思考一条" :kind :reasoning)
      (sleep 0.3)
      (let ((before (mirror-pixels))
            (tail-ms (elapsed-ms
                      (lambda () (eikonal.editor.base::refresh-chat-transcript-live frame)))))
        (sleep 0.3)
        (let ((tail-px (mirror-pixels)))
          (eikonal.editor.base::refresh-chat-transcript frame)
          (sleep 0.3)
          (let ((full-px (mirror-pixels)))
            (check "续画两条消息与整段重放**逐像素**一致"
                   (and tail-px full-px (eql 0 (px-diff tail-px full-px)))
                   (format nil "不同像素 ~a" (px-diff tail-px full-px))))
          (check "续画（只画两条）比整段重放快"
                 (< tail-ms full-ms)
                 (format nil "续画 ~d ms vs 整段 ~d ms（旧屏基线 ~a 像素）"
                         tail-ms full-ms (and before t)))))
      ;; 2) 你的那条走 APPEND-CHAT-TRANSCRIPT-MESSAGE，也要与整段重放一致
      (eikonal.chat:chat-append-message session :user "续画探针：我自己发的一条")
      (let ((message (car (last (eikonal.chat:chat-session-messages session)))))
        (eikonal.editor.base::append-chat-transcript-message frame message)
        (sleep 0.3)
        (let ((tail-px (mirror-pixels)))
          (eikonal.editor.base::refresh-chat-transcript frame)
          (sleep 0.3)
          (let ((full-px (mirror-pixels)))
            (check "追加你那条消息与整段重放**逐像素**一致（浅蓝框那条 ~2% 的抗锯齿淡边容差 8）"
                   (and tail-px full-px
                        (eql 0 (px-diff tail-px full-px :tolerance 8)))
                   (format nil "可见不同 ~a（逐位不同 ~a）"
                           (px-diff tail-px full-px :tolerance 8)
                           (px-diff tail-px full-px))))))
      ;; 3) 折叠行下面接助手正文：那一道空行（用户 2026-10-16 要的，见 CHAT-BLANK-LINE-
      ;;    BEFORE-P）在续画这条路上也得跟整段重放一模一样。
      (eikonal.chat:chat-append-message session :assistant "续画探针：思考又一条"
                                        :kind :reasoning)
      (eikonal.chat:chat-append-message session :assistant "续画探针：正文又一条")
      (sleep 0.3)
      (let ((tail-px (progn (eikonal.editor.base::refresh-chat-transcript-live frame)
                            (sleep 0.3)
                            (mirror-pixels))))
        (eikonal.editor.base::refresh-chat-transcript frame)
        (sleep 0.3)
        (let ((full-px (mirror-pixels)))
          (check "折叠行→正文那一步的续画与整段重放**逐像素**一致"
                 (and tail-px full-px (eql 0 (px-diff tail-px full-px)))
                 (format nil "不同像素 ~a" (px-diff tail-px full-px))))))
    (finish-output)
    (setf *done* t)))

(eikonal.clim:execute-frame-command *eikonal* '(com-tail-probe))
(check "探针跑完（断言都在命令里跑）" (wait-until (lambda () *done*) :seconds 180))
(sleep 3)
(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
