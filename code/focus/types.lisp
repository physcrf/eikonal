;;; types.lisp --- FM1.1 值类型与有身份的类，以及最小默认方法。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 原则（focus-model.md §2.1）：位置/几何/damage/计划/marker/快照是值
;;; （defstruct，不可变，:copier nil）；cursor/binding/view/transition 有身份
;;; （defclass）。值类型全部有 print-object；相等语义在这里写死。

(cl:in-package #:eikonal.focus)

;;; ---------------------------------------------------------------------------
;;; 1. 值类型
;;; ---------------------------------------------------------------------------

(defstruct (location (:copier nil) (:constructor make-location
                                                (&key navigable position
                                                      (revision 0))))
  "navigable 上的一个位置快照。POSITION 的表示由 navigable 自己决定。"
  (navigable nil)
  (position nil)
  (revision 0))

(defstruct (rect (:copier nil) (:constructor make-rect (x y width height)))
  "简单矩形（左上角 + 宽高）。不依赖 CLIM 的 region 类型。"
  (x 0)
  (y 0)
  (width 0)
  (height 0))

(defstruct (geometry-rect (:copier nil)
                          (:constructor make-geometry-rect
                              (&key rect (space :content) clip (role :caret))))
  "当前几何。不是 damage：damage 是旧/新几何的差（damage-rect）。"
  (rect nil)
  (space :content)
  (clip nil)
  (role :caret))

(defstruct (damage-rect (:copier nil)
                        (:constructor make-damage-rect
                            (&key geometry (revision 0))))
  "一条 damage：geometry + 产生它的 revision。"
  (geometry nil)
  (revision 0))

(defstruct (focus-state
                (:copier nil)
                (:constructor make-focus-state
                    (&key cursor-id location anchor selection-active-p goal marks
                          capabilities command-table event-target ime-policy
                          (revision 0) projection-state)))
  "一个 context 的不可变快照（FM4 F4.1）。

PROJECTION-STATE 是子环境自己的不透明快照（navigable-focus-state）；
其余槽是跨层可读的焦点状态。挂起 context 只存这个，不存 live cursor。"
  (cursor-id nil :read-only t)
  (location nil :read-only t)
  (anchor nil :read-only t)
  (selection-active-p nil :read-only t)
  (goal nil :read-only t)
  (marks '() :read-only t)
  (capabilities nil :read-only t)
  (command-table nil :read-only t)
  (event-target nil :read-only t)
  (ime-policy nil :read-only t)
  (revision 0 :read-only t)
  (projection-state nil :read-only t))

(defun focus-state= (a b)
  "两个 focus-state 快照的相等语义：location/selection/goal/命令表/子环境。"
  (and (eq (focus-state-cursor-id a) (focus-state-cursor-id b))
       (location= (focus-state-location a) (focus-state-location b))
       (equal (focus-state-anchor a) (focus-state-anchor b))
       (eql (focus-state-selection-active-p a)
            (focus-state-selection-active-p b))
       (equal (focus-state-goal a) (focus-state-goal b))
       (equal (focus-state-marks a) (focus-state-marks b))
       (equal (focus-state-capabilities a) (focus-state-capabilities b))
       (eq (focus-state-command-table a) (focus-state-command-table b))
       (eq (focus-state-event-target a) (focus-state-event-target b))
       (eq (focus-state-ime-policy a) (focus-state-ime-policy b))
       (eql (focus-state-revision a) (focus-state-revision b))
       (equal (focus-state-projection-state a)
              (focus-state-projection-state b))))

(defstruct (focus-path
                (:copier nil)
                (:constructor make-focus-path
                    (&key context-ids active-id (generation 0) states)))
  "root -> leaf 的 context-id 链 + 每层 focus-state 快照（FM4 F4.1）。"
  (context-ids '() :read-only t)
  (active-id nil :read-only t)
  (generation 0 :read-only t)
  (states '() :read-only t))

(defun focus-path= (a b)
  "path 的相等语义：同一条链、同一个 active、同一 generation。"
  (and (equal (focus-path-context-ids a) (focus-path-context-ids b))
       (eq (focus-path-active-id a) (focus-path-active-id b))
       (eql (focus-path-generation a) (focus-path-generation b))))

(defstruct (focus-plan (:copier nil)
                       (:constructor make-focus-plan
                           (&key from to from-path to-path reason (generation 0)
                                 (projection-status :complete)
                                 stack-operation cursor-change damage effects
                                 scroll ime overlays)))
  "一次焦点转移的纯值计划：只描述，不执行。

FM4 F4.6：FROM-PATH/TO-PATH 是 FOCUS-PATH 快照；FROM/TO 只是旧的 binding
快照兼容槽。PROJECTION-STATUS 为 :DEFERRED 时 path/state 已提交，投影下一帧
repair。"
  (from nil)
  (to nil)
  (from-path nil)
  (to-path nil)
  (reason :command)
  (generation 0)
  (projection-status :complete)
  (stack-operation nil)
  (cursor-change nil)
  (damage nil)
  (effects nil)
  (scroll nil)
  (ime nil)
  (overlays nil))

(defstruct (marker (:copier nil) (:constructor make-marker (&key location)))
  "跳转标记：location 快照；return 跨编辑仍可用（映射由调用方负责）。"
  (location nil))

(defstruct (cursor-delta (:copier nil)
                         (:constructor make-cursor-delta
                             (&key old new damage)))
  "每键移动的产物：old/new location + damage。不是 focus-transition。"
  (old nil)
  (new nil)
  (damage nil))

(defstruct (binding-snapshot (:copier nil)
                             (:constructor make-binding-snapshot
                                 (&key kind cursor-id location pane event-target
                                       command-table context-id (generation 0)
                                       anchor selection-active-p goal marks)))
  "binding 的不可变快照；transition/plan/trace 存它，不存 live binding。

UC2：叶子快照带 cursor 的 ANCHOR/SELECTION-ACTIVE-P/GOAL/MARKS，`focus-plan`
的 from/to 才能恢复选区与纵向 goal；LOCATION 仍是位置真相（值，不是 live alias）。"
  (kind nil :read-only t)
  (context-id nil :read-only t)
  (cursor-id nil :read-only t)
  (location nil :read-only t)
  (pane nil :read-only t)
  (event-target nil :read-only t)
  (command-table nil :read-only t)
  (generation 0 :read-only t)
  (anchor nil :read-only t)
  (selection-active-p nil :read-only t)
  (goal nil :read-only t)
  (marks '() :read-only t))

(defstruct (move-operation (:copier nil)
                           (:constructor make-move-operation
                               (&key unit direction (count 1))))
  "标准移动操作值：UNIT + 方向 + 次数。"
  (unit :character)
  (direction :next)
  (count 1))

(defstruct (select-operation (:copier nil)
                             (:constructor make-select-operation
                                 (&key kind position marks)))
  "标准选择操作值：:anchor / :mark / :clear。"
  (kind :clear)
  (position nil)
  (marks nil))

;;; FM2 §3.5：子环境返回的“移动计划”。不可变值；管理器提交它，子环境不写焦点。
(defstruct (focus-move (:copier nil)
                       (:constructor make-focus-move
                           (&key location boundary direction child
                                 child-position)))
  "一次子环境移动/命中的纯值计划。"
  (location nil)
  (boundary nil)                 ; NIL / :beginning / :end / :exit
  (direction nil)                ; :forward / :backward / :up / :down
  (child nil)                    ; 进入的嵌套 navigable
  (child-position nil))

;;; ---------------------------------------------------------------------------
;;; 2. 有身份的类
;;; ---------------------------------------------------------------------------

(defclass cursor ()
  ((id       :initarg :id       :initform (gensym "CURSOR-") :reader cursor-id)
   (location :initarg :location :initform nil :accessor cursor-location)
   (anchor   :initarg :anchor   :initform nil :accessor cursor-anchor)
   ;; UC1.4：选区是否活动。ANCHOR 是选区的另一端（位置值）；只有活动时
   ;; ANCHOR..LOCATION 才构成选区。site/pane/view-state 的 mark 都是它的投影。
   (selection-active-p :initarg :selection-active-p :initform nil
                       :accessor cursor-selection-active-p)
   (marks    :initarg :marks    :initform '() :accessor cursor-marks)
   (transaction-origin :initform nil :accessor %cursor-transaction-origin))
  (:documentation
   "指针：location + anchor + selection-active-p + marks。有身份；位置是值。
view-hints（软换行 side/prefix）不在 cursor 里；纵向 goal 是 TEXT-CURSOR 的状态。"))

(defun cursor-p (object)
  (typep object 'cursor))

(defun selection-active-p (cursor)
  "CURSOR 是否有活动选区（ANCHOR 的有效性标志）。

名字与 `focus-state` 的 `selection-active-p` 一致；`cursor-selection-active-p`
是同一个 accessor。
"
  (cursor-selection-active-p cursor))

(defun (setf selection-active-p) (value cursor)
  (setf (cursor-selection-active-p cursor) value))

(defclass text-cursor (cursor)
  ((goal :initarg :goal :initform nil :accessor cursor-goal))
  (:documentation
   "文本文档 cursor（FM1.5 落地）。GOAL 是纵向移动偏好（模型级，随 cursor 恢复）；
投影只读它，不再自己存一份。值的表示由使用它的移动单位决定（document surface
存 `(位置 . 像素 x)`，vendored site 存列号），同一 cursor 只属于一个 view。"))

(defun text-cursor-goal (cursor)
  "CURSOR 的纵向 goal；FM4 `focus-state` 用这个名字读写快照。"
  (cursor-goal cursor))

(defun (setf text-cursor-goal) (value cursor)
  (setf (cursor-goal cursor) value))
(defclass list-cursor (cursor) () (:documentation "列表/候选/选项 cursor（FM1.2/FM1.4）。"))
(defclass form-cursor (cursor) () (:documentation "表单字段 cursor（FM1.2）。"))

(defclass binding ()
  ((kind          :initarg :kind          :reader binding-kind)
   ;; FM4：binding 是 leaf 投影；context-id 指回 registry，不是 owner 栈。
   (context-id    :initarg :context-id    :initform nil :reader binding-context-id)
   (cursor        :initarg :cursor        :reader binding-cursor)
   (pane          :initarg :pane          :initform nil :reader binding-pane)
   (event-target  :initarg :event-target  :initform nil :reader binding-event-target)
   (command-table :initarg :command-table :initform nil :reader binding-command-table)
   (generation    :initarg :generation    :initform 0 :reader binding-generation)
   ;; UC2：叶子投影同时带走 cursor 的选区/goal 状态。这些是快照值（ANCHOR 是
   ;; LOCATION 值，MARKS 是位置列表），不是第二份 live 状态；恢复时写回 cursor。
   (anchor        :initarg :anchor        :initform nil :reader binding-anchor)
   (selection-active-p :initarg :selection-active-p :initform nil
                       :reader binding-selection-active-p)
   (goal          :initarg :goal          :initform nil :reader binding-goal)
   (marks         :initarg :marks         :initform '() :reader binding-marks))
  (:documentation "当前输入归属的 live 上下文；栈里存 live 对象，计划/日志存快照。"))

(defun binding-p (object)
  "OBJECT 是不是一个 live BINDING（叶子投影）。"
  (typep object 'binding))

(defclass view ()
  ()
  (:documentation "投影宿主。子类实现 view-* 协议；view 不写 cursor，也不写 scroll。"))

(defclass focus-transition ()
  ((status     :initform :pending :reader transition-status)
   (plan       :initarg :plan     :reader transition-plan)
   (journal    :initform '()      :accessor transition-journal)
   (generation :initarg :generation :initform 0 :reader transition-generation)
   (frame      :initarg :frame     :initform nil :reader %transition-frame))
  (:documentation
   "一次 binding 转移：:pending -> :committed 或 :aborted；持 plan 与 journal。"))

;;; ---------------------------------------------------------------------------
;;; 3. 相等与打印
;;; ---------------------------------------------------------------------------

(defun location= (first second)
  "位置快照相等：同一个 scope（NAVIGABLE=）、POSITION 相等、revision 相等。

scope 用结构比较：table/formula wrapper 每次读取都新建，EQ 会把同一个 cell/token
判成两个位置（UC1 §0.7）。"
  (and (location-p first)
       (location-p second)
       (navigable= (location-navigable first) (location-navigable second))
       ;; 位置比较交给 navigable 的 POSITION=：document/table/formula 各有一套；
       ;; 不同 wrapper 的位置是分别构造的值，EQUAL 对 struct 是 EQ，不能用。
       (position= (location-navigable first)
                  (location-position first)
                  (location-position second))
       (eql (location-revision first) (location-revision second))))

(defun rect= (first second)
  "矩形相等；NIL 与 NIL 视为相等（clip 可以没有）。"
  (cond ((and (null first) (null second)) t)
        ((or (null first) (null second)) nil)
        (t (and (rect-p first)
                (rect-p second)
                (= (rect-x first) (rect-x second))
                (= (rect-y first) (rect-y second))
                (= (rect-width first) (rect-width second))
                (= (rect-height first) (rect-height second))))))

(defun rect-contains-p (rect x y)
  (and (rect-p rect)
       (<= (rect-x rect) x (+ (rect-x rect) (rect-width rect)))
       (<= (rect-y rect) y (+ (rect-y rect) (rect-height rect)))))

(defun geometry= (first second)
  "几何相等：rect、space、clip、role 全同。"
  (and (geometry-rect-p first)
       (geometry-rect-p second)
       (rect= (geometry-rect-rect first) (geometry-rect-rect second))
       (eql (geometry-rect-space first) (geometry-rect-space second))
       (rect= (geometry-rect-clip first) (geometry-rect-clip second))
       (eql (geometry-rect-role first) (geometry-rect-role second))))

(defun damage= (first second)
  (and (damage-rect-p first)
       (damage-rect-p second)
       (geometry= (damage-rect-geometry first) (damage-rect-geometry second))
       (eql (damage-rect-revision first) (damage-rect-revision second))))

(defmethod print-object ((object location) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s r~a @~s"
            (if (location-navigable object) :navigable :nil)
            (location-revision object)
            (location-position object))))

(defmethod print-object ((object rect) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a,~a ~ax~a"
            (rect-x object) (rect-y object)
            (rect-width object) (rect-height object))))

(defmethod print-object ((object geometry-rect) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a ~s ~s"
            (geometry-rect-rect object)
            (geometry-rect-space object)
            (geometry-rect-role object))))

(defmethod print-object ((object damage-rect) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "r~a ~a"
            (damage-rect-revision object)
            (damage-rect-geometry object))))

(defmethod print-object ((object focus-move) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s~@[ ~s~]~@[ -> ~s~]"
            (focus-move-direction object)
            (focus-move-boundary object)
            (and (focus-move-location object)
                 (location-position (focus-move-location object))))))

(defmethod print-object ((object focus-plan) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s ~s -> ~s"
            (focus-plan-reason object)
            (and (focus-plan-from object) (binding-snapshot-kind (focus-plan-from object)))
            (and (focus-plan-to object) (binding-snapshot-kind (focus-plan-to object))))))

(defmethod print-object ((object binding-snapshot) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s cursor=~s pane=~s r~a"
            (binding-snapshot-kind object)
            (binding-snapshot-cursor-id object)
            (binding-snapshot-pane object)
            (binding-snapshot-generation object))))

(defmethod print-object ((object cursor) stream)
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~s ~a"
            (cursor-id object)
            (if (cursor-location object)
                (format nil "@~s r~a"
                        (location-position (cursor-location object))
                        (location-revision (cursor-location object)))
                "@detached"))))

(defmethod print-object ((object binding) stream)
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~s pane=~s cursor=~s"
            (binding-kind object) (binding-pane object)
            (and (binding-cursor object) (cursor-id (binding-cursor object))))))

(defmethod print-object ((object focus-transition) stream)
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~s gen=~a journal=~a"
            (transition-status object)
            (transition-generation object)
            (length (transition-journal object)))))

;;; ---------------------------------------------------------------------------
;;; 4. L0 默认方法
;;; ---------------------------------------------------------------------------
;;;
;;; 适配器至少实现 NAVIGABLE-NEXT/PREV/ITEM-AT/REVISION；其余有安全默认。

(defmethod navigable-capabilities ((navigable t)) '())
(defmethod navigable-item-at ((navigable t) position)
  (declare (ignore navigable position))
  nil)
(defmethod navigable-enter ((navigable t) position)
  (declare (ignore navigable position))
  nil)
(defmethod navigable-revision ((navigable t))
  (declare (ignore navigable))
  0)
(defmethod position= ((navigable t) first second)
  (declare (ignore navigable))
  (equal first second))

;;; ---------------------------------------------------------------------------
;;; 4b. FM2 子环境协议的安全默认
;;; ---------------------------------------------------------------------------
;;;
;;; 未实现可选方法的子环境照常工作：可聚焦、无默认落点、移动退化成
;;; NAVIGABLE-NEXT/PREV、不能命中/嵌套/快照。管理器只调这些通用入口。

(defmethod navigable-focus-mode ((navigable t))
  (declare (ignore navigable))
  :caret)

(defmethod navigable-default-position ((navigable t))
  (declare (ignore navigable))
  nil)

(defun %focus-move-step (navigable position direction unit)
  "返回 (values next-position at-boundary-p)。"
  (let ((next (ecase direction
                ((:forward :down) (navigable-next navigable position unit))
                ((:backward :up) (navigable-prev navigable position unit)))))
    (values next (null next))))

(defmethod navigable-focus-move ((navigable t) position direction unit
                                 &key (count 1))
  "默认按 NEXT/PREV 走 COUNT 步；到头返回 :beginning / :end 的 FOCUS-MOVE。

COUNT 必须是非负整数；0 步只返回当前位置（无边界）。子环境可覆盖成
:cell/:token 等单位，或返回 :exit 表示“该离开这个嵌套环境了”。"
  (check-type direction focus-direction)
  (check-type count (integer 0 *))
  (check-type unit unit)
  (let ((current position)
        (boundary nil))
    (loop repeat count
          do (multiple-value-bind (next at-boundary-p)
                 (%focus-move-step navigable current direction unit)
               (cond (at-boundary-p
                      (setf boundary (if (member direction '(:forward :down))
                                         :end
                                         :beginning))
                      (return))
                     (t (setf current next)))))
    (make-focus-move
     :location (make-location :navigable navigable
                              :position current
                              :revision (navigable-revision navigable))
     :boundary boundary
     :direction direction)))

(defmethod navigable-hit-test ((navigable t) x y space)
  (declare (ignore navigable x y space))
  nil)

(defmethod navigable-exit ((navigable t) position)
  (declare (ignore navigable position))
  nil)

(defmethod navigable-focus-state ((navigable t) position)
  (declare (ignore navigable position))
  nil)

(defmethod navigable-restore-focus-state ((navigable t) state)
  (declare (ignore navigable state))
  nil)

(defmethod navigable-clamp-position ((navigable t) position)
  (declare (ignore navigable))
  position)

(defmethod navigable-describe-focus ((navigable t))
  (declare (ignore navigable))
  nil)

;;; ---------------------------------------------------------------------------
;;; 5. L1 默认方法
;;; ---------------------------------------------------------------------------

(defun %navigable-position (cursor)
  (and (cursor-location cursor) (location-position (cursor-location cursor))))

(defun %cursor-navigable (cursor)
  (and (cursor-location cursor) (location-navigable (cursor-location cursor))))

(defmethod cursor-move ((cursor cursor) (operation move-operation))
  "破坏性移动：按 navigable 的 NEXT/PREV 走 COUNT 步。到头停在原地。"
  (check-type (move-operation-unit operation) unit)
  (check-type (move-operation-count operation) (integer 1 *))
  (let ((navigable (%cursor-navigable cursor)))
    (when navigable
      (let ((position (%navigable-position cursor))
            (step (ecase (move-operation-direction operation)
                    (:next #'navigable-next)
                    (:prev #'navigable-prev)))
            (unit (move-operation-unit operation)))
        (loop repeat (move-operation-count operation)
              for next = (funcall step navigable position unit)
              while next
              do (setf position next))
        (unless (equal position (%navigable-position cursor))
          (setf (cursor-location cursor)
                (make-location :navigable navigable
                               :position position
                               :revision (navigable-revision navigable)))))))
  cursor)

(defmethod cursor-moved ((cursor cursor) (operation move-operation))
  "纯移动：在副本上做 CURSOR-MOVE，返回新 location；原 cursor 不动。"
  (cursor-location (cursor-move (copy-cursor cursor) operation)))

(defmethod cursor-select ((cursor cursor) (operation select-operation))
  (ecase (select-operation-kind operation)
    (:anchor
     ;; UC1.4：选区只有一个写者。设锚点即活动选区；selection-active-p 是
     ;; anchor 的有效性标志，site/pane 的 mark-active-p 都是它的投影。
     (setf (cursor-anchor cursor) (select-operation-position operation)
           (cursor-selection-active-p cursor) t))
    (:mark
     (let ((position (select-operation-position operation)))
       (if (member position (cursor-marks cursor) :test #'equal)
           (setf (cursor-marks cursor)
                 (remove position (cursor-marks cursor) :test #'equal))
           (push position (cursor-marks cursor)))))
    (:clear
     (setf (cursor-anchor cursor) nil
           (cursor-selection-active-p cursor) nil
           (cursor-marks cursor) nil)))
  cursor)

(defmethod cursor-selected ((cursor cursor) operation)
  (declare (ignore operation))
  (values (cursor-anchor cursor) (cursor-marks cursor)))

(defmethod cursor-activate ((cursor cursor))
  "默认：返回一个空 thunk。适配器返回真正要执行的 action，由 transition 提交后调。"
  (lambda () (values cursor)))

(defmethod cursor-cancel ((cursor cursor))
  cursor)

(defmethod cursor-jump ((cursor cursor) location)
  (check-type location location)
  (setf (cursor-location cursor) location)
  cursor)

(defmethod cursor-transaction-active-p ((cursor cursor))
  (not (null (%cursor-transaction-origin cursor))))

(defmethod cursor-begin-transaction ((cursor cursor))
  (setf (%cursor-transaction-origin cursor) (cursor-location cursor))
  cursor)

(defmethod cursor-preview ((cursor cursor) location)
  (check-type location location)
  (setf (cursor-location cursor) location)
  cursor)

(defmethod cursor-commit ((cursor cursor))
  (setf (%cursor-transaction-origin cursor) nil)
  cursor)

(defmethod cursor-rollback ((cursor cursor))
  (let ((origin (%cursor-transaction-origin cursor)))
    (when origin
      (setf (cursor-location cursor) origin))
    (setf (%cursor-transaction-origin cursor) nil))
  cursor)

(defun copy-cursor (cursor)
  "浅拷贝 cursor（新身份、同一 location 值）；用于 CURSOR-MOVED 的纯语义。

UC1.4：选区标志与 goal 也是 cursor 状态，拷贝时一起带走；site/pane 不再另存。
"
  (check-type cursor cursor)
  (let ((copy (make-instance (class-of cursor)
                             :id (gensym "CURSOR-")
                             :location (cursor-location cursor)
                             :anchor (cursor-anchor cursor)
                             :selection-active-p
                             (cursor-selection-active-p cursor)
                             :marks (copy-list (cursor-marks cursor)))))
    (when (typep copy 'text-cursor)
      (setf (cursor-goal copy) (cursor-goal cursor)))
    copy))
