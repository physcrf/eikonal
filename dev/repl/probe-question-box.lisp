;;; 模型问人时那个**面板上的选择框**的活窗口探针：真开一个编辑器窗口，摆一问，看框真的
;;; 画出来没有、↑/↓ 真的挪高亮没有、回车真的把高亮那一项交回去没有。
;;;
;;;   sbcl --non-interactive --load probe-question-box.lisp
;;;   # 或者不想占屏幕：SDL_VIDEODRIVER=offscreen DISPLAY=:0 sbcl --non-interactive --load …
;;;
;;; 为什么要有它：无窗审计（DEV/AUDITS/CHECK-CHAT-QUESTIONS.LISP）验的是那个框的**状态机**
;;; 与每一行文本（纯函数），碰不到「真画在面板上」与「真按键能读进来」这两件事。这里
;;; 不用模型、不用网络、不用 dsh：直接造一份 ask_user_question 形状的请求，请 frame 线程
;;; 真的跑 COM-ANSWER-USER-QUESTION（它会停在选择框上读键），再从脚本这边送 ↓ / ↑ / 回车。
;;; 真连模型的那一趟在 CHECK-LIVE-CHAT-DSH-QUESTION.LISP。
;;;
;;; 它检查这几件事：框摆出来了（pending 上有 CHOICE、两个选项、默认高亮第一个）、面板墨迹
;;; 比没有框时多（真画出来了）、↓ 高亮到第二项、↑ 回到第一项、回车交回的答案是第一个、
;;; 交完框收起来了、也没算成取消。第 2 节改走回合线程真路子（ANSWER-USER-QUESTIONS）：
;;; 等答案期间「正停在面板上等用户回答」的记号立起来、答完放下 —— 停滞看门狗读它，免得
;;; 把有界的等人误报成卡住。最后抓一张 `/tmp/eikonal-question-box.ppm` 留着看。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
;; 探针会登记会话、往会话里写一条问题卡片 —— 落盘指到临时目录，别丢进用户真实的
;; ~/.eikonal.d/（本机是个坚果云同步目录）。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-question-box-probe/")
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

;;; ---------------------------------------------------------------------------
;;; 开窗 + 送键 / 抓图的小工具
;;; ---------------------------------------------------------------------------

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "question box probe")

(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)))
       (format nil "~s" *eikonal*))
(sleep 3)

(defun find-editor-text-pane (&optional (frame *eikonal*))
  "FRAME 里的编辑文本窗格（聊天输入框那块不算，见 CHAT.LISP 的 MAKE-CHAT-INPUT-PANE）。"
  (let ((found nil))
    (eikonal.clim:map-over-sheets
     (lambda (s)
       (when (and (typep s 'eikonal.editor.base::text-pane)
                  (not (eq s (eikonal.editor.base::frame-chat-input frame))))
         (setf found s)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defun push-key (char &optional (modifier-state 0))
  "送一个带字符的真实按键事件（回车之类）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-editor-text-pane) :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-key-name (name)
  "送一个**只有键名、没有字符**的真实按键事件（方向键就长这样）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-editor-text-pane) :x 0 :y 0
                  :modifier-state 0
                  :key-name name)))

(defun mirror-image (frame)
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.clim.render:image-mirror-image mirror))))

(defun write-ppm (image path)
  (let ((array (climi::pattern-array image))
        (w (climi::pattern-width image))
        (h (climi::pattern-height image)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (flet ((put (string)
               (map nil (lambda (c) (write-byte (char-code c) out)) string)))
        (put (format nil "P6~%~a ~a~%255~%" w h))
        (dotimes (y h)
          (dotimes (x w)
            (let ((pixel (aref array y x)))
              (write-byte (ldb (byte 8 16) pixel) out)
              (write-byte (ldb (byte 8 8) pixel) out)
              (write-byte (ldb (byte 8 0) pixel) out))))))
    path))

(defun dark-pixel-count (image)
  "整幅镜像里「不白」的像素数：面板上多出来的那个框会让它变大。"
  (let ((array (climi::pattern-array image))
        (w (climi::pattern-width image))
        (h (climi::pattern-height image))
        (n 0))
    (dotimes (y h)
      (dotimes (x w)
        (let* ((pixel (aref array y x))
               (r (ldb (byte 8 16) pixel))
               (g (ldb (byte 8 8) pixel))
               (b (ldb (byte 8 0) pixel)))
          (unless (and (> r 240) (> g 240) (> b 240))
            (incf n)))))
    n))

(defun box-record (frame)
  "面板上选择框那一条输出记录（QUESTIONS.LISP 的 *CHAT-QUESTION-CHOICE-RECORDS*）。"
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

;;; ---------------------------------------------------------------------------
;;; 摆一问，请 frame 线程真的去问，再从这儿送键
;;; ---------------------------------------------------------------------------

(defparameter *frame* *eikonal*)
(defparameter *request*
  (list :questions
        (vector (list :id "lunch" :question "午饭吃什么？"
                      :options (vector (list :label "面" :description "汤面")
                                       (list :label "饭"))
                      :multi-select nil))))
(defparameter *pending* nil)

(let ((session (eikonal.editor.base::frame-chat-session *frame*)))
  (unless session
    (setf session (eikonal.chat:make-chat-session)
          (eikonal.editor.base::frame-chat-session *frame*) session))
  ;; 先量一次「没有框」时的墨迹。
  (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-chat-refresh))
  (sleep 1)
  (let ((before (and (mirror-image *frame*) (dark-pixel-count (mirror-image *frame*)))))
    (setf *pending* (eikonal.editor.base::%make-pending-question *request*))
    (setf (eikonal.editor.base::frame-user-question *frame*) *pending*)
    ;; 会排队，由 frame 线程接走 —— 然后它停在 READ-QUESTION-CHOICE 里读键。
    (eikonal.clim:execute-frame-command *frame*
                                        '(eikonal.editor.base::com-answer-user-question))
    (sleep 1.5)
    (let* ((choice (eikonal.editor.base::pending-question-choice *pending*))
           (after (and (mirror-image *frame*) (dark-pixel-count (mirror-image *frame*)))))
      (when (mirror-image *frame*)
        (write-ppm (mirror-image *frame*) "/tmp/eikonal-question-box.ppm")
        (format t "~&@@@ 选择框截图 -> /tmp/eikonal-question-box.ppm~%"))
      (check "选择框摆出来了（pending 上有 CHOICE，两个选项，默认高亮第一个）"
             (and choice
                  (equal (eikonal.editor.base::question-choice-labels choice) '("面" "饭"))
                  (zerop (eikonal.editor.base::question-choice-index choice))
                  (not (eikonal.editor.base::question-choice-custom-selected-p choice)))
             (format nil "~s" (and choice (eikonal.editor.base::question-choice-labels choice))))
      (check "面板上真多出了东西（墨迹比没有框时多）"
             (and before after (> after before))
             (format nil "before=~a after=~a" before after))
      (check "框记录抠出来的文本：顶上是问题本身，选项跟在它后面"
             (let* ((record (box-record *frame*))
                    (text (and record (output-record-strings record)))
                    (question-at (and text (search "午饭吃什么？" text)))
                    (option-at (and text (search "▸ 1. 面" text))))
               (and question-at option-at (< question-at option-at)))))))

;; ↓：高亮挪到第二个（饭）
(push-key-name :down)
(sleep 0.6)
(check "↓ 之后高亮在第二项"
       (= 1 (eikonal.editor.base::question-choice-index
             (eikonal.editor.base::pending-question-choice *pending*)))
       (format nil "~s" (eikonal.editor.base::pending-question-choice *pending*)))

;; ↑：挪回第一个（面）
(push-key-name :up)
(sleep 0.6)
(check "↑ 之后高亮回到第一项"
       (zerop (eikonal.editor.base::question-choice-index
               (eikonal.editor.base::pending-question-choice *pending*)))
       (format nil "~s" (eikonal.editor.base::pending-question-choice *pending*)))

;; 回车：交答案
(push-key #\Return)
(wait-until (lambda () (eikonal.editor.base::pending-question-answer *pending*)) :seconds 10)
(let ((answer (eikonal.editor.base::pending-question-answer *pending*)))
  (check "回车之后答案回来了，选中的是「面」"
         (and answer (search "面" (format nil "~s" answer)))
         (format nil "~s" answer))
  (check "框收起来了（CHOICE 清空）"
         (null (eikonal.editor.base::pending-question-choice *pending*))))
(sleep 1)
(check "没有取消"
       (not (eikonal.editor.base::pending-question-cancelled-p *pending*)))

;; 收起 frame 那一问，别把它留在那儿。
(setf (eikonal.editor.base::frame-user-question *frame*) nil)
(eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-chat-refresh))
(sleep 0.5)

;;; ---------------------------------------------------------------------------
;;; 2. 走回合线程那一半（ANSWER-USER-QUESTIONS）：等人记号立起来 / 放下去
;;;
;;; 第 1 节是手动摆 pending 再请 frame 线程问；这一节改走真路子 —— 回合线程调
;;; ANSWER-USER-QUESTIONS，由它把记号立起来、给 frame 排队、轮询等答案。停滞看门狗读
;;; 的就是这个记号（见 WATCHDOG.LISP）：人在想的时候不该被误报成卡住。
;;; ---------------------------------------------------------------------------

(defparameter *awaiting-answer* :没跑完)

(let ((session (eikonal.editor.base::frame-chat-session *frame*)))
  (setf (gethash session eikonal.editor.base::*chat-session-frames*) *frame*)
  (check "开问之前等人记号是干净的"
         (null (eikonal.chat:chat-session-awaiting-user-p session)))
  (let ((thread (bt:make-thread
                 (lambda ()
                   (setf *awaiting-answer*
                         (eikonal.editor.base::answer-user-questions
                          *request* session))))))
    (check "回合线程等答案时，等人记号立起来了"
           (wait-until (lambda () (eikonal.chat:chat-session-awaiting-user-p session))
                       :seconds 10))
    (check "这一问确实摆在了 frame 上（pending 有值）"
           (not (null (eikonal.editor.base::frame-user-question *frame*))))
    ;; 回车交答案（默认高亮第一项「面」）。
    (push-key #\Return)
    (bt:join-thread thread)
    (check "答完之后等人记号放下了"
           (null (eikonal.chat:chat-session-awaiting-user-p session)))
    (check "答案交回来了（选中的是「面」）"
           (and *awaiting-answer*
                (search "面" (format nil "~s" *awaiting-answer*)))
           (format nil "~s" *awaiting-answer*))))

;; 收起 frame 那一问，别把它留在那儿。
(setf (eikonal.editor.base::frame-user-question *frame*) nil)

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ PROBE-DONE~%" *checks* *failures*)
(finish-output)
(uiop:quit 0)
