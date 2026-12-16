;;; check-chat-task-header.lisp --- 对话区上方那条「当前任务」卡片：位置、显隐、内容。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-task-header.lisp
;;;
;;; 用户 2026-12-16：「每次思考的时候，在对话区上方留一个区域显示当前任务，界面整现代化一点」。
;;;
;;; 契约：
;;;   1. 聊天列 rack 的第一个孩子是 CHAT-TASK-HEADER-PANE，在对话区（转录 surface）上面；
;;;      静止（没在跑回合）时它高度为 0，对话区和 rack 顶端齐平。
;;;   2. 有当前任务（模型非空）时它占 +CHAT-TASK-HEADER-HEIGHT+ 一条，对话区整体下移
;;;      同样高度、高度相应减少（rack 总高不变，输入卡片不掉出窗口）。
;;;   3. 卡片能画（redisplay 不报错）；任务没了以后高度回到 0、对话区回到顶端。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)
;; 探针主体跑在 frame 线程里，那里的 *STANDARD-OUTPUT* 不是 stdout —— 统一写这个流。
(defvar *out* *standard-output*)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push name *failed*))
  (format *out* "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output *out*)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)

(defun rect (sheet)
  "窗格的 (x y w h)；y 是它在整幅里的绝对 y（sheet-region 的 y 恒为 0，看不出位置）。"
  (multiple-value-bind (tx ty)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) 0 0)
    (list (round tx) (round ty)
          (round (eikonal.clim:bounding-rectangle-width sheet))
          (round (eikonal.clim:bounding-rectangle-height sheet)))))

(defun probe-body (frame)
  (let* ((rack (eikonal.editor.chat::frame-chat-rack frame))
         (header (eikonal.editor.chat::chat-task-header-pane frame))
         (children (reverse (eikonal.clim:sheet-children rack)))
         (top (first children))
         (transcript (second children))
         (expected (round eikonal.editor.chat::+chat-task-header-height+)))
    (labels ((header-rect () (rect header))
             (transcript-rect () (rect transcript))
             (settle () (sleep 0.05)))
      (let* ((rack-rect (rect rack))
             (idle-header (header-rect))
             (idle-transcript (transcript-rect))
             (idle-bottom (+ (second idle-transcript) (fourth idle-transcript))))
        (check "任务卡窗格在聊天列里、并且是最上面那个孩子"
               (and header (eq top header))
               (format nil "header=~s top=~s" (and header t) (type-of top)))
        (check "对话区紧跟在任务卡下面（第二个孩子不是任务卡）"
               (and transcript (not (eq transcript header))
                    (not (typep transcript 'eikonal.editor.chat::chat-task-header-pane)))
               (format nil "second=~s" (type-of transcript)))
        (check "静止时任务卡高度为 0"
               (and idle-header (zerop (fourth idle-header)))
               (format nil "header=~s" idle-header))
        (check "静止时对话区和 rack 顶端齐平、宽度一样"
               (and idle-transcript rack-rect
                    (= (second idle-transcript) (second rack-rect))
                    (= (third idle-transcript) (third rack-rect)))
               (format nil "transcript=~s rack=~s" idle-transcript rack-rect))
        ;; 让任务卡显示出来（假装回合在跑、有目标 + 待办）
        (let ((eikonal.editor.chat::*chat-task-header-model-override*
                (list :label "进行中的目标"
                      :detail "整理公式间距，顺便把对话区顶上的任务卡做出来"
                      :chip "待办 1/2"
                      :todo-done 1 :todo-total 2)))
          (eikonal.editor.chat::chat-task-header-sync frame)
          (settle)
          (let* ((shown-header (header-rect))
                 (shown-transcript (transcript-rect))
                 (draw-error nil))
            (handler-case
                (eikonal.clim:redisplay-frame-pane frame header :force-p t)
              (error (e) (setf draw-error (format nil "~a" e))))
            (check "有当前任务时任务卡占 +CHAT-TASK-HEADER-HEIGHT+ 那一条、贴着 rack 顶端"
                   (and shown-header (= (fourth shown-header) expected)
                        (= (second shown-header) (second rack-rect)))
                   (format nil "header=~s expected=~d" shown-header expected))
            (check "任务卡宽度等于聊天列宽"
                   (and shown-header (= (third shown-header) (third rack-rect)))
                   (format nil "header=~s rack=~s" shown-header rack-rect))
            (check "对话区下移同样高度、高度相应减少（下缘不动）"
                   (and shown-transcript
                        (= (second shown-transcript) (+ (second idle-transcript) expected))
                        (< (fourth shown-transcript) (fourth idle-transcript))
                        (= (+ (second shown-transcript) (fourth shown-transcript))
                           idle-bottom))
                   (format nil "transcript=~s was=~s" shown-transcript idle-transcript))
            (check "任务卡能画出来（redisplay 不报错）"
                   (null draw-error)
                   draw-error)
            ;; 竖向居中：文字占 [baseline - ascent, baseline + descent]，
            ;; 基线必须落在中点下方 (ascent - descent)/2，而不是只加 ascent/2。
            (let* ((style (eikonal.editor.chat::chat-task-header-detail-style))
                   (y1 8) (y2 42)
                   (center (/ (+ y1 y2) 2.0))
                   (ascent (or (eikonal.clim:text-style-ascent style header) 10))
                   (descent (or (eikonal.clim:text-style-descent style header) 0))
                   (baseline (eikonal.editor.chat::chat-task-header-baseline
                              header style y1 y2))
                   (expected (round (+ center (/ (- ascent descent) 2.0)))))
              (check "任务卡基线按 ascent/descent 居中（不再偏低 descent/2）"
                     (and (= baseline expected)
                          (not (= baseline (round (+ center (/ ascent 2.0))))))
                     (format nil "baseline=~d expected=~d ascent=~d descent=~d"
                             baseline expected ascent descent)))))
        ;; 内容：显示用户输入的任务简本，不是模型实时思考的滚动正文
        (let* ((session (eikonal.editor.chat::frame-chat-session frame))
               (old-state (and session (eikonal.chat:chat-session-state session)))
               (task "把 main_v1.tex 直接转成 eikon 文档并核对")
               (live "先是模型的一大段思考，不停往下滚的一行")
               (model nil))
          (when session
            (eikonal.chat:chat-append-message session :user task)
            (setf (eikonal.chat:chat-session-state session) :running)
            (eikonal.chat:chat-session-note-live-reasoning session live)
            (unwind-protect
                 (setf model (eikonal.editor.chat::chat-task-header-model frame :peek t))
              (eikonal.chat:chat-session-clear-live-reasoning session)
              (setf (eikonal.chat:chat-session-state session) old-state)))
          (check "任务卡正文是用户输入的任务简本，不是实时思考滚动"
                 (and model (equal (getf model :detail) task))
                 (format nil "detail=~s" (and model (getf model :detail)))))
        ;; 任务没了 → 收回去
        (let ((eikonal.editor.chat::*chat-task-header-model-override* nil))
          (eikonal.editor.chat::chat-task-header-sync frame)
          (settle)
          (let ((back-header (header-rect))
                (back-transcript (transcript-rect)))
            (check "任务清掉后任务卡高度回到 0、对话区回到顶端"
                   (and back-header back-transcript
                        (zerop (fourth back-header))
                        (= (second back-transcript) (second idle-transcript))
                        (= (fourth back-transcript) (fourth idle-transcript)))
                   (format nil "header=~s transcript=~s" back-header back-transcript))))))))

(cl:in-package #:eikonal.editor.base)
(eikonal.editor.base:define-internal-command (com-probe-chat-task-header
                                             :command-table eikonal.editor.base:global-table)
    ()
  (handler-case
      (progn (cl-user::probe-body cl-user::*frame*) (setf cl-user::*result* :ok))
    (error (condition)
      (setf cl-user::*result* (list :error (format nil "~a" condition))))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal chat task header probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (check "聊天列 rack 与任务卡窗格已就位"
              (wait-until (lambda ()
                            (and (eikonal.editor.chat::frame-chat-rack *frame*)
                                 (eikonal.editor.chat::chat-task-header-pane *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-chat-task-header))
       (wait-until (lambda () *result*) :seconds 8)
       (check "探针命令没有报错" (eq *result* :ok)
              (format nil "~s" *result*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(when *failed*
  (format *out* "~&@@@ 失败的检查：~{~a~^ | ~}~%" (reverse *failed*)))
(format *out* "~&@@@ CHAT-TASK-HEADER：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output *out*)
(if (zerop *failures*)
    (progn (format *out* "~&@@@ CHAT-TASK-HEADER-OK~%") (uiop:quit 0))
    (progn (format *out* "~&@@@ CHAT-TASK-HEADER-FAILED~%") (uiop:quit 1)))
