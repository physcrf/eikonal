;;; types.lisp --- FM1.1 值类型与有身份的类，以及最小默认方法。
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

(defstruct (focus-plan (:copier nil)
                       (:constructor make-focus-plan
                           (&key from to reason (generation 0)
                                 stack-operation cursor-change damage effects
                                 scroll ime overlays)))
  "一次 binding 转移的纯值计划：只描述，不执行。"
  (from nil)
  (to nil)
  (reason :command)
  (generation 0)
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
                                       command-table (generation 0))))
  "binding 的不可变快照；transition/plan/trace 存它，不存 live binding。"
  (kind nil :read-only t)
  (cursor-id nil :read-only t)
  (location nil :read-only t)
  (pane nil :read-only t)
  (event-target nil :read-only t)
  (command-table nil :read-only t)
  (generation 0 :read-only t))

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

;;; ---------------------------------------------------------------------------
;;; 2. 有身份的类
;;; ---------------------------------------------------------------------------

(defclass cursor ()
  ((id       :initarg :id       :initform (gensym "CURSOR-") :reader cursor-id)
   (location :initarg :location :initform nil :accessor cursor-location)
   (anchor   :initarg :anchor   :initform nil :accessor cursor-anchor)
   (marks    :initarg :marks    :initform '() :accessor cursor-marks)
   (transaction-origin :initform nil :accessor %cursor-transaction-origin))
  (:documentation
   "指针：location + anchor + marks。有身份；位置是值。view-hints 不在 cursor 里。"))

(defun cursor-p (object)
  (typep object 'cursor))

(defclass text-cursor (cursor) () (:documentation "文本文档 cursor（FM1.5 落地）。"))
(defclass list-cursor (cursor) () (:documentation "列表/候选/选项 cursor（FM1.2/FM1.4）。"))
(defclass form-cursor (cursor) () (:documentation "表单字段 cursor（FM1.2）。"))

(defclass binding ()
  ((kind          :initarg :kind          :reader binding-kind)
   (cursor        :initarg :cursor        :reader binding-cursor)
   (pane          :initarg :pane          :initform nil :reader binding-pane)
   (event-target  :initarg :event-target  :initform nil :reader binding-event-target)
   (command-table :initarg :command-table :initform nil :reader binding-command-table)
   (generation    :initarg :generation    :initform 0 :reader binding-generation))
  (:documentation "当前输入归属的 live 上下文；栈里存 live 对象，计划/日志存快照。"))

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
  "位置快照相等：同一个 navigable（EQ）、POSITION 相等、revision 相等。"
  (and (location-p first)
       (location-p second)
       (eq (location-navigable first) (location-navigable second))
       (equal (location-position first) (location-position second))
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
     (setf (cursor-anchor cursor) (select-operation-position operation)))
    (:mark
     (let ((position (select-operation-position operation)))
       (if (member position (cursor-marks cursor) :test #'equal)
           (setf (cursor-marks cursor)
                 (remove position (cursor-marks cursor) :test #'equal))
           (push position (cursor-marks cursor)))))
    (:clear
     (setf (cursor-anchor cursor) nil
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
  "浅拷贝 cursor（新身份、同一 location 值）；用于 CURSOR-MOVED 的纯语义。"
  (check-type cursor cursor)
  (make-instance (class-of cursor)
                 :id (gensym "CURSOR-")
                 :location (cursor-location cursor)
                 :anchor (cursor-anchor cursor)
                 :marks (copy-list (cursor-marks cursor))))
