;;; transaction.lisp --- FM1.1 事务形态：focus-plan / journal / with-focus-transition。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 唯一入口是 WITH-FOCUS-TRANSITION。BEGIN/COMMIT/ABORT 是内部实现；命令层不得
;;; 直接调。非局部退出（error/throw/return-from）必须 abort/undo；commit/abort
;;; 第二次调用报 INVALID-FOCUS-STATE，不静默成功。
;;;
;;; FM1.1 的宿主是离屏 FOCUS-FRAME；真 GUI frame 在 FM1.3 复用同样的槽与方法。

(cl:in-package #:eikonal.focus)

;;; ---------------------------------------------------------------------------
;;; 0. 计数（微基准/热路径断言用；不是行为开关）
;;; ---------------------------------------------------------------------------
(defvar *focus-transition-count* 0
  "创建的 focus-transition 数；每键移动应当为 0。")
(defvar *focus-plan-count* 0
  "创建的 focus-plan 数；每键移动应当为 0。")
(defvar *cursor-delta-count* 0
  "创建的 cursor-delta 数。")
(defvar *damage-count* 0
  "damage-between 产生的 damage-rect 数。")

;;; ---------------------------------------------------------------------------
;;; 1. 离屏宿主 frame
;;; ---------------------------------------------------------------------------

(defclass focus-frame ()
  (;; Public readers see the leaf binding cache; the internal installer is the
   ;; only writer.  The manager's active path remains the context authority.
   (binding-stack    :initform '()   :reader frame-binding-stack
                                      :writer %install-frame-bindings)
   (focus-generation :initform 0     :accessor frame-focus-generation)
   (focus-state      :initform :active :reader %frame-focus-state
                                    :writer %set-frame-focus-state)
   (visibility       :initform :visible :reader %frame-visibility
                                    :writer %set-frame-visibility)
   (transition-in-flight :initform nil :accessor frame-transition-in-flight)
   (transition-queue :initform '()   :accessor frame-transition-queue)
   (draining         :initform nil   :accessor %frame-draining)
   (last-transition  :initform nil   :accessor frame-last-transition)
   (cursors          :initform (make-hash-table :test #'equal)
                     :reader %frame-cursors)
   (port-focus       :initform nil   :accessor %frame-port-focus)
   (damage-log       :initform '()   :accessor %frame-damage-log)
   (ime-log          :initform '()   :accessor %frame-ime-log)
   (overlay-log      :initform '()   :accessor %frame-overlay-log)
   (scroll-log       :initform '()   :accessor %frame-scroll-log)
   (trace            :initform '()   :accessor frame-trace))
  (:documentation
   "FM1.1 的离屏 frame：binding 栈、generation、队列、可观测日志。
真 frame 继承它（或转发同样的方法），paint/IME 由子类覆盖 %FRAME-* 钩子。" ))

(defun make-focus-frame (&key (focus-state :active))
  (let ((frame (make-instance 'focus-frame)))
    (handle-frame-focus frame focus-state)
    frame))

(defun focus-frame-p (object)
  (typep object 'focus-frame))

(defmethod current-binding ((frame focus-frame))
  (first (frame-binding-stack frame)))

(defmethod frame-focus-state ((frame focus-frame))
  (%frame-focus-state frame))

(defmethod frame-visibility ((frame focus-frame))
  (%frame-visibility frame))

(defmethod (setf frame-visibility) (value (frame focus-frame))
  (check-type value (member :visible :obscured :minimized :hidden))
  (%set-frame-visibility value frame)
  value)

(defmethod handle-frame-focus ((frame focus-frame) state)
  "OS/WM 焦点唯一入口：只改状态，不搬 binding、不重放整帧。"
  (check-type state (member :active :inactive))
  (%set-frame-focus-state state frame)
  state)

(defun frame-accepts-key-p (frame)
  "只有 focus-active 且 visible 的 frame 收键盘（F4.4）。"
  (and (eq (frame-focus-state frame) :active)
       (eq (frame-visibility frame) :visible)))

;;; cursor registry：frame 只持弱索引式登记；owner 仍是 view/session。
(defun register-cursor (frame cursor)
  (check-type frame focus-frame)
  (check-type cursor cursor)
  (setf (gethash (cursor-id cursor) (%frame-cursors frame)) cursor)
  cursor)

(defun unregister-cursor (frame cursor-or-id)
  (check-type frame focus-frame)
  (let ((id (if (cursor-p cursor-or-id) (cursor-id cursor-or-id) cursor-or-id)))
    (remhash id (%frame-cursors frame))
    id))

(defun find-cursor (frame cursor-id)
  (check-type frame focus-frame)
  (gethash cursor-id (%frame-cursors frame)))

(defun cursor-active-p (frame cursor)
  "CURSOR 是不是 FRAME 当前 binding 的 cursor（活动 cursor 唯一）。"
  (let ((binding (current-binding frame)))
    (and binding (eq cursor (binding-cursor binding)))))

;;; ---------------------------------------------------------------------------
;;; 2. 快照与栈操作
;;; ---------------------------------------------------------------------------

(defun %snapshot-binding (binding)
  (when binding
    (let ((cursor (binding-cursor binding)))
      (make-binding-snapshot
       :kind (binding-kind binding)
       :context-id (binding-context-id binding)
       :cursor-id (and cursor (cursor-id cursor))
       :location (and cursor (cursor-location cursor))
       :pane (binding-pane binding)
       :event-target (binding-event-target binding)
       :command-table (binding-command-table binding)
       :generation (binding-generation binding)
       ;; UC2：计划 from/to 也带 cursor 状态；恢复时写回同一个 live cursor。
       :anchor (and cursor (cursor-anchor cursor))
       :selection-active-p (and cursor (cursor-selection-active-p cursor))
       :goal (and cursor (typep cursor 'text-cursor)
                  (text-cursor-goal cursor))
       :marks (and cursor (copy-list (cursor-marks cursor)))))))

(defun %restore-binding-cursor-state (cursor snapshot)
  "把 SNAPSHOT 的选区/goal 写回 live CURSOR；位置仍由 context/路径恢复。

UC2：选区与 goal 是 cursor 状态，binding 快照是它们的事务边界；location 不在这里
写回（排队中的旧快照不应把 caret 挪回旧位置，位置恢复走 manager context）。"
  (when cursor
    (setf (cursor-anchor cursor) (binding-snapshot-anchor snapshot)
          (cursor-selection-active-p cursor)
          (and (binding-snapshot-selection-active-p snapshot) t)
          (cursor-marks cursor) (copy-list (binding-snapshot-marks snapshot)))
    (when (typep cursor 'text-cursor)
      (setf (text-cursor-goal cursor) (binding-snapshot-goal snapshot))))
  cursor)

(defun %binding-from-snapshot (frame snapshot)
  (let* ((cursor-id (binding-snapshot-cursor-id snapshot))
         (cursor (and cursor-id (find-cursor frame cursor-id))))
    (unless cursor
      (restart-case (error 'cursor-detached :cursor cursor-id)
        (continue-with-old-binding () nil)))
    (when cursor
      (%restore-binding-cursor-state cursor snapshot)
      (make-instance 'binding
                     :kind (binding-snapshot-kind snapshot)
                     :context-id (binding-snapshot-context-id snapshot)
                     :cursor cursor
                     :pane (binding-snapshot-pane snapshot)
                     :event-target (binding-snapshot-event-target snapshot)
                     :command-table (binding-snapshot-command-table snapshot)
                     :generation (binding-snapshot-generation snapshot)
                     :anchor (binding-snapshot-anchor snapshot)
                     :selection-active-p
                     (binding-snapshot-selection-active-p snapshot)
                     :goal (binding-snapshot-goal snapshot)
                     :marks (copy-list (binding-snapshot-marks snapshot))))))

(defun %stack-operation-for (frame to reason)
  "根据 from/to 与 reason 决定 modal 栈操作；nested enter/exit 不走这里。

TO 为 NIL 的 :modal-pop 是「关掉最上层」：栈里还有下层时只 POP，不能把整个
binding 栈清空（问题框叠在编辑器上时关问题框要回到编辑器，而不是回到无焦点）。"
  (cond
    ((null to)
     (if (and (eq reason :modal-pop)
              (> (length (frame-binding-stack frame)) 1))
         :pop
         :clear))
    ((eq reason :modal-push) :push)
    ((eq reason :modal-pop) :pop)
    (t :replace)))

(defun %switch-binding (frame to stack-operation)
  "应用 binding 栈变化；返回 undo thunk。TO 是快照（或 NIL）。"
  (let ((before (frame-binding-stack frame))
        (binding (and to (%binding-from-snapshot frame to))))
    (when (and binding (eq stack-operation :pop))
      ;; modal pop 的目标必须是恢复后的栈顶；不然就是状态机半开。
      (let ((rest (rest before)))
        (unless (and rest
                     (eq (binding-snapshot-cursor-id to)
                         (cursor-id (binding-cursor (first rest)))))
          (error 'invalid-focus-state :operation :modal-pop))))
    (ecase stack-operation
      (:clear
       (%install-frame-bindings '() frame))
      (:push
       (%install-frame-bindings (cons binding before) frame))
      (:pop
       (%install-frame-bindings (rest before) frame))
      (:replace
       (%install-frame-bindings
        (if before
            (cons binding (rest before))
            (list binding))
        frame)))
    (lambda () (%install-frame-bindings before frame))))

;;; ---------------------------------------------------------------------------
;;; 3. 效果钩子（真 frame 覆盖；FM1.1 记录到日志，便于断言）
;;; ---------------------------------------------------------------------------
;;;
;;; 每个钩子返回 undo thunk；apply-focus-plan 把它写进 journal。钩子不做不可回滚
;;; 的副作用（C27）：真实 IME/sheet 操作在 FM1.2 里也必须先记录再执行。

(defgeneric %frame-ime-apply (frame effect))
(defgeneric %frame-port-focus-apply (frame target))
(defgeneric %frame-damage-apply (frame damage))
(defgeneric %frame-scroll-apply (frame scroll))
(defgeneric %frame-ime-position-apply (frame location))
(defgeneric %frame-overlay-apply (frame overlays))

(defmethod %frame-ime-apply ((frame focus-frame) effect)
  (let ((before (%frame-ime-log frame)))
    (when effect
      (push effect (%frame-ime-log frame)))
    (lambda () (setf (%frame-ime-log frame) before))))

(defmethod %frame-port-focus-apply ((frame focus-frame) target)
  (let ((before (%frame-port-focus frame)))
    (setf (%frame-port-focus frame) target)
    (lambda () (setf (%frame-port-focus frame) before))))

(defmethod %frame-damage-apply ((frame focus-frame) damage)
  (let ((before (%frame-damage-log frame)))
    (when damage
      (setf (%frame-damage-log frame)
            (append damage (%frame-damage-log frame))))
    (lambda () (setf (%frame-damage-log frame) before))))

(defmethod %frame-scroll-apply ((frame focus-frame) scroll)
  (let ((before (%frame-scroll-log frame)))
    (when scroll
      (push scroll (%frame-scroll-log frame)))
    (lambda () (setf (%frame-scroll-log frame) before))))

(defmethod %frame-ime-position-apply ((frame focus-frame) location)
  (let ((before (%frame-ime-log frame)))
    (when location
      (push (list :position location) (%frame-ime-log frame)))
    (lambda () (setf (%frame-ime-log frame) before))))

(defmethod %frame-overlay-apply ((frame focus-frame) overlays)
  (let ((before (%frame-overlay-log frame)))
    (when overlays
      (push overlays (%frame-overlay-log frame)))
    (lambda () (setf (%frame-overlay-log frame) before))))

;;; ---------------------------------------------------------------------------
;;; 4. transition 生命周期
;;; ---------------------------------------------------------------------------

(defun %make-transition (frame to reason generation stack-operation
                         damage effects ime scroll overlays)
  (let* ((from (%snapshot-binding (current-binding frame)))
         (plan (make-focus-plan
                :from from
                :to to
                :reason reason
                :generation generation
                :stack-operation stack-operation
                :cursor-change (list :from (and from (binding-snapshot-cursor-id from))
                                     :to (and to (binding-snapshot-cursor-id to)))
                :damage damage
                :effects effects
                :ime ime
                :scroll scroll
                :overlays overlays)))
    (incf *focus-plan-count*)
    (incf *focus-transition-count*)
    (make-instance 'focus-transition
                   :plan plan
                   :generation generation
                   :frame frame)))

(defun %invalid-operation (operation transition)
  (restart-case
      (error 'invalid-focus-state :operation operation :transition transition)
    (continue-with-old-binding ()
      transition)))

(defun %call-step (transition label thunk)
  (let ((undo (funcall thunk)))
    (push (cons label undo) (transition-journal transition))
    undo))

(defun apply-focus-plan (transition)
  "按固定顺序执行 PLAN 并写 journal。失败时由调用方 ABORT 逆序 undo。"
  (unless (eq (transition-status transition) :pending)
    (%invalid-operation :apply transition))
  (let* ((frame (%transition-frame transition))
         (plan (transition-plan transition)))
    (flet ((run-step (label thunk)
             (%call-step transition label thunk)))
      (run-step "ime-close"
            (lambda () (%frame-ime-apply frame (focus-plan-ime plan))))
      (run-step "binding"
            (lambda () (%switch-binding frame
                                        (focus-plan-to plan)
                                        (focus-plan-stack-operation plan))))
      (run-step "port-focus"
            (lambda () (%frame-port-focus-apply
                        frame
                        (let ((to (focus-plan-to plan)))
                          (and to (binding-snapshot-event-target to))))))
      (run-step "damage"
            (lambda () (%frame-damage-apply frame (focus-plan-damage plan))))
      (run-step "scroll"
            (lambda () (%frame-scroll-apply frame (focus-plan-scroll plan))))
      (run-step "ime-position"
            (lambda () (%frame-ime-position-apply
                        frame
                        (let ((to (focus-plan-to plan)))
                          (and to (binding-snapshot-location to))))))
      (run-step "overlays"
            (lambda () (%frame-overlay-apply frame (focus-plan-overlays plan)))))
    transition))

(defun commit-focus-transition (transition)
  "提交：generation +1、记 last-transition/trace。第二次调用报 INVALID-FOCUS-STATE。"
  (unless (eq (transition-status transition) :pending)
    (%invalid-operation :commit transition))
  (let ((frame (%transition-frame transition)))
    (setf (slot-value transition 'status) :committed)
    (incf (frame-focus-generation frame))
    (push (list :committed (transition-plan transition)) (frame-trace frame))
    (setf (frame-last-transition frame) transition)
    (setf (frame-transition-in-flight frame) nil)
    transition))

(defun abort-focus-transition (transition)
  "abort：逆序 undo journal；状态 :aborted。第二次调用报 INVALID-FOCUS-STATE。"
  (unless (eq (transition-status transition) :pending)
    (%invalid-operation :abort transition))
  (let ((frame (%transition-frame transition)))
    (dolist (entry (transition-journal transition))
      (let ((undo (cdr entry)))
        (when undo
          ;; swallow-ok: abort cleanup is best-effort; failure must not block abort
          (ignore-errors (funcall undo)))))
    (setf (transition-journal transition) nil)
    (setf (slot-value transition 'status) :aborted)
    (push (list :aborted (transition-plan transition)) (frame-trace frame))
    (setf (frame-transition-in-flight frame) nil)
    transition))

(defun %drain-transition-queue (frame)
  (unless (%frame-draining frame)
    (setf (%frame-draining frame) t)
    (unwind-protect
         (loop while (frame-transition-queue frame)
               for thunk = (pop (frame-transition-queue frame))
               do (funcall thunk))
      (setf (%frame-draining frame) nil))))

(defun call-with-focus-transition (frame to thunk &key reason (queue-p t)
                                                damage effects ime scroll overlays
                                                stack-operation)
  (cond
    ((frame-transition-in-flight frame)
     (if queue-p
         (progn
           (push (lambda ()
                   (call-with-focus-transition frame to thunk :reason reason
                                               :queue-p nil :damage damage
                                               :effects effects :ime ime
                                               :scroll scroll :overlays overlays
                                               :stack-operation stack-operation))
                 (frame-transition-queue frame))
           nil)
         (restart-case (error 'invalid-focus-state :operation :nested-transition)
           (queue-transition ()
             (push (lambda ()
                     (call-with-focus-transition frame to thunk :reason reason
                                                 :queue-p nil :damage damage
                                                 :effects effects :ime ime
                                                 :scroll scroll :overlays overlays
                                                 :stack-operation stack-operation))
                   (frame-transition-queue frame))
             nil)
           (continue-with-old-binding () nil))))
    (t
     (let* ((generation (frame-focus-generation frame))
            (operation (or stack-operation
                           (%stack-operation-for frame to reason)))
            (transition (%make-transition frame to reason generation operation
                                          damage effects ime scroll overlays)))
       (setf (frame-transition-in-flight frame) transition)
       (unwind-protect
            (progn
              (let ((result (funcall thunk)))
                (apply-focus-plan transition)
                (commit-focus-transition transition)
                result))
         (when (eq (transition-status transition) :pending)
           (abort-focus-transition transition))
         (setf (frame-transition-in-flight frame) nil)
         (%drain-transition-queue frame))))))

(defmacro with-focus-transition ((frame to &key reason (queue-p t)
                                        damage effects ime scroll overlays
                                        stack-operation)
                                 &body body)
  "唯一事务入口：begin -> body -> apply plan -> commit；非局部退出 abort/undo。

TO 是 binding 快照（或 NIL，表示清空 binding）。BODY 只做“算计划”的纯工作；
真正的副作用在 apply-focus-plan 里按固定顺序执行并写 journal。"
  `(call-with-focus-transition ,frame ,to (lambda () ,@body)
                               :reason ,reason :queue-p ,queue-p
                               :damage ,damage :effects ,effects
                               :ime ,ime :scroll ,scroll
                               :overlays ,overlays
                               :stack-operation ,stack-operation))

(defun activate-binding (frame cursor &key (kind :editor) pane event-target
                                        command-table reason (queue-p t)
                                        stack-operation damage effects ime
                                        scroll overlays)
  "把 CURSOR 激活成 FRAME 的 binding（快照进 transition，不存 live alias）。"
  (check-type frame focus-frame)
  (check-type cursor cursor)
  (register-cursor frame cursor)
  (let ((to (make-binding-snapshot :kind kind
                                   :cursor-id (cursor-id cursor)
                                   :location (cursor-location cursor)
                                   :pane pane
                                   :event-target event-target
                                   :command-table command-table
                                   :generation (frame-focus-generation frame)
                                   ;; UC2：新叶子快照也带 cursor 状态；否则
                                   ;; %RESTORE-BINDING-CURSOR-STATE 会把刚设好的
                                   ;; 选区/goal 当 NIL 清掉。
                                   :anchor (cursor-anchor cursor)
                                   :selection-active-p
                                   (cursor-selection-active-p cursor)
                                   :goal (and (typep cursor 'text-cursor)
                                              (text-cursor-goal cursor))
                                   :marks (copy-list (cursor-marks cursor)))))
    (with-focus-transition (frame to :reason (or reason :command)
                                  :queue-p queue-p
                                  :stack-operation stack-operation
                                  :damage damage :effects effects :ime ime
                                  :scroll scroll :overlays overlays))
    (frame-last-transition frame)))

(defun deactivate-binding (frame &key (reason :modal-pop) (queue-p t))
  "内部 convenience：等价于 (to nil) 的 transition；不导出给命令层。"
  (with-focus-transition (frame nil :reason reason :queue-p queue-p))
  (frame-last-transition frame))

;;; ---------------------------------------------------------------------------
;;; 5. generation 与异步回调
;;; ---------------------------------------------------------------------------

(defun generation-current-p (frame generation)
  (= (check-generation generation) (frame-focus-generation frame)))

(defun ensure-current-generation (frame generation)
  "异步回调入口：generation 不匹配就报 STALE-GENERATION 并给 restart。
匹配返回 T；restart 的值原样返回（continue -> NIL，cancel -> :CANCELLED）。"
  (if (generation-current-p frame generation)
      t
      (restart-case
          (error 'stale-generation :expected (frame-focus-generation frame)
                                   :actual generation)
        (continue-with-old-binding () nil)
        (cancel-async-session () :cancelled))))
