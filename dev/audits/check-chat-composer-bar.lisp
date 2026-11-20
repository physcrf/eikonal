;;; 审计：输入卡片收起 / 任务条（目标 / 待办 / 计划）占位。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-composer-bar.lisp
;;;
;;; 验的是「发完一条 → 卡片收起（没有任务就整块消失，有任务原位换成任务条）→
;;; 点动作 / 点条展开 → 回合结束自动放回来」这条用户 2026-11-15 要的链路。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(let* ((root "/tmp/eikonal-chat-composer-bar-audit/")
       (root (uiop:ensure-directory-pathname root))
       (state (merge-pathnames "state/" root)))
  ;; 每次从空状态开始：上一轮留下的会话（可能是 :running 的回合）会让
  ;; new-chat 拒绝换会话，审计于是随机红。产品侧的恢复重置另算，这里先保证
  ;; 审计读到的起点是确定的。
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist state)
  (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring state)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(ignore-errors (eikonal.theme:load-theme :eikonal-chat-dsh))

;;; 带目标 / 计划 / 待办的后端：echo 后端只多一条 STATUS 投影，别的照旧。
(defclass goal-echo-backend (eikonal.chat::echo-chat-backend) ())

(defmethod eikonal.chat:chat-backend-status ((backend goal-echo-backend) session)
  (declare (ignore backend session))
  (list :goal (list :objective "把登录页的按钮改成圆角"
                    :phase :active :activation :armed)
        :plan (list :active t)
        :todos (list (list :content "梳理需求" :status :completed)
                     (list :content "改样式" :status :in-progress))))

;; 只有待办 / 只有计划：任务条的另外两条分支（没有目标就没有动作按钮）。
(defclass todos-only-backend (eikonal.chat::echo-chat-backend) ())
(defmethod eikonal.chat:chat-backend-status ((backend todos-only-backend) session)
  (declare (ignore backend session))
  (list :todos (list (list :content "梳理需求" :status :completed)
                     (list :content "改样式" :status :in-progress))))

(defclass plan-only-backend (eikonal.chat::echo-chat-backend) ())
(defmethod eikonal.chat:chat-backend-status ((backend plan-only-backend) session)
  (declare (ignore backend session))
  (list :plan (list :active t)))

;; 回合能被审计「按暂停」的后端：`chat-input-send` 一起线程就停在 SEND 里，等测试看过
;; 收起的样子再放行 —— 否则 echo 后端瞬间答完，收起状态一眨眼就恢复回去了。
(defclass gated-goal-backend (goal-echo-backend)
  ((open :initform nil :accessor gated-open)))

(defmethod eikonal.chat:chat-backend-send ((backend gated-goal-backend) session prompt
                                           &key on-message)
  (loop until (gated-open backend) do (sleep 0.02))
  (call-next-method backend session prompt :on-message on-message))

(defun composer (frame) (eikonal.editor.base::frame-chat-composer frame))

(defun composer-height (frame)
  (eikonal.clim:bounding-rectangle-height
   (eikonal.clim:sheet-region (composer frame))))

(defun input-height (frame)
  (eikonal.clim:bounding-rectangle-height
   (eikonal.clim:sheet-region (eikonal.editor.base::frame-chat-input frame))))

(defun expanded-input-height ()
  "展开时输入区实际拿到的高度：三行，但不能超过卡片内高（边框 + 上下留白吃掉几像素）。"
  (min (* 3 eikonal.editor.base::*status-pane-height*)
       (- eikonal.editor.base::*chat-input-height*
          (* 2 (1+ eikonal.editor.base::+chat-composer-inset-y+)))))

(defun refresh-task-bar (frame)
  (eikonal.editor.base::refresh-chat-task-bar frame)
  (sleep 0.2))

(defun open-session (frame backend &optional (text "probe"))
  (let ((session (eikonal.chat:make-chat-session)))
    (setf (eikonal.chat:chat-session-backend session) backend)
    (eikonal.chat:chat-append-message session :user text)
    session))

(defun attach (frame session)
  (setf (eikonal.editor.base::frame-chat-session frame) session)
  (eikonal.editor.base::maybe-enable-chat-transcript-surface frame)
  (sleep 0.2))

(defun settle ()
  (sleep 0.25))

(defun wait-until (predicate &key (seconds 5))
  "Poll PREDICATE until it is true; the frame runs on its own thread.

EXECUTE-FRAME-COMMAND from the audit thread only *enqueues* the command; a plain
SLEEP is not a synchronization point (2026-11-21: the tree-page new-chat check
was reading the slot before the frame had run the command, which looked like a
product regression)."
  (loop repeat (round (* seconds 20))
        when (funcall predicate) return t
        do (sleep 0.05)))

(let* ((frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
       (goal-backend (make-instance 'gated-goal-backend))
       (echo-backend (make-instance 'eikonal.chat::echo-chat-backend)))
  (eikonal.clim.sys:make-process
   (lambda () (eikonal.clim:run-frame-top-level frame))
   :name "chat composer bar audit")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  (wait-until (lambda ()
                (member (ignore-errors (eikonal.clim:frame-state frame))
                        '(:enabled :shrunk)))
              :seconds 15)
  (sleep 0.5)
  (unwind-protect
       (let ((eikonal.clim:*application-frame* frame))
         (eikonal.editor.base::set-chat-visible frame t)
         (settle)

         ;; ---- 1. 开局：卡片展开、三行 -------------------------------------
         (attach frame (open-session frame goal-backend))
         (check "开局输入卡片是展开的"
                (eikonal.editor.base::frame-chat-composer-expanded-p frame))
         (check "展开时卡片高 = *chat-input-height*"
                (= (round (composer-height frame))
                   (round eikonal.editor.base::*chat-input-height*))
                (format nil "实测 ~,1f" (composer-height frame)))
         (check "展开时输入区是三行"
                (< (abs (- (input-height frame) (expanded-input-height))) 1.5)
                (format nil "实测 ~,1f，应为 ~,1f"
                        (input-height frame) (expanded-input-height)))

         ;; ---- 2. 发一条：卡片收起，任务条占位 ------------------------------
         (let ((buffer (eikonal.editor.base::frame-chat-input-buffer frame)))
           (eikonal.editor.base::chat-input-set-text buffer "看看这个按钮")
           (eikonal.editor.base::chat-input-send frame))
         (settle)
         (check "发出去之后卡片收起"
                (not (eikonal.editor.base::frame-chat-composer-expanded-p frame)))
         (check "收起后卡片高 = 一行 + 卡片留白"
                (= (round (composer-height frame))
                   (round eikonal.editor.base::+chat-composer-collapsed-height+))
                (format nil "实测 ~,1f" (composer-height frame)))
         (check "有任务时输入区让位（0 行，整个藏起来）"
                (zerop (round (input-height frame)))
                (format nil "实测 ~,1f" (input-height frame)))
         (check "任务条可见（目标 + 待办 + 计划）"
                (eikonal.editor.base::chat-task-bar-visible-p frame)
                (format nil "~s" (eikonal.editor.base::chat-task-bar-model frame)))
         (let ((model (eikonal.editor.base::chat-task-bar-model frame)))
           (check "任务条按目标为主：阶段标签是「进行中的目标」"
                  (equal (getf model :label) "进行中的目标")
                  (format nil "~s" (getf model :label)))
           (check "目标正文进任务条"
                  (equal (getf model :detail) "把登录页的按钮改成圆角")
                  (format nil "~s" (getf model :detail)))
           (check "待办进度照 dsh web 的 2/5 写法"
                  (equal (getf model :todo-chip) "待办 1/2")
                  (format nil "~s" (getf model :todo-chip)))
           (check "计划标记出现"
                  (equal (getf model :plan) "计划")
                  (format nil "~s" (getf model :plan))))
         (check "任务条画出动作按钮（暂停/编辑/清除）"
                (equal (mapcar #'fifth
                               (eikonal.editor.base::chat-composer-task-regions
                                (composer frame)))
                       '(:pause :edit :clear))
                (format nil "~s" (eikonal.editor.base::chat-composer-task-regions
                                  (composer frame))))
         ;; 每个命中区的中心点都该命中它自己那个动作；标签那一段不该命中任何动作。
         (dolist (region (eikonal.editor.base::chat-composer-task-regions (composer frame)))
           (let ((action (fifth region)))
             (check (format nil "动作 ~a 的命中区中心真的命中它" action)
                    (eq (eikonal.editor.base::chat-composer-action-at
                         (composer frame)
                         (round (+ (first region) (third region)) 2)
                         (round (+ (second region) (fourth region)) 2))
                        action))))
         (check "标签那一段不命中任何动作"
                (null (eikonal.editor.base::chat-composer-action-at
                       (composer frame)
                       (+ 30 18)
                       (round (composer-height frame) 2))))

         ;; 量文字要借输入窗格：卡片自己（SPACING-PANE）没有 STREAM-STRING-WIDTH 方法。
         (check "任务条能用输入窗格量出文字宽度（不是量不出来）"
                (let ((width (eikonal.editor.base::chat-task-bar-text-width
                              (eikonal.editor.base::frame-chat-input frame)
                              "进行中的目标")))
                  (and width (plusp width)))
                (format nil "~s"
                        (eikonal.editor.base::chat-task-bar-text-width
                         (eikonal.editor.base::frame-chat-input frame)
                         "进行中的目标")))

         ;; ---- 3. 卡片里真的有任务条的墨（不是只算了不画） -------------------
         (let* ((pane (composer frame))
                (mirror (eikonal.clim:sheet-mirrored-ancestor pane))
                (tr (eikonal.clim:sheet-delta-transformation pane mirror))
                (arr (climi::pattern-array
                      (eikonal.clim.render:image-mirror-image mirror))))
           (multiple-value-bind (x1 y1 x2 y2)
               (eikonal.clim:bounding-rectangle*
                (eikonal.clim:transform-region tr (eikonal.clim:sheet-region pane)))
             (let ((ink 0))
               (loop for y from (floor y1) below (ceiling y2)
                     do (loop for x from (floor x1) below (ceiling x2)
                              do (let ((pixel (aref arr y x)))
                                   (when (< (+ (ldb (byte 8 16) pixel)
                                               (ldb (byte 8 8) pixel)
                                               (ldb (byte 8 0) pixel))
                                            600)
                                     (incf ink)))))
               (check "任务条真的画进了卡片（有墨）" (plusp ink)
                      (format nil "~d 个墨点" ink)))))

         ;; ---- 4. 回合结束：卡片自动放回来（用户 2026-11-15「结束之后恢复完全」）
         (setf (gated-open goal-backend) t)
         (wait-until (lambda ()
                       (eq (eikonal.chat:chat-session-state
                            (eikonal.editor.base::frame-chat-session frame))
                           :idle))
                     :seconds 10)
         (settle)
         (check "回合结束：卡片自动展回三行"
                (and (eikonal.editor.base::frame-chat-composer-expanded-p frame)
                     (= (round (composer-height frame))
                        (round eikonal.editor.base::*chat-input-height*)))
                (format nil "实测 ~,1f" (composer-height frame)))
         (check "回合结束：输入区回到三行"
                (< (abs (- (input-height frame) (expanded-input-height))) 1.5)
                (format nil "实测 ~,1f" (input-height frame)))
         (check "回合结束：焦点回输入框"
                (eq (eikonal.editor.base::focus-target-kind
                     (eikonal.editor.base::focus-target frame))
                    :input))
         (check "回合结束：任务条让位（不再画在卡片里）"
                (not (eikonal.editor.base::chat-task-bar-visible-p frame)))

         ;; ---- 4.1 再收起，点条上非按钮处展开（CHAT-INPUT-START-TYPING） ------
         (eikonal.editor.base::chat-composer-collapse frame)
         (settle)
         (check "再收起：卡片回到一行 + 任务条"
                (and (not (eikonal.editor.base::frame-chat-composer-expanded-p frame))
                     (= (round (composer-height frame))
                        (round eikonal.editor.base::+chat-composer-collapsed-height+))))
         (eikonal.clim:handle-event
          (composer frame)
          (let ((event (make-instance 'eikonal.clim:pointer-button-press-event
                                      :sheet (composer frame) :x 0 :y 0)))
            (setf (slot-value event 'eikonal.clim.internals::sheet-x) (+ 30 18)
                  (slot-value event 'eikonal.clim.internals::sheet-y)
                  (round (composer-height frame) 2))
            event))
         (settle)
         (check "点条上非按钮处：展回三行并聚焦"
                (and (eikonal.editor.base::frame-chat-composer-expanded-p frame)
                     (= (round (composer-height frame))
                        (round eikonal.editor.base::*chat-input-height*))
                     (eq (eikonal.editor.base::focus-target-kind
                          (eikonal.editor.base::focus-target frame))
                         :input)))

         ;; ---- 4.5 只有待办 / 只有计划：另外两条分支 -------------------------
         (flet ((model-of (backend)
                  (let ((session (open-session frame backend "再来一句")))
                    (setf (eikonal.chat:chat-session-backend session) backend)
                    (attach frame session)
                    (setf (eikonal.editor.base::frame-chat-status-cache frame) nil)
                    (eikonal.editor.base::chat-task-bar-model frame))))
           (let ((model (model-of (make-instance 'todos-only-backend))))
             (check "只有待办时：标签「待办」+ 当前条目 + 1/2"
                    (and (equal (getf model :kind) :todos)
                         (equal (getf model :label) "待办")
                         (equal (getf model :detail) "改样式")
                         (equal (getf model :todo-chip) "1/2"))
                    (format nil "~s" model)))
           (let ((model (model-of (make-instance 'plan-only-backend))))
             (check "只有计划时：标签「计划」+ 说明"
                    (and (equal (getf model :kind) :plan)
                         (equal (getf model :label) "计划")
                         (equal (getf model :detail) "下一次请求先出计划"))
                    (format nil "~s" model))
             (check "没有目标时任务条不带动作按钮"
                    (null (eikonal.editor.base::chat-task-bar-actions model)))))

         ;; ---- 4.6 点动作按钮真的走到目标命令（fake 后端会报不支持） ----------
         (let ((session (open-session frame goal-backend "回到目标")))
           (attach frame session)
           (setf (eikonal.editor.base::frame-chat-status-cache frame) nil)
           (eikonal.editor.base::chat-composer-collapse frame)
           (sleep 0.4)
           (let* ((regions (eikonal.editor.base::chat-composer-task-regions
                            (composer frame)))
                  (pause (find :pause regions :key #'fifth))
                  (before (length (eikonal.chat:chat-session-messages session))))
             (if (null pause)
                 (check "任务条上有暂停按钮" nil)
                 (progn
                   ;; 指针事件的 SHEET-X / SHEET-Y（窗格坐标）只有 reader，构造参数是
                   ;; :X / :Y（原生窗口坐标）；审计直接写这两个槽，等价于端口派发时
                   ;; 做完坐标变换之后的样子。
                   (let ((event (make-instance 'eikonal.clim:pointer-button-press-event
                                               :sheet (composer frame) :x 0 :y 0)))
                     (setf (slot-value event 'eikonal.clim.internals::sheet-x)
                           (round (+ (first pause) (third pause)) 2)
                           (slot-value event 'eikonal.clim.internals::sheet-y)
                           (round (+ (second pause) (fourth pause)) 2))
                     (eikonal.clim:handle-event (composer frame) event))
                   (sleep 0.3)
                   (check "点暂停按钮真的执行了目标命令（结果记进会话）"
                          (> (length (eikonal.chat:chat-session-messages session))
                             before)
                          (format nil "消息 ~d → ~d"
                                  before
                                  (length (eikonal.chat:chat-session-messages
                                           session))))))))

         ;; ---- 4.7 有草稿时任务条让位（草稿不能藏进隐形输入框） --------------
         (let ((session (open-session frame goal-backend "带草稿")))
           (attach frame session)
           (setf (eikonal.editor.base::frame-chat-status-cache frame) nil)
           (eikonal.editor.base::chat-composer-collapse frame)
           (sleep 0.3)
           (check "空输入 + 有目标：任务条占位"
                  (eikonal.editor.base::chat-task-bar-visible-p frame))
           (eikonal.editor.base::chat-input-set-text
            (eikonal.editor.base::frame-chat-input-buffer frame)
            "打了一半的话")
           (eikonal.editor.base::refresh-chat-task-bar frame)
           (sleep 0.3)
           (check "有草稿时任务条让位：输入框回到一行、草稿看得见"
                  (and (not (eikonal.editor.base::chat-task-bar-visible-p frame))
                       (< (abs (- (input-height frame)
                                  eikonal.editor.base::*status-pane-height*))
                          1.5))
                  (format nil "输入区 ~,1f px" (input-height frame)))
           (check "草稿没被任务条吞掉"
                  (equal (string-trim '(#\Space #\Newline)
                                      (eikonal.base:buffer-text
                                       (eikonal.editor.base::frame-chat-input-buffer
                                        frame)))
                         "打了一半的话")))

         ;; ---- 5. 没有任务时：收起后整块消失（不是一行输入框） ----------------
         (let ((session (open-session frame echo-backend "没有任务的一句")))
           (attach frame session)
           (eikonal.editor.base::chat-input-focus frame)
           (settle)
           ;; 上一步留下的草稿要清掉：有草稿时卡片会留一行（那是另一条分支）。
           (eikonal.editor.base::chat-input-set-text
            (eikonal.editor.base::frame-chat-input-buffer frame) "")
           (eikonal.editor.base::chat-composer-collapse frame)
           (settle)
           (check "没有目标/待办/计划时不显示任务条"
                  (null (eikonal.editor.base::chat-task-bar-model frame))
                  (format nil "~s" (eikonal.editor.base::chat-task-bar-model frame)))
           (check "没有任务时：收起后整块消失（卡片高 0）"
                  (zerop (round (composer-height frame)))
                  (format nil "实测 ~,1f" (composer-height frame)))
           (check "没有任务时：输入区 0 行"
                  (zerop (round (input-height frame)))
                  (format nil "实测 ~,1f" (input-height frame)))
           (check "没有任务时：焦点交给对话区（字不能打进看不见的窗格）"
                  (eq (eikonal.editor.base::focus-target-kind
                       (eikonal.editor.base::focus-target frame))
                      :transcript))
           (check "没有任务时：点对话区不会把卡片变回来（还是收起）"
                  (not (eikonal.editor.base::frame-chat-composer-expanded-p frame)))))

         ;; ---- 6. 思考时按 Esc：开编辑区，但不能把收起的输入框叫回来 ----------
         ;; 用户 2026-11-19：「思考的时候按 ESC 打开了编辑面板，输入框就会重新出现」。
         ;; 回合在跑时卡片收着、焦点在对话区；Esc 以前走 CHAT-INPUT-FOCUS，把卡片
         ;; 展开回三行。现在只开编辑区，卡片原样收着。
         (let ((backend (make-instance 'gated-goal-backend)))
           (attach frame (open-session frame backend "再想一会儿"))
           (setf (eikonal.editor.base::frame-chat-status-cache frame) nil)
           (eikonal.editor.base::chat-input-focus frame)
           (eikonal.editor.base::chat-input-set-text
            (eikonal.editor.base::frame-chat-input-buffer frame) "再想一会儿")
           (eikonal.editor.base::chat-input-send frame)
           (settle)
           (check "思考时：卡片收着、输入框 0 行"
                  (and (not (eikonal.editor.base::frame-chat-composer-expanded-p frame))
                       (zerop (round (input-height frame))))
                  (format nil "输入区 ~,1f px" (input-height frame)))
           (check "思考时：焦点在对话区"
                  (eq (eikonal.editor.base::focus-target-kind
                       (eikonal.editor.base::focus-target frame))
                      :transcript))
           ;; 统一入口：CHAT-INPUT-FOCUS 只管聚焦、不展开；卡片收着时拒绝（返回 NIL），
           ;; 也不抢焦点。想打字的路走 CHAT-INPUT-START-TYPING（点卡片 / M-方向键）。
           (check "思考时：CHAT-INPUT-FOCUS 拒绝聚焦，也不展开卡片"
                  (and (null (eikonal.editor.base::chat-input-focus frame))
                       (not (eikonal.editor.base::frame-chat-composer-expanded-p frame))
                       (zerop (round (input-height frame)))
                       (eq (eikonal.editor.base::focus-target-kind
                            (eikonal.editor.base::focus-target frame))
                           :transcript))
                  (format nil "卡片高 ~,1f，输入区 ~,1f"
                          (composer-height frame) (input-height frame)))
           (check "想打字的路仍然能展开卡片"
                  (progn (eikonal.editor.base::chat-input-start-typing frame)
                         (settle)
                         (and (eikonal.editor.base::frame-chat-composer-expanded-p frame)
                              (eq (eikonal.editor.base::focus-target-kind
                                   (eikonal.editor.base::focus-target frame))
                                  :input))))
           (check "布局快照：开始打字之后输入框可聚焦"
                  (eikonal.editor.base::chat-layout-input-focusable-p frame)
                  (format nil "~s" (eikonal.editor.base::chat-layout frame)))
           ;; 卡片的展开/收起只有 CHAT-LAYOUT-TRANSITION 一个写口。
           (check "布局转移 :stop-typing 收起卡片"
                  (progn
                    (eikonal.editor.base::chat-layout-transition frame :stop-typing)
                    (not (eikonal.editor.base::frame-chat-composer-expanded-p frame))))
           (check "布局转移 :restore 放回卡片"
                  (progn
                    (eikonal.editor.base::chat-layout-transition frame :restore)
                    (eikonal.editor.base::frame-chat-composer-expanded-p frame)))
           ;; 回到「思考中」的状态，接着验 Esc 的落点。
           (eikonal.editor.base::chat-composer-collapse frame)
           (settle)
           (let ((command (eikonal.editor.base::focus-escape frame)))
             (check "思考时 Esc：落点是开编辑区，不是聚焦输入框"
                    (eq command 'eikonal.editor.base::escape-show-editor-panel)
                    (format nil "~s" command))
             (check "思考时 Esc：编辑区打开"
                    (eikonal.editor.base::frame-editor-visible-p frame))
             (check "思考时 Esc：输入卡片仍收着（没有被叫回来）"
                    (and (not (eikonal.editor.base::frame-chat-composer-expanded-p frame))
                         (zerop (round (input-height frame)))
                         (eikonal.editor.base::chat-task-bar-visible-p frame))
                    (format nil "卡片高 ~,1f，输入区 ~,1f"
                            (composer-height frame) (input-height frame)))
             (check "思考时 Esc：焦点交给编辑区"
                    (eq (eikonal.editor.base::focus-target-kind
                         (eikonal.editor.base::focus-target frame))
                        :editor)))
           ;; 状态只有一个拥有者：兼容谓词与快照必须同源，转移必须幂等。
           (check "布局快照与 CHAT-COMPOSER-INPUT-HIDDEN-P 同源"
                  (eq (eikonal.editor.base::chat-layout-input-hidden
                       (eikonal.editor.base::chat-layout frame))
                      (eikonal.editor.base::chat-composer-input-hidden-p frame)))
           (check "布局快照的 FOCUS 就是 CHAT-INPUT-FOCUSED-P"
                  (eq (eikonal.editor.base::chat-input-focused-p frame)
                      (eq (eikonal.editor.base::chat-layout-focus
                           (eikonal.editor.base::chat-layout frame))
                          :input)))
           (check "布局转移 :show-editor 幂等（编辑区已经开着）"
                  (progn
                    (eikonal.editor.base::chat-layout-transition frame :show-editor)
                    (eikonal.editor.base::frame-editor-visible-p frame)))
           ;; 布局快照：Esc 那个判断现在来自 CHAT-LAYOUT-INPUT-FOCUSABLE-P，
           ;; 审计直接看快照，不靠命令返回值反推。
           (check "布局快照：思考时输入框不可聚焦"
                  (not (eikonal.editor.base::chat-layout-input-focusable-p frame)))
           (check "布局快照：卡片收着 + 输入 0 行 + 焦点在编辑区"
                  (let ((layout (eikonal.editor.base::chat-layout frame)))
                    (and (eikonal.editor.base::chat-layout-visible layout)
                         (not (eikonal.editor.base::chat-layout-composer-expanded layout))
                         (eikonal.editor.base::chat-layout-input-hidden layout)
                         (eq (eikonal.editor.base::chat-layout-focus layout) :editor)
                         (eikonal.editor.base::chat-layout-editor-visible layout)))
                  (format nil "~s" (eikonal.editor.base::chat-layout frame)))
           ;; 放行这一回合：frame 退出时不能还挂着一个阻塞在 SEND 里的回合线程。
           (setf (gated-open backend) t)
           (wait-until (lambda ()
                         (eq (eikonal.chat:chat-session-state
                              (eikonal.editor.base::frame-chat-session frame))
                             :idle))
                       :seconds 10)
           (settle))


         ;; ---- 7. 当前页面是 tree document 时 new-chat 也要开新对话 ------------
         ;; 用户 2026-11-19：「执行了 new-chat，没有出现新的对话窗口」——当时编辑区
         ;; 是一份 `.md` 树文档，EDITOR-PAGE-BUFFER 是 NIL，命令原就此打住（提示还被
         ;; M-x 的「命令名」覆盖掉）。锚点改走 FRAME-CHAT-ANCHOR：tree 文档按自己的
         ;; 路径算。
         (let* ((subdir (merge-pathnames
                         (format nil "tree-page-~a/" (random 1000000))
                         (uiop:temporary-directory)))
                (path (merge-pathnames "notes.md" subdir)))
           (ensure-directories-exist path)
           (with-open-file (out path :direction :output :if-exists :supersede
                                   :external-format :utf-8)
             (write-string "# hi~%" out))
           (unwind-protect
                (let* ((document (eikonal.base:make-tree-document :path path))
                       (session (eikonal.base:make-document-session
                                 document :backend :tree))
                       (pane (eikonal.editor.base::editor-window frame)))
                  (eikonal.editor.base::install-main-document-surface
                   frame pane session)
                  (settle)
                  ;; 用**全新的锚点目录** + 一个未登记的 echo session 作为 before：
                  ;; NEW-CHAT-SESSION 会关掉锚点的当前后端；前面几段的 gated 后端
                  ;; 还可能挂着一个阻塞的回合，关它会卡住命令（10s 超时）。
                  ;; 这里要测的是「tree 页面锚点 + new-chat」，不是后端拆解。
                  (let ((anchor (eikonal.chat:chat-anchor-for-path path :file)))
                    (setf (eikonal.editor.base::frame-chat-session frame)
                          (eikonal.chat::make-chat-session
                           :anchor anchor :backend echo-backend)))
                  (check "当前页面是 tree document 时 EDITOR-PAGE-BUFFER 是 NIL"
                         (null (eikonal.editor.base::editor-page-buffer frame)))
                  (check "FRAME-CHAT-ANCHOR 从 tree 文档的路径算出锚点"
                         (equal (eikonal.editor.base::frame-chat-anchor frame)
                                (eikonal.chat:chat-anchor-for-path path :file))
                         (format nil "~s"
                                 (eikonal.editor.base::frame-chat-anchor frame)))
                  (let ((before (eikonal.editor.base::frame-chat-session frame)))
                    ;; 直接调命令体，不走 execute-frame-command：后者只入队，
                    ;; 而这个审计要验的是「tree 页面锚点 + NEW-CHAT-SESSION」，
                    ;; 不是事件循环（事件路径由 chat-* 其它审计覆盖）。2026-11-21：
                    ;; 在 self-hosting 的嵌套 quick 里入队路径会因 frame 忙而超时，
                    ;; 表现为「new-chat 没换会话」的假红。
                    (eikonal.editor.base::editor-call-on-frame
                     frame
                     (lambda ()
                       (let ((eikonal.clim:*application-frame* frame))
                         (eikonal.editor.base::com-new-chat)))
                     ;; quick 是并行跑的（默认 8 个 SBCL）；10s 在负载下会误报。
                     :seconds 30)
                    (wait-until (lambda ()
                                  (not (eq (eikonal.editor.base::frame-chat-session
                                            frame)
                                           before)))
                                :seconds 20)
                    (let ((after (eikonal.editor.base::frame-chat-session frame)))
                      (check "tree 文档上 new-chat 真的换了会话"
                             (and after (not (eq after before)))
                             (format nil "~s -> ~s"
                                     (and before (eikonal.chat:chat-session-id before))
                                     (and after (eikonal.chat:chat-session-id after))))
                      (check "新会话还在同一个工作区"
                             (equal (eikonal.chat:chat-session-anchor after)
                                    (eikonal.chat:chat-anchor-for-path path :file))
                             (format nil "~s"
                                     (eikonal.chat:chat-session-anchor after))))))
             (ignore-errors (uiop:delete-directory-tree subdir :validate t))))


    (ignore-errors (eikonal.clim:frame-exit frame))))

(report-audit :label "输入卡片收起 / 任务条")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-COMPOSER-BAR-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-COMPOSER-BAR-FAILED~%") (uiop:quit 1)))
