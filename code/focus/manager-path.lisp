;;; manager-path.lisp --- 焦点管理器的 scope/modal/binding 路径投影。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC 等前缀是历史任务标识，
;;; 不用于定位设计理由。本文件从 manager.lisp 分出，保持原有加载顺序与对外符号。

(cl:in-package #:eikonal.focus)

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

