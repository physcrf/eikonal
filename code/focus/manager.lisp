;;; manager.lisp --- FM2：全局焦点管理器（context registry + modal stack + history）。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 问题：只保存“当前链”的单一栈不够——兄弟 pane 的保存位置会丢，窗口切换和
;;; modal 进入混在一个栈里会让 back 和 Esc 互相污染，树变了以后旧栈项会指向
;;; 已销毁的 pane。这里把三件事拆开：
;;;
;;;   * CONTEXT REGISTRY：每个 frame/pane/level 一条 FOCUS-CONTEXT，按 id 存；
;;;     保存位置是该 context 的不可变 location/selection 快照。
;;;   * MODAL STACK：当前 active path 上的 modal/command 层级，LIFO，只给 enter/leave。
;;;   * HISTORY：activate 过的 context 的有界回退/前进环，只给 back/forward。
;;;
;;; 不变量（FM2 §1）：
;;;   1. 任意时刻恰好一个 ACTIVE-ID；只有它能是 port focus 的 event-target。
;;;   2. 栈/历史项只存快照（cursor-id + location + revision + selection），
;;;      不存 live cursor 别名；恢复时按 revision 校验并夹取。
;;;   3. 窗口/pane 切换是 ACTIVATE；进入下一级是 ENTER，退出是 LEAVE；
;;;      BACK/FORWARD 只走 history，Esc 只弹 modal level。
;;;   4. 关闭/销毁 context 必须 SYNC-TREE：清 registry、修 parent/children、
;;;      active 落到最近合法祖先/兄弟，不留悬空 id。
;;;   5. 所有切换走 CALL-WITH-FOCUS-MANAGER-TRANSITION：generation 单调、失败回滚
;;;      journal（含 live cursor 状态）、重复 enter/leave 幂等。
;;;
;;; 纯层：不依赖 CLIM；cursor 通过 :cursor-resolver 解析（GUI 传 frame 的
;;; find-cursor，测试传闭包）。真 GUI frame 的接入见 FOCUS-MANAGER-FROM-FRAME。

(cl:in-package #:eikonal.focus)

;;; ---------------------------------------------------------------------------
;;; 1. 数据模型
;;; ---------------------------------------------------------------------------
;;;
;;; CONTEXT 的身份是 ID（:read-only T），其余槽是该 context 的保存快照。槽只在
;;; 事务里写：activate/leave 前后调 FOCUS-SNAPSHOT-ACTIVE / FOCUS-RESTORE-CONTEXT。

(defstruct (focus-context
            (:constructor make-focus-context
                (&key id kind parent-id (children '()) key modal-anchor base-path
                      (lifetime :persistent) (generation 0)
                      cursor-id location selection selection-active-p
                      focus-state event-target
                      command-table binding-kind owner goal capabilities
                      ime-policy pointer-policy)))
  "一个可聚焦身份（frame / pane / scope / modal）的保存位置。

FM4 F4.1：KEY 是稳定 scope/modal-key；MODAL-ANCHOR/BASE-PATH 只在 modal 上有；
LIFETIME 区分 persistent（frame/pane/modal）与 ephemeral（scope，可剪枝）。
旧槽保留为快照存储，FOCUS-CONTEXT-STATE 把它们投影成 FOCUS-STATE。"
  (id nil :read-only t)
  (kind :pane :read-only t)
  (parent-id nil)
  (children '())
  (key nil)                      ; scope-key / modal-key（稳定身份，不是对象引用）
  (modal-anchor nil)
  (base-path nil)                ; push-modal 时的 focus-path 快照
  (lifetime :persistent)         ; :persistent / :ephemeral
  (generation 0)
  (cursor-id nil)
  (location nil)
  (selection nil)                ; (anchor . marks) 快照
  ;; UC2：选区的活动标志是 cursor 状态的一部分，不能从 (consp selection) 反推；
  ;; ANCHOR 在但用户已清掉活动选区时，快照必须保持“失活”。
  (selection-active-p nil)
  (focus-state nil)              ; 子环境声明的不透明快照
  (event-target nil)             ; 键盘事件目标 pane/stream（port focus 单写者读它）
  (command-table nil)
  (binding-kind nil)
  (goal nil)
  (owner nil)
  ;; FM4 F4.5：沿 active path 合成的策略声明；NIL = 不声明，继承下层。
  (capabilities nil)
  (ime-policy nil)
  (pointer-policy nil))

(defclass focus-manager ()
  ((contexts :initform (make-hash-table :test #'eq) :reader %focus-manager-contexts)
   (root-ids :initform '() :accessor focus-manager-root-ids)
   ;; FM4 F4.1：稳定 key -> context-id；重复 key 是注册错误。
   (keys :initform (make-hash-table :test #'equalp) :reader %focus-manager-keys)
   (active-id :initform nil :accessor focus-manager-active-id)
   (active-path :initform '() :accessor focus-manager-active-path) ; root -> active
   (history :initform (make-array 0 :adjustable t :fill-pointer 0)
            :reader %focus-manager-history)
   (history-index :initform 0 :accessor focus-manager-history-index)
   (history-limit :initarg :history-limit :initform 64
                  :accessor focus-manager-history-limit)
   (generation :initform 0 :accessor focus-manager-generation)
   (transition-in-flight :initform nil :accessor focus-manager-transition-in-flight)
   (queue :initform '() :accessor %focus-manager-queue)
   (last-transition :initform nil :accessor focus-manager-last-transition)
   (last-plan :initform nil :accessor focus-manager-last-plan)
   (pending-repair :initform nil :accessor focus-manager-pending-repair)
   (fallback-id :initform nil :accessor %focus-manager-fallback-id)
   (cursor-resolver :initarg :cursor-resolver :initform nil
                    :accessor focus-manager-cursor-resolver))
  (:documentation
   "全局焦点注册表：context 树 + modal LIFO + 有界 history；只有一个 active。"))

(defun focus-manager-p (object)
  (typep object 'focus-manager))

(defun make-focus-manager (&key (history-limit 64) cursor-resolver)
  (check-type history-limit (integer 1 *))
  (make-instance 'focus-manager
                 :history-limit history-limit
                 :cursor-resolver cursor-resolver))

(defun focus-manager-modal-stack (manager)
  "从 active-path 派生的 modal/command 子序列（top 在前）。

F4.7：不再单独存一份 modal-stack；active-path 是唯一状态。"
  (check-type manager focus-manager)
  (nreverse
   (loop for id in (focus-manager-active-path manager)
         for context = (focus-manager-context manager id)
         when (and context
                   (member (focus-context-kind context) '(:modal :command)))
           collect id)))

(defun focus-manager-context (manager id)
  (check-type manager focus-manager)
  (gethash id (%focus-manager-contexts manager)))

(defun focus-manager-context-count (manager)
  (check-type manager focus-manager)
  (hash-table-count (%focus-manager-contexts manager)))

(defun focus-manager-contexts (manager)
  "context 的只读视图：返回 (values id context) 的列表（按 id 排序不了，稳定顺序）。"
  (check-type manager focus-manager)
  (let (result)
    (maphash (lambda (id context)
               (push (cons id context) result))
             (%focus-manager-contexts manager))
    (nreverse result)))

(defun focus-manager-history (manager)
  "history 的不可变视图，最旧 -> 最新。"
  (check-type manager focus-manager)
  (coerce (%focus-manager-history manager) 'list))

(defun focus-active-context (manager)
  "当前 active context；空 manager NIL。"
  (and (focus-manager-active-id manager)
       (focus-manager-context manager (focus-manager-active-id manager))))

;;; ---------------------------------------------------------------------------
;;; 1b. FM4 F4.1：context state 投影与 active path 快照
;;; ---------------------------------------------------------------------------

(defun focus-context-state (context)
  "把 CONTEXT 的保存槽投影成不可变 FOCUS-STATE 快照。

旧槽（cursor-id/location/selection/focus-state/...）仍是 registry 的存储；
FOCUS-STATE 是读出的值对象，供 path/plan/trace 使用。"
  (check-type context focus-context)
  (let ((selection (focus-context-selection context))
        (location (focus-context-location context)))
    (make-focus-state
     :cursor-id (focus-context-cursor-id context)
     :location location
     :anchor (and (consp selection) (car selection))
     :selection-active-p (focus-context-selection-active-p context)
     :goal (focus-context-goal context)
     :marks (and (consp selection) (copy-list (cdr selection)))
     :capabilities (focus-context-capabilities context)
     :command-table (focus-context-command-table context)
     :event-target (focus-context-event-target context)
     :ime-policy (focus-context-ime-policy context)
     :revision (or (and location (location-revision location)) 0)
     :projection-state (focus-context-focus-state context))))

(defun focus-manager-path (manager)
  "当前 active path 的不可变快照（ids + active + generation + 每层 state）。"
  (check-type manager focus-manager)
  (let ((ids (copy-list (focus-manager-active-path manager))))
    (make-focus-path
     :context-ids ids
     :active-id (focus-manager-active-id manager)
     :generation (focus-manager-generation manager)
     :states (mapcar (lambda (id)
                       (let ((context (focus-manager-context manager id)))
                         (and context (focus-context-state context))))
                     ids))))

;;; ---------------------------------------------------------------------------
;;; 2. 注册/树/路径
;;; ---------------------------------------------------------------------------

(defun focus-register-context (manager context)
  "把 CONTEXT 放进 registry，并按 PARENT-ID 接进树；同一 id 重复注册报错。"
  (check-type manager focus-manager)
  (check-type context focus-context)
  (let ((id (focus-context-id context)))
    (unless id
      (error 'focus-error :message "focus-context 必须有 id"))
    (when (focus-manager-context manager id)
      (error 'focus-error
             :message (format nil "focus-context ~s 已注册" id)))
    (let ((key (focus-context-key context)))
      (when key
        (let ((existing (gethash key (%focus-manager-keys manager))))
          (when (and existing (not (eq existing id)))
            (error 'focus-error
                   :message (format nil "focus-context key ~s 已被 ~s 使用"
                                    key existing)))
          (setf (gethash key (%focus-manager-keys manager)) id))))
    (setf (gethash id (%focus-manager-contexts manager)) context)
    (let ((parent-id (focus-context-parent-id context)))
      (cond
        ((null parent-id)
         (pushnew id (focus-manager-root-ids manager) :test #'eq))
        ((focus-manager-context manager parent-id)
         (let ((parent (focus-manager-context manager parent-id)))
           (pushnew id (focus-context-children parent) :test #'eq)))
        (t
         ;; 悬空 parent：先保留 parent-id，SYNC-TREE 会把它提升为 root。
         nil)))
    context))

(defun %focus-unregister-one (manager id)
  "只摘这一条（不递归、不改 active）；返回摘掉的 context。"
  (let ((context (focus-manager-context manager id)))
    (when context
      (let ((parent-id (focus-context-parent-id context)))
        (when parent-id
          (let ((parent (focus-manager-context manager parent-id)))
            (when parent
              (setf (focus-context-children parent)
                    (remove id (focus-context-children parent) :test #'eq))))))
      (setf (focus-manager-root-ids manager)
            (remove id (focus-manager-root-ids manager) :test #'eq))
      (let ((key (focus-context-key context)))
        (when (and key (eq (gethash key (%focus-manager-keys manager)) id))
          (remhash key (%focus-manager-keys manager))))
      (remhash id (%focus-manager-contexts manager)))
    context))

(defun focus-unregister-context (manager id &key (recursive t))
  "从 registry 摘掉 ID（默认连同 children）。active 被摘时记 fallback，由
FOCUS-SYNC-TREE 落地。返回 T/NIL。"
  (check-type manager focus-manager)
  (let ((context (focus-manager-context manager id)))
    (when context
      (when recursive
        (dolist (child (copy-list (focus-context-children context)))
          (focus-unregister-context manager child :recursive t)))
      (when (eq (focus-manager-active-id manager) id)
        (setf (%focus-manager-fallback-id manager)
              (%focus-fallback-candidate manager context)))
      (%focus-unregister-one manager id)
      t)))

(defun focus-find-context-by-key (manager key)
  "按稳定 scope/modal KEY 找 context；没有返回 NIL。"
  (check-type manager focus-manager)
  (let ((id (gethash key (%focus-manager-keys manager))))
    (and id (focus-manager-context manager id))))

(defun focus-context= (a b)
  "context 的相等语义：同 id/kind/key 且 state 快照相等（不是对象 EQ）。"
  (and (eq (focus-context-id a) (focus-context-id b))
       (eq (focus-context-kind a) (focus-context-kind b))
       (equal (focus-context-key a) (focus-context-key b))
       (focus-state= (focus-context-state a) (focus-context-state b))))

(defun focus-prune-ephemeral (manager)
  "剪掉不在 active path 上的 :EPHEMERAL context（F4.1）。

Persistent frame/pane/modal 保留；active path 上的 ephemeral（当前叶子/祖先）
保留。返回被剪掉的 id 列表（root -> leaf 顺序）。"
  (check-type manager focus-manager)
  (let ((active (focus-manager-active-path manager))
        (doomed '()))
    (dolist (pair (focus-manager-contexts manager))
      (let ((id (car pair))
            (context (cdr pair)))
        (when (and (eq (focus-context-lifetime context) :ephemeral)
                   (not (member id active :test #'eq)))
          (push id doomed))))
    (let ((removed '()))
      (dolist (id (nreverse doomed))
        (when (focus-manager-context manager id)
          (when (focus-unregister-context manager id :recursive t)
            (push id removed))))
      (nreverse removed))))

(defun %focus-fallback-candidate (manager context)
  "active 被销毁时的落点：parent -> 最近 sibling -> root。"
  (let* ((id (focus-context-id context))
         (parent-id (focus-context-parent-id context))
         (parent (and parent-id (focus-manager-context manager parent-id))))
    (or (and parent parent-id)
        (and parent
             (let ((sibling
                     (find-if-not (lambda (child) (eq child id))
                                  (focus-context-children parent))))
               sibling))
        (find-if-not (lambda (root) (eq root id))
                     (focus-manager-root-ids manager)))))

(defun focus-context-path (manager id)
  "从 root 到 ID 的 id 列表；ID 不在 registry 报 UNKNOWN-FOCUS-CONTEXT。
parent 链断裂时返回从断点祖先开始的路径（断点自身是 root 化后的祖先）。"
  (let ((context (focus-manager-context manager id)))
    (unless context
      (error 'unknown-focus-context :id id))
    (let ((path '())
          (seen '()))
      (loop while context
            for current-id = (focus-context-id context)
            do (when (member current-id seen :test #'eq)
                 (error 'invalid-focus-state :operation :context-cycle))
               (push current-id seen)
               (push current-id path)
               (setf context
                     (let ((parent-id (focus-context-parent-id context)))
                       (and parent-id
                            (focus-manager-context manager parent-id)))))
      ;; PUSH 出来已是 root -> id。
      path)))

;;; ---------------------------------------------------------------------------
;;; 3. 快照/恢复
;;; ---------------------------------------------------------------------------

(defun %focus-resolve-cursor (manager cursor-id)
  (let ((resolver (focus-manager-cursor-resolver manager)))
    (and resolver cursor-id (funcall resolver cursor-id))))

(defun %focus-snapshot-context (manager context)
  "把 CONTEXT 的 live cursor 位置/选区/活动标志/goal/子环境快照写回 context 槽。

UC2：SELECTION-ACTIVE-P 单独存；不再用 (consp selection) 反推（anchor 可能在
但活动选区已清除）。"
  (when context
    (let ((cursor (%focus-resolve-cursor manager
                                         (focus-context-cursor-id context))))
      (when cursor
        (setf (focus-context-location context) (cursor-location cursor))
        (setf (focus-context-selection context)
              (and (or (cursor-anchor cursor) (cursor-marks cursor))
                   (cons (cursor-anchor cursor)
                         (copy-list (cursor-marks cursor)))))
        (setf (focus-context-selection-active-p context)
              (cursor-selection-active-p cursor))
        (when (typep cursor 'text-cursor)
          (setf (focus-context-goal context) (text-cursor-goal cursor)))
        (let ((location (cursor-location cursor)))
          (when location
            (setf (focus-context-focus-state context)
                  (navigable-focus-state
                   (location-navigable location)
                   (location-position location))))))))
  context)

(defun focus-snapshot-active (manager)
  "把 active context 的 live cursor 位置/选区/子环境快照写回 context 槽。
不改变 live cursor；没有 resolver 或 cursor 时保留旧快照。"
  (check-type manager focus-manager)
  (let ((context (focus-active-context manager)))
    (%focus-snapshot-context manager context)
    context))

(defun %focus-restore-location (context location)
  "按 revision/子环境快照恢复 LOCATION；非法/越界时夹取到合法位置。"
  (let* ((navigable (location-navigable location))
         (position (location-position location))
         (revision (and navigable (navigable-revision navigable))))
    (when navigable
      (multiple-value-bind (restored-position new-state)
          (navigable-restore-focus-state navigable
                                         (focus-context-focus-state context))
        (cond
          (restored-position
           (setf (focus-context-focus-state context) new-state)
           (return-from %focus-restore-location
             (make-location :navigable navigable
                            :position restored-position
                            :revision (or revision 0))))
          (t
           ;; 子环境快照失效（公式被删/重排、表格没了）：把位置夹回合法范围，
           ;; 再从根 navigable 重新派生 scope（FM2 D7）。公式的 view-state 不在
           ;; manager 手里，派生不到 formula 时自然退回 document/table。
           (let* ((root (navigable-document navigable))
                  (clamped (navigable-clamp-position navigable position))
                  (derived (if (and root (not (eq root navigable)))
                               (navigable-at root clamped)
                               navigable)))
             (return-from %focus-restore-location
               (make-location :navigable derived
                              :position clamped
                              ;; swallow-ok: revision is optional metadata; missing revision falls back
                              :revision (or (ignore-errors
                                              (navigable-revision derived))
                                            revision 0))))))))
    (make-location :navigable nil :position position
                   :revision (location-revision location))))

(defun focus-restore-context (manager id &key cursor)
  "把 ID 的保存快照恢复到 live cursor（CURSOR 或 resolver 解析）；返回 context。"
  (check-type manager focus-manager)
  (let ((context (focus-manager-context manager id)))
    (unless context
      (error 'unknown-focus-context :id id))
    (let ((cursor (or cursor
                      (%focus-resolve-cursor manager
                                             (focus-context-cursor-id context)))))
      (when cursor
        (let ((location (focus-context-location context)))
          (when location
            (let ((restored (%focus-restore-location context location)))
              (setf (focus-context-location context) restored)
              (setf (cursor-location cursor) restored))))
        (let ((selection (focus-context-selection context)))
          ;; UC2：快照没有选区就清掉 cursor 的 anchor/marks；否则恢复模态前
          ;; 的失活状态会带着旧 anchor，下一次 set-caret 又把它当活动选区。
          (if (consp selection)
              (setf (cursor-anchor cursor) (car selection)
                    (cursor-marks cursor) (copy-list (cdr selection)))
              (setf (cursor-anchor cursor) nil
                    (cursor-marks cursor) nil))
          ;; 活动标志独立恢复；anchor 在但快照是失活时不要误开选区。
          (setf (cursor-selection-active-p cursor)
                (and (focus-context-selection-active-p context) t)))
        (when (typep cursor 'text-cursor)
          (setf (text-cursor-goal cursor) (focus-context-goal context)))))
    context))

;;; ---------------------------------------------------------------------------
;;; 4. 事务壳：journal + generation + 队列
;;; ---------------------------------------------------------------------------
;;;
;;; 与 FOCUS-FRAME 的 WITH-FOCUS-TRANSITION 同形：入队重放；失败恢复 manager 槽
;;; 和 live cursor 位置（restore 已经写过 cursor，所以必须先拍 cursor 快照）。

(defstruct (%focus-manager-snapshot (:constructor %make-manager-snapshot))
  contexts root-ids active-id active-path history history-index
  generation fallback-id last-transition last-plan pending-repair cursor-states)

(defun %focus-copy-contexts (manager)
  (let ((copy (make-hash-table :test #'eq)))
    (maphash (lambda (id context)
               (setf (gethash id copy) (copy-focus-context context)))
             (%focus-manager-contexts manager))
    copy))

(defun %focus-manager-cursors (manager)
  "manager 里所有 context 引用到的 live cursor（去重）。"
  (let (result)
    (maphash (lambda (id context)
               (declare (ignore id))
               (let ((cursor (%focus-resolve-cursor
                              manager (focus-context-cursor-id context))))
                 (when cursor
                   (pushnew cursor result :test #'eq))))
             (%focus-manager-contexts manager))
    result))

(defun %focus-snapshot-manager (manager)
  (%make-manager-snapshot
   :contexts (%focus-copy-contexts manager)
   :root-ids (copy-list (focus-manager-root-ids manager))
   :active-id (focus-manager-active-id manager)
   :active-path (copy-list (focus-manager-active-path manager))
   :history (focus-manager-history manager)
   :history-index (focus-manager-history-index manager)
   :generation (focus-manager-generation manager)
   :fallback-id (%focus-manager-fallback-id manager)
   :last-transition (focus-manager-last-transition manager)
   :last-plan (focus-manager-last-plan manager)
   :pending-repair (focus-manager-pending-repair manager)
   :cursor-states
   (mapcar (lambda (cursor)
             (list cursor
                   (cursor-location cursor)
                   (cursor-anchor cursor)
                   (copy-list (cursor-marks cursor))))
           (%focus-manager-cursors manager))))

(defun %focus-manager-apply-snapshot (manager snapshot)
  (setf (slot-value manager 'contexts)
        (let ((copy (make-hash-table :test #'eq)))
          (maphash (lambda (id context)
                     (setf (gethash id copy) (copy-focus-context context)))
                   (%focus-manager-snapshot-contexts snapshot))
          copy))
  (setf (focus-manager-root-ids manager)
        (copy-list (%focus-manager-snapshot-root-ids snapshot))
        (focus-manager-active-id manager)
        (%focus-manager-snapshot-active-id snapshot)
        (focus-manager-active-path manager)
        (copy-list (%focus-manager-snapshot-active-path snapshot))
        (focus-manager-history-index manager)
        (%focus-manager-snapshot-history-index snapshot)
        (focus-manager-generation manager)
        (%focus-manager-snapshot-generation snapshot)
        (%focus-manager-fallback-id manager)
        (%focus-manager-snapshot-fallback-id snapshot)
        (focus-manager-last-transition manager)
        (%focus-manager-snapshot-last-transition snapshot))
  (let ((vector (make-array 0 :adjustable t :fill-pointer 0)))
    (dolist (id (%focus-manager-snapshot-history snapshot))
      (vector-push-extend id vector))
    (setf (slot-value manager 'history) vector))
  (dolist (entry (%focus-manager-snapshot-cursor-states snapshot))
    (destructuring-bind (cursor location anchor marks) entry
      (setf (cursor-location cursor) location
            (cursor-anchor cursor) anchor
            (cursor-marks cursor) (copy-list marks))))
  manager)

(defun make-focus-path-plan (&key from-path to-path reason (generation 0)
                                      (projection-status :complete)
                                      damage effects scroll ime overlays)
  "构造 path/state 版计划；FROM/TO 兼容槽留 NIL。"
  (make-focus-plan :from-path from-path :to-path to-path :reason reason
                   :generation generation :projection-status projection-status
                   :damage damage :effects effects :scroll scroll
                   :ime ime :overlays overlays))

(defun focus-plan-from-path-active (plan)
  (let ((path (focus-plan-from-path plan)))
    (and path (focus-path-active-id path))))

(defun focus-plan-to-path-active (plan)
  (let ((path (focus-plan-to-path plan)))
    (and path (focus-path-active-id path))))

(defun apply-focus-path-plan (manager plan &key (projection :complete))
  "应用 path 计划；PROJECTION :DEFERRED 时只登记 pending-repair，下一帧修。
非 deferred 时激活 to-path 的 leaf（仍在 registry 才做）。"
  (check-type manager focus-manager)
  (if (eq projection :deferred)
      (progn
        (setf (focus-manager-pending-repair manager)
              (make-focus-plan :from-path (focus-plan-from-path plan)
                               :to-path (focus-plan-to-path plan)
                               :reason (focus-plan-reason plan)
                               :generation (focus-plan-generation plan)
                               :projection-status :deferred
                               :damage (focus-plan-damage plan)
                               :scroll (focus-plan-scroll plan)
                               :ime (focus-plan-ime plan)
                               :overlays (focus-plan-overlays plan)))
        :deferred)
      (let ((leaf (focus-plan-to-path-active plan)))
        (when (and leaf (focus-manager-context manager leaf))
          (focus-activate manager leaf :record-history nil :reason :command))
        :complete)))

(defun focus-manager-repair-projection (manager)
  "完成 deferred 投影；返回 T 表示有 repair 被执行。"
  (check-type manager focus-manager)
  (let ((plan (focus-manager-pending-repair manager)))
    (when plan
      ;; 先清 pending，再 activate；activate 的事务壳会检查 pending，避免递归。
      (setf (focus-manager-pending-repair manager) nil)
      (let ((leaf (focus-plan-to-path-active plan)))
        (when (and leaf (focus-manager-context manager leaf))
          (focus-activate manager leaf :record-history nil :reason :command)))
      t)))

(defstruct (focus-queue-request
             (:constructor make-focus-queue-request
                 (&key context-id scope-key cursor-id reason generation
                       valid-until thunk projection-status)))
  "排队的一次焦点请求；THUNK 只做提交，过期/目标已删除时丢弃。"
  (context-id nil)
  (scope-key nil)
  (cursor-id nil)
  (reason :command)
  (generation 0)
  (valid-until nil)
  (thunk nil)
  (projection-status :complete))

(defun focus-queue-request-expired-p (manager request)
  (or (and (focus-queue-request-valid-until request)
           (< (focus-queue-request-valid-until request)
              (focus-manager-generation manager)))
      (and (focus-queue-request-context-id request)
           (null (focus-manager-context
                  manager (focus-queue-request-context-id request))))))

(defun focus-manager-enqueue-request (manager request)
  "把请求并入 manager 队列；同 context-id/reason 的旧请求被替换（合并）。"
  (check-type manager focus-manager)
  (when (and (focus-queue-request-context-id request)
             (focus-queue-request-reason request))
    (setf (%focus-manager-queue manager)
          (remove-if (lambda (entry)
                       (and (focus-queue-request-p entry)
                            (eq (focus-queue-request-context-id entry)
                                (focus-queue-request-context-id request))
                            (eq (focus-queue-request-reason entry)
                                (focus-queue-request-reason request))))
                     (%focus-manager-queue manager))))
  (push request (%focus-manager-queue manager))
  request)

(defun %focus-drain-queue (manager)
  (let ((queue (%focus-manager-queue manager)))
    (setf (%focus-manager-queue manager) '())
    (dolist (entry (nreverse queue))
      (cond
        ((functionp entry) (funcall entry))
        ((focus-queue-request-p entry)
         (unless (focus-queue-request-expired-p manager entry)
           (let ((context-id (focus-queue-request-context-id entry)))
             (when (and context-id
                        (not (eq context-id
                                 (focus-manager-active-id manager))))
               (focus-activate manager context-id
                               :record-history nil
                               :reason (focus-queue-request-reason entry))))
           (let ((thunk (focus-queue-request-thunk entry)))
             (when thunk (funcall thunk)))))))))

(defun call-with-focus-manager-transition (manager thunk &key (reason :command)
                                                        (queue-p t))
  "所有 manager 切换的唯一事务壳。生成新 generation 在成功后；失败整状态回滚。"
  (check-type manager focus-manager)
  (cond
    ((focus-manager-transition-in-flight manager)
     (cond
       (queue-p
        (push (lambda ()
                (call-with-focus-manager-transition
                 manager thunk :reason reason :queue-p nil))
              (%focus-manager-queue manager))
        nil)
       (t
        (restart-case (error 'invalid-focus-state :operation :nested-transition)
          (queue-transition ()
            (push (lambda ()
                    (call-with-focus-manager-transition
                     manager thunk :reason reason :queue-p nil))
                  (%focus-manager-queue manager))
            nil)
          (continue-with-old-binding () nil)))))
    (t
     ;; F4.6：下一次 transition 前完成上一帧的 deferred 投影。
     (when (focus-manager-pending-repair manager)
       (focus-manager-repair-projection manager))
     (let ((from-path (focus-manager-path manager))
           (snapshot (%focus-snapshot-manager manager))
           (committed nil))
       (setf (focus-manager-transition-in-flight manager) t)
       (unwind-protect
            (prog1 (funcall thunk)
              (setf committed t)
              (let* ((to-path (focus-manager-path manager))
                     (plan (make-focus-path-plan
                            :from-path from-path :to-path to-path
                            :reason reason
                            :generation (focus-manager-generation manager))))
                (setf (focus-manager-last-plan manager) plan)
                (setf (focus-manager-last-transition manager)
                      (list :reason reason
                            :generation (focus-manager-generation manager)
                            :active-id (focus-manager-active-id manager)
                            :from-path (focus-path-context-ids from-path)
                            :to-path (focus-path-context-ids to-path)
                            :projection-status :complete)))
              (incf (focus-manager-generation manager)))
         (unless committed
           (%focus-manager-apply-snapshot manager snapshot)
           ;; 失败事务里排队的切换也不该重放：它们是这一笔的一部分。
           (setf (%focus-manager-queue manager) '()))
         (setf (focus-manager-transition-in-flight manager) nil)
         (when committed
           (%focus-drain-queue manager)))))))

(defmacro with-focus-manager-transition ((manager &key reason (queue-p t)) &body body)
  "FM2 事务入口：BODY 只做纯计划/状态写；失败回滚 manager 与 live cursor。"
  `(call-with-focus-manager-transition
    ,manager (lambda () ,@body) :reason ,reason :queue-p ,queue-p))

(defun focus-manager-generation-current-p (manager generation)
  (= (check-generation generation) (focus-manager-generation manager)))

(defun focus-manager-ensure-generation (manager generation)
  "异步回调入口：generation 过期报 STALE-GENERATION 并给 restart。"
  (if (focus-manager-generation-current-p manager generation)
      t
      (restart-case
          (error 'stale-generation
                 :expected (focus-manager-generation manager)
                 :actual generation)
        (continue-with-old-binding () nil)
        (cancel-async-session () :cancelled))))

;;; ---------------------------------------------------------------------------
;;; 5. history
;;; ---------------------------------------------------------------------------

(defun %focus-history-record (manager id)
  "记一次 activate：截断 forward 项、按 limit 从最旧丢弃。
连续同一 context 的重复 activate 已在 FOCUS-ACTIVATE 短路，这里不再需要。"
  (let ((vector (%focus-manager-history manager))
        (index (focus-manager-history-index manager)))
    ;; 回到过去后再 activate 新 context：丢掉 forward 项，保留当前项。
    (let ((keep (if (zerop (fill-pointer vector)) 0 (1+ index))))
      (when (< keep (fill-pointer vector))
        (setf (fill-pointer vector) keep)))
    (unless (and (plusp (fill-pointer vector))
                 (eq (aref vector (1- (fill-pointer vector))) id))
      (vector-push-extend id vector))
    (setf (focus-manager-history-index manager)
          (max 0 (1- (fill-pointer vector))))
    (let ((overflow (- (fill-pointer vector) (focus-manager-history-limit manager))))
      (when (plusp overflow)
        (let ((kept (loop for position from overflow below (fill-pointer vector)
                          collect (aref vector position))))
          (setf (fill-pointer vector) 0)
          (dolist (entry kept)
            (vector-push-extend entry vector))
          (setf (focus-manager-history-index manager)
                (max 0 (- (focus-manager-history-index manager) overflow))))))
    id))

;;; ---------------------------------------------------------------------------
;;; 6. 操作语义（FM2 §3 表）
;;; ---------------------------------------------------------------------------

(defun %focus-prune-ended-levels (manager old-path new-path)
  "activate 到旧路径之外的 context 时，旧路径上的 modal/command level 已经结束：
从 registry 摘掉（递归 children），避免留下不在 active path 上的悬空层级。"
  (dolist (id old-path)
    (unless (member id new-path :test #'eq)
      (let ((context (focus-manager-context manager id)))
        (when (and context
                   (member (focus-context-kind context) '(:modal :command)))
          (focus-unregister-context manager id))))))

(defun focus-activate (manager id &key (record-history t) (reason :window-switch))
  "快照当前 context -> 设 active -> 恢复目标快照；默认写 history。
连续 activate 同一 id 不新增 history，也不 bump generation。"
  (check-type manager focus-manager)
  (check-type reason reason)
  (let ((target (focus-manager-context manager id)))
    (unless target
      (error 'unknown-focus-context :id id))
    (cond
      ((eq (focus-manager-active-id manager) id) target)
      (t
       (with-focus-manager-transition (manager :reason reason)
         (focus-snapshot-active manager)
         (let ((old-path (focus-manager-active-path manager))
               (new-path (focus-context-path manager id)))
           (setf (focus-manager-active-id manager) id)
           (setf (focus-manager-active-path manager) new-path)
           (%focus-prune-ended-levels manager old-path new-path)
                  (focus-restore-context manager id)
           (when record-history
             (%focus-history-record manager id))
           target))))))

;;; ---------------------------------------------------------------------------
;;; 6b. FM4 F4.2：scope 代数（不是 push/pop 栈）
;;; ---------------------------------------------------------------------------

(defun %focus-place-context-cursor (manager context navigable position)
  "把 CONTEXT 的 live cursor 放到 NAVIGABLE/POSITION；返回 cursor。"
  (let ((cursor (%focus-resolve-cursor manager
                                       (focus-context-cursor-id context)))
        ;; swallow-ok: revision is optional metadata for display/compare
        (revision (ignore-errors (navigable-revision navigable))))
    (when cursor
      (let ((location (make-location :navigable navigable
                                     :position position
                                     :revision (or revision 0))))
        (setf (cursor-location cursor) location)
        (setf (focus-context-location context) location)
        (setf (focus-context-focus-state context)
              (navigable-focus-state navigable position))))
    cursor))

(defun focus-scope-context-p (context)
  (and (focus-context-p context)
       (eq (focus-context-kind context) :scope)))

(defun focus-scope-key (pane-id navigable)
  "scope-key = (pane-id, navigable-key, kind/path)；用稳定身份，不用对象引用。"
  (list :scope pane-id (navigable-key navigable)))

(defun focus-enter-scope (manager parent-id key navigable &key position)
  "进入 PARENT-ID 下的 scope；复用同 KEY 的挂起 child。

先快照 parent；新 child 用默认落点，已有 child 恢复自己的 state（除非显式
POSITION）。返回 scope context。"
  (check-type manager focus-manager)
  (let* ((parent (focus-manager-context manager parent-id))
         (child (focus-find-context-by-key manager key)))
    (unless parent
      (error 'unknown-focus-context :id parent-id))
    (when (and child (not (eq (focus-context-parent-id child) parent-id)))
      (error 'focus-error
             :message (format nil "scope key ~s 属于另一个 parent" key)))
    (unless (eq (focus-manager-active-id manager) parent-id)
      (focus-activate manager parent-id :record-history nil :reason :command))
    (focus-snapshot-active manager)
    (unless child
      (setf child
            (make-focus-context
             :id (list :scope parent-id key)
             :kind :scope
             :parent-id parent-id
             :key key
             :lifetime :ephemeral
             :cursor-id (focus-context-cursor-id parent)))
      (focus-register-context manager child))
    (focus-activate manager (focus-context-id child)
                    :record-history nil :reason :command)
    (when (or (null (focus-context-location child)) position)
      (let ((default (or position
                         (navigable-default-position navigable)
                         ;; swallow-ok: default position probe is best-effort; caller checks NIL
                         (ignore-errors (navigable-clamp-position navigable 0)))))
        (when default
          (%focus-place-context-cursor manager child navigable default))))
    (focus-snapshot-active manager)
    child))

(defun focus-exit-scope (manager id)
  "快照 child 并恢复 parent；child 变成挂起 scope，不销毁。"
  (check-type manager focus-manager)
  (let ((child (focus-manager-context manager id)))
    (unless (focus-scope-context-p child)
      (error 'focus-error :message (format nil "~s 不是 scope context" id)))
    (let ((parent-id (focus-context-parent-id child)))
      (unless parent-id
        (error 'focus-error :message "scope 没有 parent"))
      (when (eq (focus-manager-active-id manager) id)
        (focus-snapshot-active manager))
      (focus-activate manager parent-id :record-history nil :reason :command)
      child)))

(defun focus-suspend-scope (manager id)
  "只快照 scope，不改变 active；用于切 pane/历史/模态覆盖。"
  (check-type manager focus-manager)
  (let ((context (focus-manager-context manager id)))
    (unless (focus-scope-context-p context)
      (error 'focus-error :message (format nil "~s 不是 scope context" id)))
    (%focus-snapshot-context manager context)
    context))

(defun focus-resume-scope (manager id)
  "恢复挂起 scope：校验/夹取保存位置并激活 child。"
  (check-type manager focus-manager)
  (let ((context (focus-manager-context manager id)))
    (unless (focus-scope-context-p context)
      (error 'focus-error :message (format nil "~s 不是 scope context" id)))
    ;; 先快照当前 active，避免 resume 覆盖它的 state。
    (focus-snapshot-active manager)
    (let ((location (focus-context-location context)))
      (when location
        (let* ((navigable (location-navigable location))
               (position (and navigable
                              ;; swallow-ok: stale location clamp is best-effort; invalid location is skipped
                              (ignore-errors
                                (navigable-clamp-position
                                 navigable (location-position location))))))
          (when position
            (setf (focus-context-location context)
                  (make-location :navigable navigable :position position
                                 ;; swallow-ok: revision optional metadata; fallback 0
                                 :revision (or (ignore-errors
                                                 (navigable-revision navigable))
                                               0)))))))
    (focus-activate manager id :record-history nil :reason :command)
    context))

(defun focus-reconcile-scope (manager &key (revision nil))
  "编辑/undo 后映射所有挂起 scope 的 location；失效 ephemeral scope 剪掉。

REVISION 是可选的目标 revision；不传就用每个 navigable 自己的 revision。
返回 (values updated pruned)。"
  (check-type manager focus-manager)
  (let ((updated 0)
        (doomed '()))
    (dolist (pair (focus-manager-contexts manager))
      (let* ((id (car pair))
             (context (cdr pair))
             (location (and (focus-scope-context-p context)
                            (focus-context-location context))))
        (when location
          (let* ((navigable (location-navigable location))
                 (valid-p (and navigable
                               (or (null revision)
                                   (= revision
                                      ;; swallow-ok: revision check is best-effort; fallback 0
                                      (or (ignore-errors
                                            (navigable-revision navigable))
                                          0))))))
            (cond
              ((null valid-p)
               (when (eq (focus-context-lifetime context) :ephemeral)
                 (push id doomed)))
              (t
               ;; swallow-ok: stale location clamp probe; invalid location is skipped
               (let ((position (ignore-errors
                                 (navigable-clamp-position
                                  navigable (location-position location)))))
                 (when position
                   (setf (focus-context-location context)
                         (make-location :navigable navigable :position position
                                        ;; swallow-ok: revision optional metadata; fallback 0
                                        :revision (or (ignore-errors
                                                        (navigable-revision navigable))
                                                      0)))
                   (incf updated)))))))))
    (dolist (id doomed)
      (focus-unregister-context manager id :recursive t))
    (values updated (length doomed))))

(defun focus-switch-frame (manager id &key (record-history t))
  (focus-activate manager id :record-history record-history :reason :window-switch))

(defun focus-switch-pane (manager id &key (record-history t))
  (focus-activate manager id :record-history record-history :reason :window-switch))

(defun %focus-find-active-level (manager context)
  "同 kind 同 owner 且仍在 active path 上的层级：复用而不是重复压栈。"
  (let ((kind (focus-context-kind context))
        (owner (focus-context-owner context)))
    (when owner
      (loop for path-id in (focus-manager-active-path manager)
            for candidate = (focus-manager-context manager path-id)
            when (and candidate
                      (eq (focus-context-kind candidate) kind)
                      (equal (focus-context-owner candidate) owner))
              return candidate))))

(defun %focus-context-from-level (manager level)
  (cond
    ((focus-context-p level) level)
    ((focus-manager-context manager level)
     (focus-manager-context manager level))
    (t (error 'unknown-focus-context :id level))))

;;; ---------------------------------------------------------------------------
;;; 6c. FM4 F4.3：modal layer（base-path / anchor / reanchor）
;;; ---------------------------------------------------------------------------

(defun focus-modal-context-p (context)
  (and (focus-context-p context)
       (eq (focus-context-kind context) :modal)))

(defun focus-push-modal (manager context &key anchor)
  "Push CONTEXT as a modal layer over the current active leaf.

BASE-PATH is a FOCUS-PATH snapshot of the current active path; the modal's
parent is the push-time leaf.  ANCHOR is opaque geometry/position data.
Returns the modal context."
  (check-type manager focus-manager)
  (let ((context (%focus-context-from-level manager context)))
    (unless (focus-modal-context-p context)
      (error 'focus-error
             :message (format nil "~s 不是 :modal context"
                              (focus-context-id context))))
    (unless (focus-context-base-path context)
      (setf (focus-context-base-path context)
            (focus-manager-path manager)))
    (setf (focus-context-modal-anchor context) anchor)
    (unless (focus-context-parent-id context)
      (setf (focus-context-parent-id context)
            (focus-manager-active-id manager)))
    (focus-enter manager context :reason :modal-push :record-history nil)
    context))

(defun focus-pop-modal (manager &key id)
  "Pop the top modal layer (or ID if it is the top); return its context.

The modal is unregistered after the base path is restored; the base leaf's
saved state is what receives focus.  NIL when there is no modal layer."
  (check-type manager focus-manager)
  (let* ((top-id (first (focus-manager-modal-stack manager)))
         (top (and top-id (focus-manager-context manager top-id))))
    (cond
      ((null top) nil)
      ((and id (not (eq id top-id)))
       (error 'focus-error
              :message (format nil "~s 不是最上层 modal（top=~s）" id top-id)))
      (t
       (let ((base-path (focus-context-base-path top)))
         (focus-leave manager :reason :modal-pop)
         ;; focus-leave returns to the modal's parent, which is the push-time
         ;; leaf; BASE-PATH is the authoritative snapshot.  If it points at a
         ;; still-registered context, make it active.
         (let ((base-id (and base-path (focus-path-active-id base-path))))
           (when (and base-id
                      (not (eq base-id (focus-manager-active-id manager)))
                      (focus-manager-context manager base-id))
             (focus-activate manager base-id :record-history nil :reason :command)))
         top)))))

(defun focus-reanchor (manager id anchor)
  "Set modal ID's anchor (layout/scroll/DPI change); return the context."
  (check-type manager focus-manager)
  (let ((context (focus-manager-context manager id)))
    (unless (focus-modal-context-p context)
      (error 'focus-error :message (format nil "~s 不是 :modal context" id)))
    (setf (focus-context-modal-anchor context) anchor)
    context))

;;; ---------------------------------------------------------------------------
;;; 6d. FM4 F4.5：binding 叶子 / 沿 path 的策略合成
;;; ---------------------------------------------------------------------------

(defun focus-path-contexts (manager path)
  "PATH 上从 root 到 leaf 的 context 列表（断链的 id 跳过）。"
  (loop for id in (focus-path-context-ids path)
        for context = (focus-manager-context manager id)
        when context collect context))

(defun focus-path-nearest (manager path accessor)
  "从 leaf 向 root，取第一个 ACCESSOR 非 NIL 的值；没有 NIL。"
  (loop for context in (reverse (focus-path-contexts manager path))
        for value = (funcall accessor context)
        when value return value))

(defun focus-path-command-table (manager path)
  "命令表取最近覆盖（modal > scope > pane > frame）。"
  (focus-path-nearest manager path #'focus-context-command-table))

(defun focus-path-event-target (manager path)
  "event-target 取最近声明（modal > scope > pane > frame）。"
  (focus-path-nearest manager path #'focus-context-event-target))

(defun focus-path-pane (manager path)
  "路径上最近的 pane context id；没有 pane 时回落到叶子 id。"
  (or (loop for context in (reverse (focus-path-contexts manager path))
            when (eq (focus-context-kind context) :pane)
              return (focus-context-id context))
      (focus-path-active-id path)))

(defun focus-path-ime-policy (manager path)
  "IME 策略取最近声明。"
  (focus-path-nearest manager path #'focus-context-ime-policy))

(defun focus-path-pointer-policy (manager path)
  "pointer 策略取最近声明。"
  (focus-path-nearest manager path #'focus-context-pointer-policy))

(defun focus-path-owner (manager path)
  "owner 取路径上最近的 pane/modal context 的 owner，没有则取它的 kind。"
  (loop for context in (reverse (focus-path-contexts manager path))
        when (member (focus-context-kind context) '(:pane :modal))
          return (or (focus-context-owner context)
                     (focus-context-kind context))))

(defun focus-path-capabilities (manager path)
  "路径上所有显式 capabilities 的交集；NIL 声明视为未声明、跳过。

只读/选择/编辑这类权限用最严格（交集）合成，而不是最近覆盖。"
  (let ((declared (loop for context in (focus-path-contexts manager path)
                        for caps = (focus-context-capabilities context)
                        when caps collect caps)))
    (when declared
      (reduce (lambda (a b) (intersection a b :test #'eq))
              declared))))

(defun focus-path-policies (manager path)
  "一次解算 active path 的叶子策略（供 binding/focus-target 使用）。"
  (list :owner (focus-path-owner manager path)
        :command-table (focus-path-command-table manager path)
        :event-target (focus-path-event-target manager path)
        :pane (focus-path-pane manager path)
        :capabilities (focus-path-capabilities manager path)
        :ime (focus-path-ime-policy manager path)
        :pointer (focus-path-pointer-policy manager path)
        :active-id (focus-path-active-id path)))

;;; ---------------------------------------------------------------------------
;;; 6d.2 UC2：active path 的 binding 叶子投影
;;; ---------------------------------------------------------------------------
;;;
;;; FM4 的合同是“每个 frame 恰好一个 binding，它是叶子投影”。F4.5 先给了
;;; FOCUS-FRAME（modal 宿主）的叶子绑定栈；主编辑 frame 只有 manager path。
;;; 这里把 active path 的叶子 + live cursor 投影成一个只读 BINDING（不是第二套
;;; 状态）：位置/选区/goal 从 live cursor 读，命令表/event-target 沿 path 合成。
(defun focus-path-leaf-binding (manager path)
  "把 PATH 的叶子 context 投影成 BINDING；解析不到 live cursor 时 NIL。

只读：不写 cursor、context 或 manager。主编辑 frame 的 CURRENT-BINDING 用它；
modal 宿主的 cursor 由各自的 focus-frame 解析，不由 frame manager 的 resolver 管。"
  (check-type manager focus-manager)
  (let* ((leaf (and (focus-path-active-id path)
                    (focus-manager-context manager (focus-path-active-id path))))
         (cursor (and leaf
                      (%focus-resolve-cursor
                       manager (focus-context-cursor-id leaf)))))
    (when (and leaf cursor)
      (let* ((policies (focus-path-policies manager path))
             (kind (or (focus-context-binding-kind leaf)
                       (and (eq (focus-context-kind leaf) :pane) :editor)
                       (focus-context-kind leaf))))
        (make-instance 'binding
                       :kind kind
                       :context-id (focus-context-id leaf)
                       :cursor cursor
                       :pane (getf policies :pane)
                       :event-target (getf policies :event-target)
                       :command-table (getf policies :command-table)
                       :generation (focus-path-generation path)
                       :anchor (cursor-anchor cursor)
                       :selection-active-p (cursor-selection-active-p cursor)
                       :goal (and (typep cursor 'text-cursor)
                                  (text-cursor-goal cursor))
                       :marks (copy-list (cursor-marks cursor)))))))

(defun focus-manager-binding (manager)
  "当前 active path 的 binding 叶子投影；空 manager / 解析不到 cursor 时 NIL。"
  (check-type manager focus-manager)
  (focus-path-leaf-binding manager (focus-manager-path manager)))

(defun focus-enter (manager level &key (reason :modal-push) (record-history nil))
  "在当前 active context 下压入 LEVEL（context 或已注册 id），active 移到新 level。
同 kind 同 owner 的未结束层级复用，重复 enter 幂等。"
  (check-type manager focus-manager)
  (check-type reason reason)
(let ((context (%focus-context-from-level manager level)))
    (when (and (eq (focus-context-kind context) :modal)
               (null (focus-context-base-path context)))
      (setf (focus-context-base-path context) (focus-manager-path manager)))
    (let ((id (focus-context-id context)))
      (cond
        ((eq (focus-manager-active-id manager) id) context)
        (t
         (with-focus-manager-transition (manager :reason reason)
           (focus-snapshot-active manager)
           (let ((existing (%focus-find-active-level manager context)))
             (cond
               (existing
                (let* ((existing-id (focus-context-id existing))
                       (old-path (focus-manager-active-path manager))
                       (new-path (focus-context-path manager existing-id)))
                  (setf (focus-manager-active-id manager) existing-id)
                  (setf (focus-manager-active-path manager) new-path)
                  (%focus-prune-ended-levels manager old-path new-path)
                  existing))
               (t
                (when (null (focus-context-parent-id context))
                  (let ((current (focus-active-context manager)))
                    (setf (focus-context-parent-id context)
                          (and current (focus-context-id current)))))
                (unless (focus-manager-context manager id)
                  (focus-register-context manager context))
                (let ((old-path (focus-manager-active-path manager))
                      (new-path (focus-context-path manager id)))
                  (setf (focus-manager-active-id manager) id)
                  (setf (focus-manager-active-path manager) new-path)
                  (%focus-prune-ended-levels manager old-path new-path)
                  (focus-restore-context manager id)
                  (when record-history
                    (%focus-history-record manager id))
                  context))))))))))

(defun focus-leave (manager &key (reason :modal-pop))
  "弹当前 modal/command level；active 回到 parent 并恢复其保存快照。
没有 modal level 时幂等返回 NIL。"
  (check-type manager focus-manager)
  (check-type reason reason)
  (let ((top-id (first (focus-manager-modal-stack manager))))
    (when top-id
      (let ((top (focus-manager-context manager top-id)))
        (when top
          (with-focus-manager-transition (manager :reason reason)
            (focus-snapshot-active manager)
            (let ((parent-id (focus-context-parent-id top)))
              (when (eq (focus-manager-active-id manager) top-id)
                (setf (focus-manager-active-id manager) parent-id))
              (focus-unregister-context manager top-id)
              (let ((parent (and parent-id
                                 (focus-manager-context manager parent-id))))
                (cond
                  (parent
                   (setf (focus-manager-active-id manager) parent-id)
                   (setf (focus-manager-active-path manager)
                         (focus-context-path manager parent-id))
                    (focus-restore-context manager parent-id)
                   parent)
                  (t
                   (setf (focus-manager-active-id manager) nil)
                   (setf (focus-manager-active-path manager) '())
                   nil))))))))))

(defun focus-back (manager)
  "只移动 history 游标；不弹 modal。modal 打开时返回 NIL（Esc 才弹层）。"
  (check-type manager focus-manager)
  (if (focus-manager-modal-stack manager)
      nil
      (let ((vector (%focus-manager-history manager)))
        (loop with index = (focus-manager-history-index manager)
              while (> index 0)
              do (decf index)
                 (setf (focus-manager-history-index manager) index)
                 (let ((id (aref vector index)))
                   (unless (eq id (focus-manager-active-id manager))
                     (return (focus-activate manager id
                                             :record-history nil
                                             :reason :window-switch))))
              finally (return nil)))))

(defun focus-forward (manager)
  "只移动 history 游标；到头 NIL。modal 打开时返回 NIL（Esc 才弹层）。"
  (check-type manager focus-manager)
  (if (focus-manager-modal-stack manager)
      nil
      (let ((vector (%focus-manager-history manager)))
        (loop with index = (focus-manager-history-index manager)
              while (< (1+ index) (fill-pointer vector))
              do (incf index)
                 (setf (focus-manager-history-index manager) index)
                 (let ((id (aref vector index)))
                   (unless (eq id (focus-manager-active-id manager))
                     (return (focus-activate manager id
                                             :record-history nil
                                             :reason :window-switch))))
              finally (return nil)))))

(defun focus-jump (manager location)
  "在当前 navigable 内移动 active cursor；只更新栈顶 context 的 location，
不改 history。返回夹取后的 location。"
  (check-type manager focus-manager)
  (check-type location location)
  (let ((context (focus-active-context manager)))
    (unless context
      (error 'invalid-focus-state :operation :focus-jump))
    (let* ((navigable (location-navigable location))
           (position (and navigable
                          (navigable-clamp-position
                           navigable (location-position location))))
           (snapshot (make-location :navigable navigable
                                    :position position
                                    :revision (or (and navigable
                                                        (navigable-revision navigable))
                                                  0))))
      (setf (focus-context-location context) snapshot)
      (when navigable
        (setf (focus-context-focus-state context)
              (navigable-focus-state navigable position)))
      (let ((cursor (%focus-resolve-cursor manager
                                           (focus-context-cursor-id context))))
        (when cursor
          (setf (cursor-location cursor) snapshot)))
      snapshot)))

(defun focus-focusable-p (manager id)
  "该 context 的 navigable 是否可聚焦；:none / 不存在 NIL。"
  (let* ((context (focus-manager-context manager id))
         (location (and context (focus-context-location context)))
         (navigable (and location (location-navigable location))))
    (and context
         (or (null navigable)
             (not (eq (navigable-focus-mode navigable) :none))))))

(defun focus-sync-tree (manager)
  "split/close/resize 后对齐 parent/children/root-ids；清理悬空 parent；
active 被销毁时按 parent -> sibling -> root 落到合法位置。"
  (check-type manager focus-manager)
  (with-focus-manager-transition (manager :reason :layout-fallback)
    (let ((contexts (%focus-manager-contexts manager)))
      (maphash (lambda (id context)
                 (declare (ignore id))
                 (setf (focus-context-children context) '()))
               contexts)
      (setf (focus-manager-root-ids manager) '())
      (maphash
       (lambda (id context)
         (let ((parent-id (focus-context-parent-id context)))
           (cond
             ((null parent-id)
              (pushnew id (focus-manager-root-ids manager) :test #'eq))
             ((focus-manager-context manager parent-id)
              (pushnew id (focus-context-children
                           (focus-manager-context manager parent-id))
                       :test #'eq))
             (t
              ;; 悬空 parent：提升为 root，不留悬空 id。
              (setf (focus-context-parent-id context) nil)
              (pushnew id (focus-manager-root-ids manager) :test #'eq)))))
       contexts))
    (let ((active-id (focus-manager-active-id manager)))
      (cond
        ((and active-id (focus-manager-context manager active-id))
         (setf (focus-manager-active-path manager)
               (focus-context-path manager active-id)))
        (t
         ;; 只有“active 被销毁”才回退；manager 从未 activate 过时保持 NIL，
         ;; 不随便挑一个 root 当焦点。
         (let ((fallback (%focus-manager-fallback-id manager)))
           (setf (focus-manager-active-id manager) fallback)
           (setf (focus-manager-active-path manager)
                 (if fallback
                     (focus-context-path manager fallback)
                     '()))))))
    (setf (%focus-manager-fallback-id manager) nil)
    manager))

;;; ---------------------------------------------------------------------------
;;; 7. 现有 focus-frame 的影子构造与审计（S1：只读接入）
;;; ---------------------------------------------------------------------------

(defun %focus-frame-modal-kind-p (kind)
  (member kind '(:question :mx :isearch :ask-pane :chooser :completion :command :modal)))

(defun focus-manager-from-frame (frame &key (manager nil))
  "从 FOCUS-FRAME 的 binding 栈 + cursor registry 构造影子 manager（只读）。
context 树：frame root -> 栈底 binding -> ... -> 栈顶 binding。"
  (check-type frame focus-frame)
  (let* ((manager (or manager (make-focus-manager)))
         (root-id frame)
         (root (make-focus-context :id root-id :kind :frame)))
    (setf (focus-manager-cursor-resolver manager)
          (lambda (cursor-id) (find-cursor frame cursor-id)))
    (focus-register-context manager root)
    (let ((parent-id root-id)
          (last-id root-id)
          (index 0))
      (dolist (binding (reverse (frame-binding-stack frame)))
        (let* ((cursor (binding-cursor binding))
               (kind (binding-kind binding))
               (context-kind (if (%focus-frame-modal-kind-p kind) :modal :pane))
               ;; 同一 cursor 可以出现在两层 binding 里（例如复用 cursor 的
               ;; 嵌套命令），context id 必须带栈位置。
               (id (list :binding index
                         (and cursor (cursor-id cursor)))))
          (focus-register-context
           manager
           (make-focus-context
            :id id
            :kind context-kind
            :parent-id parent-id
            :cursor-id (and cursor (cursor-id cursor))
            :location (and cursor (cursor-location cursor))
            :selection (and cursor
                            (cons (cursor-anchor cursor)
                                  (copy-list (cursor-marks cursor))))
            :event-target (binding-event-target binding)
            :command-table (binding-command-table binding)
            :binding-kind kind
            :owner (binding-event-target binding)))
          (setf parent-id id
                last-id id)
          (incf index)))
      (setf (focus-manager-active-id manager) last-id)
      (setf (focus-manager-active-path manager)
            (focus-context-path manager last-id))
      )
    (setf (focus-manager-generation manager) (frame-focus-generation frame))
    manager))

(defun focus-manager-audit-frame (frame manager &key port-focus)
  "比较影子 manager 与 FRAME 现有状态，返回 plist（S1 只读断言用）。
检查项：active id 对应 current-binding、每个 binding 都有 context、modal 层数
与 binding 栈一致、可选 port focus 与 active event-target 一致。"
  (check-type frame focus-frame)
  (check-type manager focus-manager)
  (let* ((binding (current-binding frame))
         (stack (frame-binding-stack frame))
         (active (focus-active-context manager))
         (path (focus-manager-active-path manager))
         (active-cursor-id (and active (focus-context-cursor-id active)))
         (binding-cursor-id (and binding (binding-cursor binding)
                                 (cursor-id (binding-cursor binding))))
         (active-target (and active (focus-context-event-target active)))
         (modal-count (count-if #'%focus-frame-modal-kind-p
                                (mapcar #'binding-kind stack)))
         (problems '()))
    (unless (or (and (null binding) (null active))
                (equal active-cursor-id binding-cursor-id))
      (push :active-binding-mismatch problems))
    (unless (= (1+ (length stack)) (length path))
      (push :path-depth-mismatch problems))
    (unless (= modal-count (length (focus-manager-modal-stack manager)))
      (push :modal-count-mismatch problems))
    (unless (or (null port-focus)
                (eq port-focus active-target)
                (and (null active-target) (null port-focus)))
      (push :port-focus-mismatch problems))
    (list :active-id (focus-manager-active-id manager)
          :binding-cursor-id binding-cursor-id
          :active-cursor-id active-cursor-id
          :active-target active-target
          :port-focus port-focus
          :path path
          :modal-count modal-count
          :problems (nreverse problems))))
