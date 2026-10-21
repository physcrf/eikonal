;;; 选择框 ↑/↓ 的**重画代价**：摆一段够长的对话与一问，量一下挪高亮要多久，并证明它
;;; **不再整段重放对话面板**（只重画框那一条输出记录）。
;;;
;;;   sbcl --non-interactive --load probe-question-choice-redraw.lisp
;;;   # 不占屏幕：SDL_VIDEODRIVER=offscreen DISPLAY=:0 sbcl --non-interactive --load …
;;;
;;; 为什么要有它：无窗审计（DEV/AUDITS/CHECK-CHAT-QUESTIONS.LISP）验的是选择框的**状态机**
;;; 与每一行文本（纯函数），碰不到「真按键挪高亮要付多少重画代价」这件事。这里真开一个
;;; 窗口、真摆一问，把面板的重画函数与框的局部重画函数各包一层计数：
;;;
;;;   * 修之前：每按一下 ↑/↓ 都调一次 DISPLAY-CHAT-TRANSCRIPT（整段重放），会话一长就卡；
;;;   * 修之后：应当是 0 次整段重放，只 REDISPLAY 框那一条记录（`REFRESH-QUESTION-CHOICE`）。
;;;
;;; 除了计数，这里还把框那条输出记录里的文本抠出来核对：↓ 之后高亮行真的变成第二项、
;;; 第一项的说明行真的没了（说明行是跟着高亮走的），↑ 之后又回来 —— 证明局部重画真的
;;; 把新内容画进去了，不是「计数变了、画面没动」。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-question-choice-redraw-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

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
;;; 重画计数：整段重放几次、框局部重画几次
;;; ---------------------------------------------------------------------------

(defparameter *transcript-replays* 0
  "显示函数 DISPLAY-CHAT-TRANSCRIPT 被调了几次（每次都是一遍整段重放）。")
(defparameter *transcript-seconds* 0.0
  "这些整段重放一共花了多少秒。")
(defparameter *choice-redraws* 0
  "REFRESH-QUESTION-CHOICE 被调了几次（每次只重画框那一条记录）。")
(defparameter *choice-seconds* 0.0
  "这些局部重画一共花了多少秒。")
(defparameter *refresh-seconds* 0.0
  "REFRESH-CHAT-TRANSCRIPT（整段重放，含最后那一下重画）一共花了多少秒 —— 这是改之前
每按一下方向键要付的真正代价，用来和 *CHOICE-SECONDS* 对着看。")

(let ((original (fdefinition 'eikonal.editor.base::refresh-chat-transcript)))
  (setf (fdefinition 'eikonal.editor.base::refresh-chat-transcript)
        (lambda (frame)
          (let ((start (get-internal-real-time)))
            (unwind-protect
                 (funcall original frame)
              (incf *refresh-seconds*
                    (/ (- (get-internal-real-time) start)
                       (float internal-time-units-per-second))))))))

(let ((original (fdefinition 'eikonal.editor.base::display-chat-transcript)))
  (setf (fdefinition 'eikonal.editor.base::display-chat-transcript)
        (lambda (frame pane)
          (incf *transcript-replays*)
          (let ((start (get-internal-real-time)))
            (unwind-protect
                 (funcall original frame pane)
              (incf *transcript-seconds*
                    (/ (- (get-internal-real-time) start)
                       (float internal-time-units-per-second))))))))

(let ((original (fdefinition 'eikonal.editor.base::refresh-question-choice)))
  (setf (fdefinition 'eikonal.editor.base::refresh-question-choice)
        (lambda (frame)
          (incf *choice-redraws*)
          (let ((start (get-internal-real-time)))
            (unwind-protect
                 (funcall original frame)
              (incf *choice-seconds*
                    (/ (- (get-internal-real-time) start)
                       (float internal-time-units-per-second))))))))

;;; ---------------------------------------------------------------------------
;;; 开窗 + 送键
;;; ---------------------------------------------------------------------------

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "question choice redraw probe")

(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)))
       (format nil "~s" *eikonal*))
(sleep 3)

(defun find-editor-text-pane (&optional (frame *eikonal*))
  (let ((found nil))
    (eikonal.clim:map-over-sheets
     (lambda (s)
       (when (and (typep s 'eikonal.editor.base::text-pane)
                  (not (eq s (eikonal.editor.base::frame-chat-input frame))))
         (setf found s)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defun push-key-name (name)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-editor-text-pane) :x 0 :y 0
                  :modifier-state 0
                  :key-name name)))

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (image-snapshot (eikonal.clim.render:image-mirror-image mirror)))))

(defun box-record (frame)
  (gethash (eikonal.editor.base::frame-chat-transcript frame)
           eikonal.editor.base::*chat-question-choice-records*))

(defun output-record-strings (record)
  "把 RECORD 这棵树里的文本按顺序拼起来（只认文本记录，别的子记录跳过）。"
  (let ((out (make-string-output-stream)))
    (labels ((walk (r)
               (when (eikonal.clim:text-displayed-output-record-p r)
                 (write-string (eikonal.clim:text-displayed-output-record-string r) out))
               (map nil #'walk (eikonal.clim:output-record-children r))))
      (walk record))
    (get-output-stream-string out)))

(defun image-snapshot (image)
  "把当前镜像拷成一份独立的数组：`IMAGE-MIRROR-IMAGE` 给的是**活的**缓冲，直接存两个引用
  去比就是自己跟自己比（实测差 0 个像素），必须先拍下来。"
  (let ((array (climi::pattern-array image))
        (w (climi::pattern-width image))
        (h (climi::pattern-height image)))
    (let ((copy (make-array (list h w) :element-type (array-element-type array))))
      (dotimes (y h)
        (dotimes (x w)
          (setf (aref copy y x) (aref array y x))))
      copy)))

(defun image-diff-count (a b)
  "两份快照里有多少像素不一样（同一个窗口，尺寸一样）。"
  (let ((h (array-dimension a 0))
        (w (array-dimension a 1))
        (n 0))
    (dotimes (y h)
      (dotimes (x w)
        (unless (= (aref a y x) (aref b y x))
          (incf n))))
    n))

;;; ---------------------------------------------------------------------------
;;; 摆一段够长的对话，再摆一问
;;; ---------------------------------------------------------------------------

(defparameter *frame* *eikonal*)
(defparameter *seed-messages* 100)
(defparameter *seed-chars* 2000)

(let ((session (eikonal.editor.base::frame-chat-session *frame*)))
  (unless session
    (setf session (eikonal.chat:make-chat-session)
          (eikonal.editor.base::frame-chat-session *frame*) session))
  (dotimes (i *seed-messages*)
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "第~d条：~a" (1+ i)
             (with-output-to-string (s)
               (dotimes (j *seed-chars*) (princ #\中 s))))))
  (format t "~&@@@ 对话种子：~d 条 / 约 ~d 字~%"
          (length (eikonal.chat:chat-session-messages session))
          (* *seed-messages* *seed-chars*)))

(defparameter *request*
  (list :questions
        (vector (list :id "lunch" :question "午饭吃什么？"
                      :options (vector (list :label "面" :description "汤面")
                                       (list :label "饭"))
                      :multi-select nil))))
(defparameter *pending* nil)

;; 先量一遍**整段重放**要多久（含最后那一下重画）：这就是改之前每按一下 ↑/↓ 都要付的钱。
(let ((seconds-before *refresh-seconds*))
  (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-chat-refresh))
  (wait-tightly (lambda () (> *refresh-seconds* seconds-before)) :seconds 300)
  (sleep 0.5)
  (format t "~&@@@ 整段重放一次（含重画）：~,1fMS（这次会话就是方向键原来每按一下要重放的量）~%"
          (* 1000 (- *refresh-seconds* seconds-before))))

(progn
  (setf *pending* (eikonal.editor.base::%make-pending-question *request*))
  (setf (eikonal.editor.base::frame-user-question *frame*) *pending*)
  (eikonal.clim:execute-frame-command *frame*
                                      '(eikonal.editor.base::com-answer-user-question))
  ;; 等到框**真画出来**（CHOICE 一设就有了，但记录要等那一遍整段重画才建）。
  (wait-tightly (lambda ()
                  (let ((text (and (box-record *frame*)
                                   (output-record-strings (box-record *frame*)))))
                    (and text (search "▸ 1. 面" text))))
                :seconds 300)
  (check "选择框摆出来了"
         (eikonal.editor.base::pending-question-choice *pending*)))

(let ((text (and (box-record *frame*) (output-record-strings (box-record *frame*)))))
  (check "框记录抠出来的文本：默认高亮第一项、带着第一项的说明行"
         (and text (search "▸ 1. 面" text) (search "汤面" text))
         (format nil "~s" text)))

;;; ---------------------------------------------------------------------------
;;; 量 4 次 ↓：不该有整段重放，只该局部重画框
;;; ---------------------------------------------------------------------------

(defparameter *arrow-samples* 4)
(defparameter *last-image* nil)
(format t "~&@@@ 量 ↓ ~d 次（每次都是「挪高亮 + 重画」一趟）~%" *arrow-samples*)
(dotimes (i *arrow-samples*)
  (let* ((index (mod (1+ i) 3))
         (expected (if (< index 2)
                       (format nil "▸ ~d. ~a" (1+ index) (nth index '("面" "饭")))
                       "▸ 自己写…"))
         (replays-before *transcript-replays*)
         (seconds-before *transcript-seconds*)
         (redraws-before *choice-redraws*)
         (choice-seconds-before *choice-seconds*)
         (start (get-internal-real-time)))
    (push-key-name :down)
    ;; 等**高亮真的画进记录里**：框局部重画是同步的，但这是在另一个线程上发生的，
    ;; 计数一变就读可能读到重画到一半的那条记录（清空了还没填回去）。
    (wait-tightly (lambda ()
                    (let ((text (and (box-record *frame*)
                                     (output-record-strings (box-record *frame*)))))
                      (and text (search expected text)))))
    (let ((ms (/ (- (get-internal-real-time) start)
                 (/ internal-time-units-per-second 1000.0)))
          (text (and (box-record *frame*)
                     (output-record-strings (box-record *frame*)))))
      (sleep 0.2)
      (format t "~&@@@ ↓ 第~d次：整趟 ~,1fMS（整段重放 ~d 次 / ~,1fMS；框局部重画 ~d 次 / ~,1fMS）~%"
              (1+ i) ms
              (- *transcript-replays* replays-before)
              (* 1000 (- *transcript-seconds* seconds-before))
              (- *choice-redraws* redraws-before)
              (* 1000 (- *choice-seconds* choice-seconds-before)))
      (check (format nil "↓ 第~d次：没有整段重放" (1+ i))
             (= *transcript-replays* replays-before)
             (format nil "replays +~d" (- *transcript-replays* replays-before)))
      (check (format nil "↓ 第~d次：只重画了框那一条记录" (1+ i))
             (> *choice-redraws* redraws-before))
      (check (format nil "↓ 第~d次：框里高亮真的挪到了第~d行（~a）" (1+ i) (1+ index) expected)
             (and text (search expected text))
             (format nil "~s" text))
      (setf *last-image* (mirror-image *frame*)))))

;; 停在第二项（没有说明行）；↑ 回第一项（说明行回来）。抓两张镜像对一下像素，
;; 看这次局部重画是不是真的画到了镜头上（整幅镜像的绝对墨迹数在这台机器上不可信，
;; 见 DEV/README 第 7 节；「变了没有」仍作数）。
(let ((before *last-image*))
  (push-key-name :up)
  (wait-tightly (lambda () (search "▸ 1. 面" (output-record-strings (box-record *frame*)))))
  (sleep 0.3)
  (let* ((text (output-record-strings (box-record *frame*)))
         (after (mirror-image *frame*)))
    (check "↑ 之后：高亮回到第一项、说明行也回来了"
           (and (search "▸ 1. 面" text) (search "汤面" text))
           (format nil "~s" text))
    (check "↑ 之后镜像上确实有像素变了（局部重画画到了屏幕上）"
           (and before after (> (image-diff-count before after) 0))
           (format nil "变了 ~a 个像素" (and before after (image-diff-count before after))))))

;; 把窗口收了。
(setf (eikonal.editor.base::frame-user-question *frame*) nil)
(eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-chat-refresh))
(sleep 0.5)

(format t "~&@@@ 框局部重画：~d 次，平均 ~,1fMS/次（含重画）；整段重放：~d 次~%"
        *choice-redraws*
        (if (plusp *choice-redraws*)
            (/ (* 1000 *choice-seconds*) *choice-redraws*)
            0)
        *transcript-replays*)
(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ PROBE-DONE~%" *checks* *failures*)
(finish-output)
(uiop:quit 0)
