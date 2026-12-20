;;; protocol.lisp --- FM1.1 协议先于实现：deftype、条件、generic、ftype。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 本文件只允许出现类型/条件/generic 声明；struct/class 定义在 types.lisp，
;;; 事务在 transaction.lisp，damage 默认方法在 projection.lisp。顺序由 ASD 写死。

(cl:in-package #:eikonal.focus)

;;; ---------------------------------------------------------------------------
;;; 1. 类型词汇
;;; ---------------------------------------------------------------------------

(deftype revision () '(integer 0 *))
(deftype generation () '(integer 0 *))
(deftype space () '(member :device :pane :content :layout))
(deftype role () '(member :caret :caret-inactive :selection :mark :hover
                          :preview-caret :preedit))
;;; FM2 §3.5：unit 集合由子环境声明；:row/:column/:token/:script/
;;; :subexpression 是表格/数学的声明单位，管理器只透传。
(deftype unit () '(member :character :word :sentence :paragraph :line
                          :line-start :semi-line :line-boundary
                          :buffer :semi-buffer :buffer-boundary
                          :item :cell :field :match :row :column
                          :token :script :subexpression))
(deftype reason () '(member :mouse :command :modal-push :modal-pop
                            :layout-fallback :window-switch :focus-loss))

;;; FM2：子环境声明焦点协议（§3.5）。子环境只声明“内部怎么移动/命中/快照”，
;;; 焦点管理器不 typecase 内容类型。
(deftype focus-mode () '(member :caret :selection :read-only :none))
(deftype focus-boundary () '(member :beginning :end :exit))
(deftype focus-direction () '(member :forward :backward :up :down))

(declaim (ftype (function (t &optional t) t) check-revision check-generation
                              check-space check-role check-unit check-reason))

;;; ---------------------------------------------------------------------------
;;; 2. 条件层级
;;; ---------------------------------------------------------------------------
;;;
;;; 所有焦点失败都从 FOCUS-ERROR 派生；调用方可以用 handler-case 抓大类，
;;; 也可以按子类给 restart。条件本身不做事，restart 在信号点用 RESTART-CASE 装。

(define-condition focus-error (error)
  ((message :initarg :message :initform nil :reader focus-error-message))
  (:report (lambda (condition stream)
             (format stream "焦点错误：~a"
                     (or (focus-error-message condition)
                         (type-of condition))))))

(define-condition stale-generation (focus-error)
  ((expected :initarg :expected :initform nil :reader stale-generation-expected)
   (actual   :initarg :actual   :initform nil :reader stale-generation-actual))
  (:default-initargs :message "异步回调的 generation 已过期")
  (:report (lambda (condition stream)
             (format stream "焦点错误：stale generation（期望 ~s，收到 ~s）"
                     (stale-generation-expected condition)
                     (stale-generation-actual condition)))))

(define-condition cursor-detached (focus-error)
  ((cursor :initarg :cursor :initform nil :reader cursor-detached-cursor))
  (:default-initargs :message "cursor 已脱离 navigable 或未注册")
  (:report (lambda (condition stream)
             (format stream "焦点错误：cursor ~s 已 detached"
                     (cursor-detached-cursor condition)))))

(define-condition navigable-boundary (focus-error)
  ((navigable :initarg :navigable :initform nil :reader navigable-boundary-navigable)
   (position  :initarg :position  :initform nil :reader navigable-boundary-position)
   (unit      :initarg :unit      :initform nil :reader navigable-boundary-unit)
   (direction :initarg :direction :initform nil :reader navigable-boundary-direction))
  (:default-initargs :message "已到 navigable 边界")
  (:report (lambda (condition stream)
             (format stream "焦点错误：~a 在 ~s 的 ~s 边界"
                     (navigable-boundary-direction condition)
                     (navigable-boundary-position condition)
                     (navigable-boundary-unit condition)))))

(define-condition projection-error (focus-error)
  ((view   :initarg :view   :initform nil :reader projection-error-view)
   (cursor :initarg :cursor :initform nil :reader projection-error-cursor))
  (:default-initargs :message "投影失败")
  (:report (lambda (condition stream)
             (format stream "焦点错误：view ~s 投影 cursor ~s 失败"
                     (projection-error-view condition)
                     (projection-error-cursor condition)))))

(define-condition invalid-focus-state (focus-error)
  ((operation  :initarg :operation  :initform nil :reader invalid-focus-state-operation)
   (transition :initarg :transition :initform nil :reader invalid-focus-state-transition))
  (:default-initargs :message "非法的焦点状态转换")
  (:report (lambda (condition stream)
             (format stream "焦点错误：~a 不适用于状态 ~s"
                     (invalid-focus-state-operation condition)
                     (and (invalid-focus-state-transition condition)
                          (transition-status (invalid-focus-state-transition condition)))))))

(define-condition unknown-focus-context (focus-error)
  ((id :initarg :id :initform nil :reader unknown-focus-context-id))
  (:default-initargs :message "焦点 context 不在 registry 里")
  (:report (lambda (condition stream)
             (format stream "焦点错误：context ~s 不在 registry 里"
                     (unknown-focus-context-id condition)))))

;;; ---------------------------------------------------------------------------
;;; 3. L0：navigable
;;; ---------------------------------------------------------------------------
;;;
;;; NEXT/PREV 到头返回 NIL（总函数），不抛导航错误；需要错误语义的调用方
;;; 自己按 NIL 发 NAVIGABLE-BOUNDARY。ITEM-AT 对非法位置给 NIL。
;;; ENTER 返回 (values child-navigable child-position)，不可进入给 NIL。

(defgeneric navigable-next (navigable position unit)
  (:documentation "POSITION 在 UNIT 上的下一个位置；到头 NIL。"))

(defgeneric navigable-prev (navigable position unit)
  (:documentation "POSITION 在 UNIT 上的前一个位置；到头 NIL。"))

(defgeneric navigable-item-at (navigable position)
  (:documentation "POSITION 对应的条目/内容；非法位置 NIL。"))

(defgeneric navigable-enter (navigable position)
  (:documentation "进入 POSITION（嵌套容器）：返回 child-navigable + child-position。"))

(defgeneric navigable-capabilities (navigable)
  (:documentation "这个 navigable 支持的 unit 列表，例如 (:character :word)。"))

(defgeneric navigable-revision (navigable)
  (:documentation "navigable 的内容 revision；编辑成功一次 +1。"))

(defgeneric position= (navigable first second)
  (:documentation "同一 navigable 内两个位置是否相同（不是拼法比较）。"))

;;; ---------------------------------------------------------------------------
;;; 3b. FM2：子环境声明的可选焦点协议
;;; ---------------------------------------------------------------------------
;;;
;;; 全部有安全默认（types.lisp），未实现的子环境照常工作。移动/命中返回
;;; FOCUS-MOVE（不可变计划），子环境不写全局焦点；提交仍由 focus-manager 在
;;; 事务里做。这样新增表格/数学/代码块不用改 FOCUS-MANAGER。
;;;
;;; 边界语义：
;;;   :beginning / :end  —— 普通 navigable 到头；
;;;   :exit              —— 嵌套子环境到头，由管理器去找父级/相邻焦点项，不写死
;;;                        “跳到下一段”。DIRECTION 同时给出去处。

(defgeneric navigable-focus-mode (navigable)
  (:documentation
   ":caret / :selection / :read-only / :none。:none 表示不可聚焦，管理器跳过。"))

(defgeneric navigable-default-position (navigable)
  (:documentation "进入该环境时的默认落点（第一个单元格/公式首 token/第一个链接）。"))

(defgeneric navigable-focus-move (navigable position direction unit &key count)
  (:documentation
   "按 UNIT 移动并返回不可变 FOCUS-MOVE；默认用 NAVIGABLE-NEXT/PREV 实现。"))

(defgeneric navigable-hit-test (navigable x y space)
  (:documentation
   "屏幕点/文档点 → FOCUS-MOVE（可带 CHILD navigable + CHILD-POSITION）；未命中 NIL。"))

(defgeneric navigable-exit (navigable position)
  (:documentation
   "从 POSITION 退出这个嵌套子环境：返回 (values parent-navigable parent-position)，没有 NIL。"))

(defgeneric navigable-focus-state (navigable position)
  (:documentation "子环境自己的不透明快照（纯值）；默认 NIL。"))

(defgeneric navigable-restore-focus-state (navigable state)
  (:documentation
   "按快照恢复并返回 (values position new-state)；非法/过期返回 NIL 让管理器回退。"))

(defgeneric navigable-clamp-position (navigable position)
  (:documentation
   "把 POSITION 夹到当前内容合法范围（文档变短/删除时用）；无法判断时原样返回。"))

(defgeneric navigable-describe-focus (navigable)
  (:documentation "状态栏/可访问性用的 (values role description)；可选。"))

;;; ---------------------------------------------------------------------------
;;; 3.5 位置派生 scope（FM2 D1）
;;; ---------------------------------------------------------------------------
;;;
;;; 子环境（表格单元格/公式）不新开 manager 栈：位置落在哪个 scope 里，就用哪个
;;; navigable。PROVIDER 由拥有该内容类型的包注册（表格在 eikonal.base，公式在
;;; eikonal.math），协议包本身不认识内容。

(defgeneric navigable-document (navigable)
  (:documentation
   "NAVIGABLE 所属的 document；分层 scope（表格/公式）返回根 document。
   GUI 把它当位置算术的 document 用（canonical/clamp/revision），不假设
   location 的 navigable 一定是 document 本身。")
  (:method ((navigable t))
    navigable))

(defvar *navigable-scope-providers* '()
  "((PRIORITY . PROVIDER) ...)，PROVIDER: (navigable position view-state) → child/nil。")

(defun register-navigable-scope-provider (provider &key (priority 0))
  "注册一个位置派生 scope；PRIORITY 大的先问（公式 > 表格 > document）。"
  (check-type priority real)
  (setf *navigable-scope-providers*
        (stable-sort
         (cons (cons priority provider)
               (remove provider *navigable-scope-providers*
                       :key #'cdr :test #'eq))
         #'> :key #'car))
  provider)

(defgeneric navigable-focus-summary (navigable position)
  (:documentation
   "状态栏/可观测用的有界 scope 摘要（纯值 plist）。

   document 给 `(:kind :document)`；分层 scope 给 kind + 自己的坐标（表格 row/cell、
   公式 path/read-only）。调用方不需要 typecase 内容类型（CE4）。")
  (:method ((navigable t) position)
    (declare (ignore navigable position))
    (list :kind :document)))

(defun navigable-at (navigable position &key view-state)
  "POSITION 所在的最内层 navigable（位置派生 scope，FM2 D1）。

先问注册的 provider；没有 provider 认领时返回 NAVIGABLE 本身。位置不合法时
各个 provider 自己回答 NIL。
"
  (or (loop for (priority . provider) in *navigable-scope-providers*
            ;; swallow-ok: scope provider failure yields no child; another provider may answer
            for child = (ignore-errors
                          (funcall provider navigable position view-state))
            when child
              return child)
      navigable))

(defgeneric navigable-key (navigable)
  (:documentation
   "稳定的 scope-key 分量（FM4 F4.2）；默认等同 NAVIGABLE-IDENTITY。

它必须 EQUALP 稳定：同一 scope 的两次读取相等，编辑后仍相等（revision 不参与）。")
  (:method ((navigable t))
    (navigable-identity navigable)))

(defgeneric navigable-identity (navigable)
  (:documentation
   "NAVIGABLE 的结构身份值：同一 scope 的两次读取必须 EQUALP。

document 给 `(:navigable document)`；分层 scope（表格/公式）给
`(:scope document kind path)`。它只用于比较（`NAVIGABLE=`、`LOCATION=`），
不是内容的第二份存储。")
  (:method ((navigable t))
    ;; swallow-ok: focus summary is comparison metadata; failure falls back to default summary
    (let ((summary (ignore-errors
                     (navigable-focus-summary
                      navigable (navigable-default-position navigable)))))
      (if (and summary (getf summary :path))
          (list :scope (navigable-document navigable)
                (getf summary :kind) (getf summary :path))
          (list :navigable (navigable-document navigable))))))

(defun navigable= (first second)
  "两个 NAVIGABLE 是否是同一个 scope（结构比较，不是 EQ）。

table/formula 的 wrapper 每次 `navigable-at` 都新建，`EQ` 会把同一个 cell/token
判成两个 scope；`LOCATION=` 和 damage/stale 都必须用这个。"
  (or (eq first second)
      ;; 身份里可能有路径向量：EQUAL 对 vector 是 EQ，必须用 EQUALP。
      (equalp (navigable-identity first) (navigable-identity second))))

;;; ---------------------------------------------------------------------------
;;; 4. L1：cursor
;;; ---------------------------------------------------------------------------
;;;
;;; 破坏性操作（CURSOR-MOVE/SELECT）返回 cursor 本身；需要值的调用方用
;;; CURSOR-MOVED/SELECTED。CURSOR-MOVE 的默认方法按 MOVABLE-NEXT/PREV 实现，
;;; 适配器只需实现 navigable 的三个方法。CURSOR-ACTIVATE 返回 action/thunk，
;;; 由外层 transition 提交后执行，禁止在 cursor 操作栈上重入 transition。

(defgeneric cursor-move (cursor operation)
  (:documentation "按 OPERATION 移动 CURSOR（破坏性）；返回 cursor。"))

(defgeneric cursor-moved (cursor operation)
  (:documentation "按 OPERATION 计算新 location（纯）；不修改 CURSOR。"))

(defgeneric cursor-select (cursor operation)
  (:documentation "设置 anchor/marks（破坏性）；返回 cursor。"))

(defgeneric cursor-selected (cursor operation)
  (:documentation "纯查询 anchor/marks：返回 (values anchor marks)。"))

(defgeneric cursor-activate (cursor)
  (:documentation "返回 action/thunk；由 transition 提交后执行。"))

(defgeneric cursor-cancel (cursor)
  (:documentation "取消 cursor 的临时状态；返回 cursor。"))

(defgeneric cursor-jump (cursor location)
  (:documentation "跳到 LOCATION；返回 cursor。"))

(defgeneric cursor-transaction-active-p (cursor)
  (:documentation
   "CURSOR 上是否有未 commit/rollback 的预览事务。"))

(defgeneric cursor-begin-transaction (cursor)
  (:documentation "开始 preview 事务（记录 origin）。"))

(defgeneric cursor-preview (cursor location)
  (:documentation "preview 到 LOCATION，不提交。"))

(defgeneric cursor-commit (cursor)
  (:documentation "提交 preview：丢弃 origin。"))

(defgeneric cursor-rollback (cursor)
  (:documentation "回滚 preview：恢复 origin。"))

;;; ---------------------------------------------------------------------------
;;; 5. L3：view-services
;;; ---------------------------------------------------------------------------
;;;
;;; VIEW-LOCATION-GEOMETRY 是“只按 location 算几何”的热路径入口（每键 cursor-delta
;;; 用它，不构造临时 cursor）；VIEW-CURSOR-GEOMETRY 允许 view 读取 cursor 上的
;;; projection 提示（side/goal/prefix）。两者都返回 geometry-rect 列表或 NIL。

(defgeneric view-location-geometry (view location)
  (:documentation "LOCATION 在 VIEW 中的几何（geometry-rect 列表）。"))

(defgeneric view-cursor-geometry (view cursor)
  (:documentation "CURSOR 在 VIEW 中的当前几何（含 projection 提示）。"))

(defgeneric view-cursor-at-point (view x y space)
  (:documentation "SPACE 坐标 (X, Y) 命中的 cursor/location；未命中 NIL。"))

(defgeneric view-rect->cursor (view geometry-rect)
  (:documentation "GEOMETRY-RECT 对应的 cursor/location；必须与 geometry 互逆。"))

(defgeneric view-ensure-visible (view cursor)
  (:documentation "返回滚动量 + 锚点，不直接改滚动状态。"))

(defgeneric view-scroll (view cursor delta space)
  (:documentation "按 DELTA 滚动 SPACE；返回滚动量，不直接写 view 状态。"))

(defgeneric view-preferred-cell (view cursor hint)
  (:documentation "软换行 side / goal column 的受限提示；存在 projection state。"))

(defgeneric damage-between (view old-geometry new-geometry &key revision extra)
  (:documentation "旧/新几何的 damage 集合；geometry 不是 damage。"))

;;; ---------------------------------------------------------------------------
;;; 6. L2：frame / binding / transition
;;; ---------------------------------------------------------------------------
;;;
;;; CURRENT-BINDING 每帧恰好一个；FOCUS-FRAME 是 FM1.1 的离屏宿主，真 GUI frame
;;; 在 FM1.3 继承它或转发同样的方法。WITH-FOCUS-TRANSITION 是唯一事务入口。

(defgeneric current-binding (frame)
  (:documentation "FRAME 当前的 live binding；栈空 NIL。"))

(defgeneric frame-focus-state (frame)
  (:documentation "FRAME 的 OS 焦点：:active / :inactive（不含可见性）。"))

(defgeneric frame-visibility (frame)
  (:documentation
   "FRAME 的可见性：:visible / :obscured / :minimized / :hidden。

与 FRAME-FOCUS-STATE 正交：失焦不改可见性，最小化改可见性但保留 binding。")
  (:method ((frame t))
    (declare (ignore frame))
    :visible))

(defgeneric (setf frame-visibility) (value frame)
  (:documentation "设置 FRAME 的可见性；只改可见性，不搬 binding/port focus。"))

(defgeneric handle-frame-focus (frame state)
  (:documentation "OS/WM 焦点事件唯一入口；只改状态，不搬 binding。"))

;;; ---------------------------------------------------------------------------
;;; 7. 类型检查小工具
;;; ---------------------------------------------------------------------------
;;;
;;; CHECK-TYPE 展开成 TYPEP；这些包装只是把 deftype 名字和参数名固定下来，
;;; 让适配器/探针的失败信息一致。

(defun check-revision (value &optional (name 'revision))
  (check-type value revision name)
  value)

(defun check-generation (value &optional (name 'generation))
  (check-type value generation name)
  value)

(defun check-space (value &optional (name 'space))
  (check-type value space name)
  value)

(defun check-role (value &optional (name 'role))
  (check-type value role name)
  value)

(defun check-unit (value &optional (name 'unit))
  (check-type value unit name)
  value)

(defun check-reason (value &optional (name 'reason))
  (check-type value reason name)
  value)
