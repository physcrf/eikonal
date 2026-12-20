;;; tests.lisp --- FM1.1 纯层套件：类型/值语义/几何互逆/damage/事务/
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;; 非局部退出回滚/条件/restart/frame 焦点/热路径不构造 transition。
;;;
;;; 不加载 CLIM、不开窗；假 list/tree navigable + 假 view 是协议 fixture。
;;; 运行：asdf:test-system "eikonal.focus" 或 dev/probes/check-focus-protocol.lisp。

(cl:defpackage #:eikonal.focus.tests
  (:use #:common-lisp #:fiveam #:eikonal.focus)
  ;; eikonal.focus 的 SPACE 是焦点坐标空间，不是 CL 的空白字符类型。
  (:shadowing-import-from #:eikonal.focus #:space)
  (:export #:run-focus-tests))

(cl:in-package #:eikonal.focus.tests)

(def-suite :focus
  :description "eikonal.focus：FM1.1 模型原语、事务形态与 damage 代数")

(in-suite :focus)

(defun run-focus-tests ()
  (let ((results (5am:run :focus)))
    (5am:explain! results)
    (5am:results-status results)))

;;; ---------------------------------------------------------------------------
;;; fixture：假 list navigable + 假 view
;;; ---------------------------------------------------------------------------

(defclass fake-list ()
  ((items :initarg :items :accessor fake-list-items)
   (revision :initform 0 :accessor fake-list-revision)))

(defun make-fake-list (&key (count 10))
  (make-instance 'fake-list
                 :items (coerce (loop for index below count
                                      collect (format nil "item-~d" index))
                                'vector)))

(defmethod navigable-next ((navigable fake-list) position (unit (eql :item)))
  (when (< position (1- (length (fake-list-items navigable))))
    (1+ position)))

(defmethod navigable-prev ((navigable fake-list) position (unit (eql :item)))
  (when (plusp position)
    (1- position)))

(defmethod navigable-item-at ((navigable fake-list) position)
  (and (integerp position)
       (<= 0 position)
       (< position (length (fake-list-items navigable)))
       (aref (fake-list-items navigable) position)))

(defmethod navigable-capabilities ((navigable fake-list))
  '(:item))

(defmethod navigable-revision ((navigable fake-list))
  (fake-list-revision navigable))

(defmethod position= ((navigable fake-list) first second)
  (declare (ignore navigable))
  (= first second))

(defclass fake-tree ()
  ((children :initarg :children :reader fake-tree-children)
   (revision :initform 1 :accessor fake-tree-revision)))

(defun make-fake-tree ()
  (make-instance 'fake-tree
                 :children (vector (vector "a0" "a1" "a2")
                                   (vector "b0" "b1"))))

(defun fake-tree-node (navigable path)
  "PATH 逐层下钻；返回节点（向量或字符串）。"
  (let ((node navigable))
    (dolist (index path)
      (setf node (if (typep node 'fake-tree)
                     (aref (fake-tree-children node) index)
                     (aref node index))))
    node))

(defmethod navigable-next ((navigable fake-tree) position (unit (eql :item)))
  (let ((node (and (listp position) (fake-tree-node navigable (butlast position)))))
    (when (and node (vectorp node))
      (let ((index (1+ (car (last position)))))
        (when (< index (length node))
          (append (butlast position) (list index)))))))

(defmethod navigable-prev ((navigable fake-tree) position (unit (eql :item)))
  (let ((node (and (listp position) (fake-tree-node navigable (butlast position)))))
    (when (and node (vectorp node))
      (let ((index (1- (car (last position)))))
        (when (>= index 0)
          (append (butlast position) (list index)))))))

(defmethod navigable-item-at ((navigable fake-tree) position)
  (handler-case (fake-tree-node navigable position)
    (type-error () nil)
    (error () nil)))

(defmethod navigable-enter ((navigable fake-tree) position)
  (let ((node (and (listp position) (fake-tree-node navigable position))))
    (when (vectorp node)
      (values navigable (append position (list 0))))))

(defmethod navigable-capabilities ((navigable fake-tree))
  '(:item))

(defmethod navigable-revision ((navigable fake-tree))
  (fake-tree-revision navigable))

(defmethod position= ((navigable fake-tree) first second)
  (declare (ignore navigable))
  (equal first second))

(defclass fake-list-view (view)
  ((navigable :initarg :navigable :reader fake-list-view-navigable)
   (row-height :initform 20 :reader fake-list-view-row-height)
   (width :initform 200 :reader fake-list-view-width)
   (viewport-height :initform 100 :reader fake-list-view-viewport-height)
   (scroll :initform 0 :accessor fake-list-view-scroll)))

(defun make-fake-list-view (&optional (count 10))
  (make-instance 'fake-list-view :navigable (make-fake-list :count count)))

(defmethod view-location-geometry ((view fake-list-view) location)
  (let* ((index (location-position location))
         (height (fake-list-view-row-height view))
         (y (- (* index height) (fake-list-view-scroll view))))
    (list (make-geometry-rect
           :rect (make-rect 0 y (fake-list-view-width view) height)
           :space :content
           :clip (make-rect 0 0 (fake-list-view-width view)
                            (fake-list-view-viewport-height view))
           :role :caret))))

(defmethod view-cursor-at-point ((view fake-list-view) x y space)
  (declare (ignore space))
  (let* ((height (fake-list-view-row-height view))
         (index (floor (+ y (fake-list-view-scroll view)) height))
         (count (length (fake-list-items (fake-list-view-navigable view)))))
    (when (and (<= 0 index) (< index count))
      (make-location :navigable (fake-list-view-navigable view)
                     :position index
                     :revision (navigable-revision (fake-list-view-navigable view))))))

(defmethod view-rect->cursor ((view fake-list-view) geometry-rect)
  (let ((rect (geometry-rect-rect geometry-rect)))
    (view-cursor-at-point view (rect-x rect) (rect-y rect) (geometry-rect-space geometry-rect))))

(defmethod view-ensure-visible ((view fake-list-view) cursor)
  (let* ((rect (geometry-rect-rect
                (first (view-location-geometry view (cursor-location cursor)))))
         (top (rect-y rect))
         (bottom (+ top (rect-height rect)))
         (view-bottom (fake-list-view-viewport-height view)))
    (cond ((< top 0) (list :delta top :anchor :top))
          ((> bottom view-bottom) (list :delta (- bottom view-bottom) :anchor :bottom))
          (t nil))))

(defmethod view-scroll ((view fake-list-view) cursor delta space)
  (declare (ignore cursor space))
  (incf (fake-list-view-scroll view) delta)
  delta)

(defmethod view-preferred-cell ((view fake-list-view) cursor hint)
  (declare (ignore view cursor))
  hint)

(defclass fake-tree-view (view)
  ((navigable :initarg :navigable :reader fake-tree-view-navigable)))

(defun make-fake-tree-view ()
  (make-instance 'fake-tree-view :navigable (make-fake-tree)))

(defmethod view-location-geometry ((view fake-tree-view) location)
  (let* ((path (location-position location))
         (row (first path))
         (column (second path)))
    (list (make-geometry-rect
           :rect (make-rect (* row 100) (* column 20) 90 18)
           :space :content
           :clip (make-rect 0 0 200 100)
           :role :caret))))

(defmethod view-cursor-at-point ((view fake-tree-view) x y space)
  (declare (ignore space))
  (let ((row (floor x 100))
        (column (floor y 20)))
    (when (and (<= 0 row 1) (<= 0 column 3))
      (let ((navigable (fake-tree-view-navigable view))
            (path (list row column)))
        (when (navigable-item-at navigable path)
          (make-location :navigable navigable :position path
                         :revision (navigable-revision navigable)))))))

(defmethod view-rect->cursor ((view fake-tree-view) geometry-rect)
  (let ((rect (geometry-rect-rect geometry-rect)))
    (view-cursor-at-point view (rect-x rect) (rect-y rect) :content)))

;;; ---------------------------------------------------------------------------
;;; fixture：会失败的 frame（验证 apply 中途出错 → abort/undo）
;;; ---------------------------------------------------------------------------

(defclass erroring-frame (focus-frame) ())

(defmethod eikonal.focus::%frame-damage-apply ((frame erroring-frame) damage)
  (if damage
      (error "damage boom")
      (call-next-method)))

;;; ---------------------------------------------------------------------------
;;; 1. 类型词汇
;;; ---------------------------------------------------------------------------

(test type-vocabulary
  (is (typep 0 'revision))
  (is (typep 42 'revision))
  (is (not (typep -1 'revision)))
  (is (typep 3 'generation))
  (is (not (typep -3 'generation)))
  (is (typep :pane 'space))
  (is (not (typep :window 'space)))
  (is (typep :preview-caret 'role))
  (is (not (typep :cursor 'role)))
  (is (typep :match 'unit))
  (is (not (typep :pixel 'unit)))
  (is (typep :modal-push 'reason))
  (is (not (typep :magic 'reason)))
  (is (= 3 (check-revision 3)))
  (signals type-error (check-revision -1))
  (is (eq :pane (check-space :pane)))
  (signals type-error (check-space :window))
  (is (eq :caret (check-role :caret)))
  (signals type-error (check-role :cursor))
  (is (eq :item (check-unit :item)))
  (signals type-error (check-unit :pixel))
  (is (eq :mouse (check-reason :mouse)))
  (signals type-error (check-reason :magic)))

;;; ---------------------------------------------------------------------------
;;; 2. 值语义与打印
;;; ---------------------------------------------------------------------------

(test value-semantics
  (let* ((navigable (make-fake-list))
         (first (make-location :navigable navigable :position 1 :revision 4))
         (same (make-location :navigable navigable :position 1 :revision 4))
         (other-rev (make-location :navigable navigable :position 1 :revision 5))
         (other-pos (make-location :navigable navigable :position 2 :revision 4))
         (other-nav (make-location :navigable (make-fake-list) :position 1 :revision 4)))
    (is (location= first same))
    (is (not (location= first other-rev)))
    (is (not (location= first other-pos)))
    (is (not (location= first other-nav)))
    (is (not (fboundp 'eikonal.focus::copy-location))
        "location 是 :copier nil，不暴露 copier")
    (let ((text (format nil "~a" first)))
      (is (search "LOCATION" (string-upcase text)))
      (is (search "R4" (string-upcase text)))))
  (let* ((rect (make-rect 1 2 3 4))
         (geometry (make-geometry-rect :rect rect :space :content :role :caret))
         (same (make-geometry-rect :rect (make-rect 1 2 3 4) :space :content :role :caret))
         (other (make-geometry-rect :rect rect :space :pane :role :caret)))
    (is (rect= rect (make-rect 1 2 3 4)))
    (is (geometry= geometry same))
    (is (not (geometry= geometry other)))
    (is (damage= (make-damage-rect :geometry geometry :revision 9)
                 (make-damage-rect :geometry same :revision 9)))
    (is (not (damage= (make-damage-rect :geometry geometry :revision 9)
                      (make-damage-rect :geometry geometry :revision 10))))))

;;; ---------------------------------------------------------------------------
;;; 3. cursor：破坏性 vs 纯、边界、选择、preview
;;; ---------------------------------------------------------------------------

(test cursor-move-pure-vs-destructive
  (let* ((navigable (make-fake-list :count 5))
         (cursor (make-instance 'list-cursor
                                :location (make-location :navigable navigable
                                                         :position 2 :revision 0))))
    (is (= 3 (location-position
              (cursor-moved cursor (make-move-operation :unit :item :direction :next)))))
    (is (= 2 (location-position (cursor-location cursor)))
        "cursor-moved 不改原 cursor")
    (is (eq cursor (cursor-move cursor (make-move-operation :unit :item :direction :next))))
    (is (= 3 (location-position (cursor-location cursor)))
        "cursor-move 是破坏性")
    ;; 到头：NEXT/PREV 总函数返回 NIL，cursor 停在原地。
    (is (eq cursor (cursor-move cursor (make-move-operation :unit :item :direction :next
                                                           :count 100))))
    (is (= 4 (location-position (cursor-location cursor))))
    (is (eq cursor (cursor-move cursor (make-move-operation :unit :item :direction :prev
                                                           :count 100))))
    (is (= 0 (location-position (cursor-location cursor))))))

(test cursor-select-and-jump
  (let* ((navigable (make-fake-list :count 5))
         (cursor (make-instance 'list-cursor
                                :location (make-location :navigable navigable
                                                         :position 1 :revision 0))))
    (cursor-select cursor (make-select-operation :kind :anchor :position 2))
    (cursor-select cursor (make-select-operation :kind :mark :position 3))
    (multiple-value-bind (anchor marks) (cursor-selected cursor nil)
      (is (= 2 anchor))
      (is (equal '(3) marks)))
    (cursor-select cursor (make-select-operation :kind :mark :position 3))
    (multiple-value-bind (anchor marks) (cursor-selected cursor nil)
      (is (= 2 anchor))
      (is (null marks))
      "同一 mark 再来一次是取消")
    (cursor-select cursor (make-select-operation :kind :clear))
    (multiple-value-bind (anchor marks) (cursor-selected cursor nil)
      (is (null anchor))
      (is (null marks)))
    (let ((target (make-location :navigable navigable :position 4 :revision 2)))
      (cursor-jump cursor target)
      (is (location= target (cursor-location cursor))))
    (signals type-error
      (cursor-jump cursor :not-a-location))))

(test cursor-preview-transaction
  (let* ((navigable (make-fake-list :count 5))
         (origin (make-location :navigable navigable :position 1 :revision 0))
         (cursor (make-instance 'list-cursor :location origin)))
    (cursor-begin-transaction cursor)
    (cursor-preview cursor (make-location :navigable navigable :position 3 :revision 0))
    (is (= 3 (location-position (cursor-location cursor))))
    (cursor-rollback cursor)
    (is (location= origin (cursor-location cursor)))
    (cursor-begin-transaction cursor)
    (cursor-preview cursor (make-location :navigable navigable :position 4 :revision 0))
    (cursor-commit cursor)
    (is (= 4 (location-position (cursor-location cursor))))
    (cursor-rollback cursor)
    (is (= 4 (location-position (cursor-location cursor)))
        "commit 后 rollback 不再回 origin")))

;;; ---------------------------------------------------------------------------
;;; 4. 几何 ↔ 命中 ↔ 矩形互逆
;;; ---------------------------------------------------------------------------

(test geometry-point-rect-involution-list
  (let* ((view (make-fake-list-view 10))
         (navigable (fake-list-view-navigable view))
         (cursor (make-instance 'list-cursor
                                :location (make-location :navigable navigable
                                                         :position 0 :revision 0))))
    (dotimes (index 10)
      (let* ((location (make-location :navigable navigable
                                      :position index :revision 0))
             (geometry (first (view-location-geometry view location)))
             (rect (geometry-rect-rect geometry))
             (hit (view-rect->cursor view geometry))
             (point-hit (view-cursor-at-point
                         view
                         (+ (rect-x rect) (floor (rect-width rect) 2))
                         (+ (rect-y rect) (floor (rect-height rect) 2))
                         :content)))
        (is (location= location hit))
        (is (location= location point-hit))
        (is (geometry= geometry (first (view-cursor-geometry view cursor))))
        (cursor-move cursor (make-move-operation :unit :item :direction :next))))))

(test geometry-point-rect-involution-tree
  (let* ((view (make-fake-tree-view))
         (navigable (fake-tree-view-navigable view))
         (paths '((0 0) (0 1) (0 2) (1 0) (1 1))))
    (dolist (path paths)
      (let* ((location (make-location :navigable navigable :position path :revision 1))
             (geometry (first (view-location-geometry view location)))
             (rect (geometry-rect-rect geometry))
             (hit (view-rect->cursor view geometry)))
        (is (equal path (location-position hit)))
        (is (location= location hit))
        (is (<= (rect-x rect) (rect-x rect)))
        (is (plusp (rect-width rect)))))))

;;; ---------------------------------------------------------------------------
;;; 5. damage 代数
;;; ---------------------------------------------------------------------------

(test damage-between-old-new
  (let* ((view (make-fake-list-view))
         (navigable (fake-list-view-navigable view))
         (old (first (view-location-geometry
                      view (make-location :navigable navigable
                                          :position 0 :revision 3))))
         (new (first (view-location-geometry
                      view (make-location :navigable navigable
                                          :position 1 :revision 4))))
         (damage (damage-between view old new :revision 4)))
    (is (= 2 (length damage)))
    (is (every (lambda (entry) (= 4 (damage-rect-revision entry))) damage))
    (is (some (lambda (entry) (geometry= old (damage-rect-geometry entry))) damage))
    (is (some (lambda (entry) (geometry= new (damage-rect-geometry entry))) damage))
    (is (damage-contains-p damage 0 10 :space :content))
    (is (damage-contains-p damage 0 30 :space :content))
    (is (not (damage-contains-p damage 0 10 :space :pane)))
    (let ((same (damage-between view old old :revision 4)))
      (is (null same))
      (let ((extra (make-geometry-rect :rect (make-rect 0 0 5 5)
                                       :space :content :role :selection)))
        (is (= 1 (length (damage-between view old old :revision 4 :extra (list extra))))
            "geometry 不变时 extra 仍进 damage")))))

(test damage-union-and-cover
  (let* ((view (make-fake-list-view))
         (navigable (fake-list-view-navigable view))
         (a (first (view-location-geometry
                    view (make-location :navigable navigable :position 0 :revision 0))))
         (b (first (view-location-geometry
                    view (make-location :navigable navigable :position 1 :revision 0))))
         (damage (damage-union (damage-between view a b :revision 1)
                               (damage-between view a b :revision 1))))
    (is (= 2 (length damage)) "并集按 geometry+revision 去重")
    (let ((cover (damage-cover damage :space :content)))
      (is (rect-p cover))
      (is (= 0 (rect-x cover)))
      (is (= 0 (rect-y cover)))
      (is (= 200 (rect-width cover)))
      (is (= 40 (rect-height cover))))
    (is (damage-empty-p nil))
    (is (not (damage-empty-p damage)))))

;;; ---------------------------------------------------------------------------
;;; 6. cursor-delta 与热路径
;;; ---------------------------------------------------------------------------

(test cursor-delta-and-hot-path
  (let* ((view (make-fake-list-view))
         (navigable (fake-list-view-navigable view))
         (old (make-location :navigable navigable :position 0 :revision 0))
         (new (make-location :navigable navigable :position 1 :revision 1))
         (transitions eikonal.focus::*focus-transition-count*)
         (plans eikonal.focus::*focus-plan-count*)
         (deltas eikonal.focus::*cursor-delta-count*))
    (let ((delta (make-cursor-delta-between view old new)))
      (is (location= old (cursor-delta-old delta)))
      (is (location= new (cursor-delta-new delta)))
      (is (= 2 (length (cursor-delta-damage delta))))
      (is (= (1+ deltas) eikonal.focus::*cursor-delta-count*)))
    (dotimes (index 500)
      (declare (ignore index))
      (make-cursor-delta-between
       view
       (make-location :navigable navigable :position 0 :revision 0)
       (make-location :navigable navigable :position 1 :revision 1)))
    (is (= transitions eikonal.focus::*focus-transition-count*)
        "每键不构造 focus-transition")
    (is (= plans eikonal.focus::*focus-plan-count*)
        "每键不构造 focus-plan")))

;;; ---------------------------------------------------------------------------
;;; 7. transition：apply/commit 与可观测
;;; ---------------------------------------------------------------------------

(defun make-registered-cursor (frame navigable position &key (class 'list-cursor))
  (let ((cursor (make-instance class
                               :location (make-location :navigable navigable
                                                        :position position
                                                        :revision 0))))
    (register-cursor frame cursor)
    cursor))

(test transition-apply-and-commit
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor (make-registered-cursor frame navigable 2))
         (rect (make-rect 0 40 200 20))
         (geometry (make-geometry-rect :rect rect :space :content :role :caret))
         (damage (list (make-damage-rect :geometry geometry :revision 2))))
    (activate-binding frame cursor
                      :kind :editor
                      :pane :pane-1
                      :event-target :pane-1
                      :command-table :editor-table
                      :reason :command
                      :damage damage
                      :ime '(:op :close)
                      :scroll '(:delta 0)
                      :overlays '(:push :question))
    (is (eq cursor (binding-cursor (current-binding frame))))
    (is (eq :pane-1 (binding-pane (current-binding frame))))
    (is (eq :editor-table (binding-command-table (current-binding frame))))
    (is (cursor-active-p frame cursor))
    (is (eq :pane-1 (eikonal.focus::%frame-port-focus frame)))
    (is (= 1 (frame-focus-generation frame)))
    (is (eq :committed (transition-status (frame-last-transition frame))))
    (is (= 1 (length (eikonal.focus::%frame-damage-log frame))))
    (is (member '(:op :close) (eikonal.focus::%frame-ime-log frame) :test #'equal))
    (is (some (lambda (entry) (eq :position (first entry)))
              (eikonal.focus::%frame-ime-log frame)))
    (is (equal '(:push :question) (first (eikonal.focus::%frame-overlay-log frame))))
    (let ((plan (transition-plan (frame-last-transition frame))))
      (is (null (focus-plan-from plan)))
      (is (eq :editor (binding-snapshot-kind (focus-plan-to plan))))
      (is (location= (cursor-location cursor) (binding-snapshot-location (focus-plan-to plan))))
      (is (eq :command (focus-plan-reason plan)))
      (is (eq :replace (focus-plan-stack-operation plan))))))

;;; ---------------------------------------------------------------------------
;;; 8. 非局部退出：error / throw / return-from 都回滚
;;; ---------------------------------------------------------------------------

(defun snapshot-of (binding)
  (eikonal.focus::%snapshot-binding binding))

(test transition-nonlocal-exits
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor-a (make-registered-cursor frame navigable 1))
         (cursor-b (make-registered-cursor frame navigable 3)))
    (activate-binding frame cursor-a :kind :editor :pane :pane-a :event-target :pane-a)
    (let* ((binding-a (current-binding frame))
           (snapshot-b (make-binding-snapshot :kind :editor
                                              :cursor-id (cursor-id cursor-b)
                                              :location (cursor-location cursor-b)
                                              :pane :pane-b
                                              :event-target :pane-b
                                              :command-table :editor-table
                                              :generation 1))
           (generation (frame-focus-generation frame)))
      ;; error
      (handler-case
          (with-focus-transition (frame snapshot-b :reason :command)
            (error "body boom"))
        (error () nil))
      (is (eq binding-a (current-binding frame)))
      (is (eq :pane-a (eikonal.focus::%frame-port-focus frame)))
      (is (= generation (frame-focus-generation frame)))
      ;; throw
      (is (eq :thrown
              (catch 'focus-exit
                (with-focus-transition (frame snapshot-b :reason :command)
                  (throw 'focus-exit :thrown)))))
      (is (eq binding-a (current-binding frame)))
      (is (= generation (frame-focus-generation frame)))
      ;; return-from
      (is (eq :returned
              (block focus-block
                (with-focus-transition (frame snapshot-b :reason :command)
                  (return-from focus-block :returned)))))
      (is (eq binding-a (current-binding frame)))
      (is (= generation (frame-focus-generation frame)))
      (is (eq :committed (transition-status (frame-last-transition frame)))
          "失败的 transition 不覆盖 last-transition"))))

;;; ---------------------------------------------------------------------------
;;; 9. apply 中途出错：journal 逆序 undo
;;; ---------------------------------------------------------------------------

(test transition-abort-mid-apply
  (let* ((frame (make-instance 'erroring-frame))
         (navigable (make-fake-list))
         (cursor-a (make-registered-cursor frame navigable 1))
         (cursor-b (make-registered-cursor frame navigable 3)))
    (activate-binding frame cursor-a :kind :editor :pane :pane-a :event-target :pane-a)
    (let* ((binding-a (current-binding frame))
           (generation (frame-focus-generation frame))
           (damage (list (make-damage-rect
                          :geometry (make-geometry-rect :rect (make-rect 0 0 10 10)
                                                        :space :content :role :caret)
                          :revision 1))))
      (handler-case
          (activate-binding frame cursor-b :kind :editor :pane :pane-b
                            :event-target :pane-b :damage damage)
        (error () nil))
      (is (eq binding-a (current-binding frame))
          "damage 步骤失败后 binding 回到 from")
      (is (eq :pane-a (eikonal.focus::%frame-port-focus frame))
          "port focus 也回滚")
      (is (= generation (frame-focus-generation frame))
          "abort 不递增 generation")
      (is (eq :aborted (first (first (eikonal.focus::frame-trace frame))))))))

;;; ---------------------------------------------------------------------------
;;; 10. commit / abort 幂等与非法状态
;;; ---------------------------------------------------------------------------

(test commit-abort-invalid-state
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor (make-registered-cursor frame navigable 1)))
    (activate-binding frame cursor :kind :editor :pane :pane-1 :event-target :pane-1)
    (let ((transition (frame-last-transition frame)))
      (is (eq :committed (transition-status transition)))
      (signals invalid-focus-state
        (commit-focus-transition transition))
      (is (eq :committed (transition-status transition))
          "非法 commit 不改变状态"))
    (let* ((snapshot (eikonal.focus::%snapshot-binding (current-binding frame)))
           (transition nil))
      (handler-bind ((invalid-focus-state
                       (lambda (condition)
                         (declare (ignore condition)))))
        (with-focus-transition (frame snapshot :reason :command)
          (setf transition (frame-transition-in-flight frame))))
      (is (eq :committed (transition-status transition)))
      (signals invalid-focus-state
        (abort-focus-transition transition))
      (is (eq :committed (transition-status transition))))))

;;; ---------------------------------------------------------------------------
;;; 11. modal 栈 push / pop
;;; ---------------------------------------------------------------------------

(test modal-stack-push-pop
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor-a (make-registered-cursor frame navigable 1))
         (cursor-b (make-registered-cursor frame navigable 3)))
    (activate-binding frame cursor-a :kind :editor :pane :pane-a :event-target :pane-a
                      :reason :modal-push)
    (is (= 1 (length (frame-binding-stack frame))))
    (let ((snapshot-a (snapshot-of (current-binding frame))))
      (activate-binding frame cursor-b :kind :question :pane :pane-q :event-target :pane-q
                        :reason :modal-push)
      (is (= 2 (length (frame-binding-stack frame))))
      (is (eq cursor-b (binding-cursor (current-binding frame))))
      (is (eq :question (binding-kind (current-binding frame))))
      (is (= 2 (frame-focus-generation frame)))
      (with-focus-transition (frame snapshot-a :reason :modal-pop)
        nil)
      (is (= 1 (length (frame-binding-stack frame))))
      (is (eq cursor-a (binding-cursor (current-binding frame))))
      (is (eq :pane-a (eikonal.focus::%frame-port-focus frame)))
      (is (= 3 (frame-focus-generation frame)))
      (with-focus-transition (frame nil :reason :modal-pop)
        nil)
      (is (null (frame-binding-stack frame)))
      (is (null (current-binding frame)))
      (is (null (eikonal.focus::%frame-port-focus frame))))))

;;; ---------------------------------------------------------------------------
;;; 11b. binding 栈对外只读投影
;;; ---------------------------------------------------------------------------

(test binding-projection-is-read-only
  (let ((reader (find-symbol "FRAME-BINDING-STACK" "EIKONAL.FOCUS")))
    (is (not (null reader)))
    (is (null (fboundp (list 'setf reader))))
    (is (fboundp (find-symbol "%INSTALL-FRAME-BINDINGS" "EIKONAL.FOCUS")))))

;;; ---------------------------------------------------------------------------
;;; 12. frame/OS 焦点与 stale generation
;;; ---------------------------------------------------------------------------

(test frame-focus-state-and-stale-generation
  (let* ((frame (make-focus-frame :focus-state :inactive))
         (navigable (make-fake-list))
         (cursor (make-registered-cursor frame navigable 1)))
    (is (not (frame-accepts-key-p frame)))
    (activate-binding frame cursor :kind :editor :pane :pane-1 :event-target :pane-1)
    (is (eq cursor (binding-cursor (current-binding frame)))
        "inactive frame 仍保留 binding")
    (is (equal :active (handle-frame-focus frame :active)))
    (is (frame-accepts-key-p frame))
    (is (eq cursor (binding-cursor (current-binding frame)))
        "重新激活不跳焦点")
    (signals type-error (handle-frame-focus frame :bogus))
    (let ((generation (frame-focus-generation frame)))
      (is (generation-current-p frame generation))
      (is (not (generation-current-p frame (1- generation))))
      (signals stale-generation
        (ensure-current-generation frame (1- generation)))
      (is (eq nil
              (handler-bind ((stale-generation
                               (lambda (condition)
                                 (declare (ignore condition))
                                 (invoke-restart 'continue-with-old-binding))))
                (ensure-current-generation frame (1- generation)))))
      (is (eq :cancelled
              (handler-bind ((stale-generation
                               (lambda (condition)
                                 (declare (ignore condition))
                                 (invoke-restart 'cancel-async-session))))
                (ensure-current-generation frame (1- generation))))))))

;;; ---------------------------------------------------------------------------
;;; 13. 条件：cursor-detached / projection-error / 报告
;;; ---------------------------------------------------------------------------

(test conditions-and-restarts
  (let* ((frame (make-focus-frame))
         (detached (make-binding-snapshot :kind :editor
                                          :cursor-id (gensym "MISSING-")
                                          :pane :pane-x
                                          :event-target :pane-x)))
    (handler-case
        (with-focus-transition (frame detached :reason :command) nil)
      (cursor-detached (condition)
        (is (eq (binding-snapshot-cursor-id detached)
                (cursor-detached-cursor condition)))))
    (is (null (current-binding frame)))
    ;; 默认 view 没实现投影 → projection-error，restart 可给空几何
    (let ((view (make-instance 'view)))
      (signals projection-error
        (view-location-geometry view (make-location :navigable (make-fake-list)
                                                    :position 0)))
      (is (null
           (handler-bind ((projection-error
                            (lambda (condition)
                              (declare (ignore condition))
                              (invoke-restart 'use-empty-damage))))
             (view-location-geometry view (make-location :navigable (make-fake-list)
                                                         :position 0))))))
    ;; 条件的 report 不是空的
    (let ((text (format nil "~a" (make-condition 'navigable-boundary
                                                :navigable (make-fake-list)
                                                :position 4
                                                :unit :item
                                                :direction :next))))
      (is (search "边界" text)))))

;;; ---------------------------------------------------------------------------
;;; 14. 队列：转移中再次请求焦点（默认排队）
;;; ---------------------------------------------------------------------------

(test transition-queue
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor-a (make-registered-cursor frame navigable 1))
         (cursor-b (make-registered-cursor frame navigable 3)))
    (activate-binding frame cursor-a :kind :editor :pane :pane-a :event-target :pane-a)
    (let ((snapshot-b (make-binding-snapshot :kind :editor
                                             :cursor-id (cursor-id cursor-b)
                                             :location (cursor-location cursor-b)
                                             :pane :pane-b
                                             :event-target :pane-b
                                             :command-table :editor-table
                                             :generation (frame-focus-generation frame))))
      (with-focus-transition (frame snapshot-b :reason :command)
        ;; 转移中再次请求：默认排队，不嵌套、不报错。
        (activate-binding frame cursor-a :kind :editor :pane :pane-a
                          :event-target :pane-a))
      (is (eq cursor-a (binding-cursor (current-binding frame)))
          "排队的第二次转移在外层提交后执行")
      (is (= 3 (frame-focus-generation frame))
          "两次转移各 +1（外层 1 + 排队 1）"))))

;;; ---------------------------------------------------------------------------
;;; 15. 打印/身份
;;; ---------------------------------------------------------------------------

(test print-and-identity
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor (make-registered-cursor frame navigable 2)))
    (is (search "LIST-CURSOR" (string-upcase (format nil "~a" cursor))))
    (activate-binding frame cursor :kind :editor :pane :pane-1 :event-target :pane-1)
    (is (search "BINDING" (string-upcase (format nil "~a" (current-binding frame)))))
    (is (search "COMMITTED" (string-upcase
                             (format nil "~a" (frame-last-transition frame)))))
    (is (eq cursor (find-cursor frame (cursor-id cursor))))
    (unregister-cursor frame cursor)
    (is (null (find-cursor frame (cursor-id cursor))))))

;;; ---------------------------------------------------------------------------
;;; 16. FM1.2：list navigable / list cursor / picker 投影
;;; ---------------------------------------------------------------------------

(defun make-numbered-list (count &key wrap-p (disabled '()))
  (let ((rows (coerce
               (loop for index below count
                     collect (make-list-row
                              :label (format nil "item-~4,'0d" index)
                              :id index
                              :source-index index
                              :disabled-p (member index disabled)))
               'vector)))
    (make-list-navigable :rows rows :wrap-p wrap-p)))

(defun make-picker-cursor (navigable &optional (position 0))
  (make-instance 'list-cursor
                 :location (make-location :navigable navigable
                                          :position position
                                          :revision 0)))

(test list-navigable-bounds-and-wrap
  (let ((navigable (make-numbered-list 3)))
    (is (null (navigable-next navigable 2 :item)))
    (is (null (navigable-prev navigable 0 :item)))
    (is (= 2 (navigable-next navigable 1 :item)))
    (is (= 0 (navigable-prev navigable 1 :item)))
    (is (equal "item-0001" (list-row-label (navigable-item-at navigable 1))))
    (is (equal '(:item) (navigable-capabilities navigable)))
    (is (= 0 (navigable-revision navigable))))
  (let ((wrapped (make-numbered-list 3 :wrap-p t)))
    (is (= 0 (navigable-next wrapped 2 :item)))
    (is (= 2 (navigable-prev wrapped 0 :item)))))

(test list-cursor-activate-and-digits
  (let* ((navigable (make-numbered-list 5 :disabled '(2)))
         (cursor (make-picker-cursor navigable 1))
         (action (cursor-activate cursor)))
    (is (functionp action))
    (let ((result (funcall action)))
      (is (eq :item (getf result :kind)))
      (is (equal "item-0001" (getf result :label)))
      (is (= 1 (getf result :source-index))))
    (let ((action (list-cursor-activate-at cursor 3)))
      (is (functionp action))
      (is (= 3 (location-position (cursor-location cursor)))))
    (let ((action (list-cursor-activate-at cursor 2)))
      (is (null action) "disabled 行不激活"))
    (is (null (list-cursor-activate-at cursor 99)))
    (is (null (list-cursor-activate-at cursor -1)))))

(test picker-filter-and-virtualization
  (let* ((source (make-numbered-list 1000))
         (cursor (make-picker-cursor source 500))
         (picker (make-picker-model :source source :cursor cursor
                                    :row-height 20 :viewport-height 100)))
    (is (= 1000 (picker-row-count picker)))
    (is (equal "item-0500" (list-row-label (picker-row-at-cursor picker))))
    (picker-set-query picker "0999")
    (is (= 1 (picker-row-count picker)))
    (is (equal "item-0999" (list-row-label (picker-row-at-cursor picker))))
    (picker-type-ahead-reset picker)
    (is (= 1000 (picker-row-count picker)))
    ;; 过滤保持 cursor 的行（按 :ID）：先把 cursor 放回 0500，再查唯一匹配。
    (setf (cursor-location cursor)
          (make-location :navigable (picker-model-navigable picker)
                         :position 500 :revision 0))
    (picker-set-query picker "0500")
    (is (string= "item-0500" (list-row-label (picker-row-at-cursor picker))))
    (picker-type-ahead-reset picker)
    ;; 虚拟化：视口 100 / 行高 20 只排 5 行。
    (is (equal '(0 1 2 3 4) (picker-visible-row-indices picker)))
    (picker-scroll-by picker 200)
    (is (equal '(10 11 12 13 14) (picker-visible-row-indices picker)))
    ;; 空结果：cursor 显式 detached（position NIL），不是指向 0 的假行。
    (picker-set-query picker "zzz-not-found")
    (is (picker-empty-p picker))
    (is (null (location-position (cursor-location cursor))))
    (is (null (picker-row-at-cursor picker)))))

(test picker-variable-row-height
  (let* ((source (make-numbered-list 6))
         (cursor (make-picker-cursor source 0))
         (picker (make-picker-model :source source :cursor cursor
                                    :row-height (lambda (row)
                                                  (if (evenp (list-row-source-index row))
                                                      10 20))
                                    :viewport-height 100)))
    (is (= 10 (picker-index-row-height picker 0)))
    (is (= 20 (picker-index-row-height picker 1)))
    (is (= 0 (picker-row-offset picker 0)))
    (is (= 10 (picker-row-offset picker 1)))
    (is (= 30 (picker-row-offset picker 2)))
    (is (= 90 (picker-total-height picker)))
    (is (= 0 (picker-row-at-y picker 0)))
    (is (= 0 (picker-row-at-y picker 9)))
    (is (= 1 (picker-row-at-y picker 10)))
    (is (= 1 (picker-row-at-y picker 20)))
    (is (= 2 (picker-row-at-y picker 31)))
    ;; 几何 ↔ 命中互逆（可见行）。
    (dolist (index '(0 1 2 3 4 5))
      (let* ((geometry (first (view-location-geometry picker
                                                      (make-location
                                                       :navigable (picker-model-navigable picker)
                                                       :position index))))
             (hit (view-rect->cursor picker geometry)))
        (is (= index (location-position hit)))))))

(test picker-placement-and-flip
  (let* ((source (make-numbered-list 100))
         (cursor (make-picker-cursor source 0))
         (picker (make-picker-model :source source :cursor cursor
                                    :row-height 20 :viewport-height 200 :width 300)))
    ;; 上方空间够：放下方。
    (let ((placement (picker-placement picker 10 50 2 20 800 600)))
      (is (eq :below (getf placement :side)))
      (is (= 70 (getf placement :y)))
      (is (= 10 (getf placement :x)))
      (is (= 200 (getf placement :height))))
    ;; 屏幕底部：翻到上方。
    (let ((placement (picker-placement picker 10 520 2 20 800 600)))
      (is (eq :above (getf placement :side)))
      (is (<= (+ (getf placement :y) (getf placement :height)) 520)))
    ;; x 夹在屏幕内。
    (let ((placement (picker-placement picker 750 10 2 20 800 600)))
      (is (= 500 (getf placement :x)) "800-300"))
    ;; 下方 130px、上方 100px：留在下方并把高度缩到 130。
    (let ((placement (picker-placement picker 10 100 2 20 800 250)))
      (is (eq :below (getf placement :side)))
      (is (= 130 (getf placement :height))))))

(test picker-scroll-anchoring
  (let* ((source (make-numbered-list 1000))
         (cursor (make-picker-cursor source 0))
         (picker (make-picker-model :source source :cursor cursor
                                    :row-height 20 :viewport-height 100)))
    (is (= 0 (picker-ensure-visible picker 0)))
    (let ((delta (picker-ensure-visible picker 100)))
      (is (plusp delta))
      (let ((offset (- (picker-row-offset picker 100)
                       (picker-model-scroll picker))))
        (is (<= 0 offset))
        (is (<= (+ offset 20) 100))))
    (let ((delta (picker-ensure-visible picker 0)))
      (is (minusp delta))
      (is (= 0 (picker-model-scroll picker))))
    ;; 滚动夹紧：0..total-viewport。
    (picker-scroll-by picker -100)
    (is (= 0 (picker-model-scroll picker)))
    (picker-scroll-by picker 1000000)
    (is (= (- (picker-total-height picker)
              (picker-model-viewport-height picker))
           (picker-model-scroll picker)))
    ;; cursor 移动后 ensure-cursor-visible 跟到 cursor 行。
    (picker-type-ahead-reset picker)
    (setf (cursor-location cursor)
          (make-location :navigable (picker-model-navigable picker)
                         :position 900 :revision 0))
    (picker-ensure-cursor-visible picker)
    (is (<= 0 (- (picker-row-offset picker 900)
                 (picker-model-scroll picker))))))

(test picker-type-ahead
  (let* ((source (make-numbered-list 100))
         (cursor (make-picker-cursor source 0))
         (picker (make-picker-model :source source :cursor cursor
                                    :row-height 20 :viewport-height 100)))
    (picker-type-ahead picker #\0)
    (picker-type-ahead picker #\0)
    (is (equal "00" (picker-model-query picker)))
    (is (plusp (picker-row-count picker)))
    (picker-type-ahead-backspace picker)
    (is (equal "0" (picker-model-query picker)))
    (picker-type-ahead-reset picker)
    (is (equal "" (picker-model-query picker)))
    (is (= 100 (picker-row-count picker)))))

(test display-width-and-truncation
  (is (= 3 (string-display-width "abc")))
  (is (= 4 (string-display-width "中文")))
  (is (= 0 (char-display-width (code-char #x0301))))
  (is (= 2 (char-display-width #\中)))
  (is (equal "abc" (truncate-row-label "abc" 3)))
  (is (equal "abc…" (truncate-row-label "abcdef" 4)))
  (is (equal "中文…" (truncate-row-label "中文中文" 5)))
  (is (= 4 (string-display-width (truncate-row-label "abcdef" 4))))
  (is (= 5 (string-display-width (truncate-row-label "中文中文" 5)))))

;;; ---------------------------------------------------------------------------
;;; 17. async session：pending / timeout / cancel / generation
;;; ---------------------------------------------------------------------------

(test async-session-lifecycle
  (let ((session (make-instance 'async-session)))
    (is (eq :idle (async-session-state session)))
    (let ((generation (async-session-begin session :timeout-seconds 10 :now 0)))
      (is (= 1 generation))
      (is (async-session-pending-p session))
      (is (eq :stale (async-session-accept-result session 0 :late :now 1)))
      (is (async-session-pending-p session))
      (is (eq :accepted (async-session-accept-result session generation :ok :now 2)))
      (is (eq :done (async-session-state session)))
      (is (eq :ok (async-session-result session))))
    ;; 取消后不再接受结果。
    (let ((generation (async-session-begin session :timeout-seconds 10 :now 0)))
      (is (eq :cancelled (async-session-cancel session)))
      (is (eq :stale (async-session-accept-result session generation :late :now 1))))
    ;; 超时：accept 前先判定 timed-out，不写结果。
    (let ((generation (async-session-begin session :timeout-seconds 10 :now 0)))
      (is (async-session-timeout-p session :now 11))
      (is (eq :timed-out (async-session-accept-result session generation :late :now 11)))
      (is (eq :timed-out (async-session-state session)))
      (is (null (async-session-result session))))
    ;; settle 后的再次 settle 不改结果。
    (let ((generation (async-session-begin session :timeout-seconds 10 :now 0)))
      (declare (ignore generation))
      (async-session-settle session :first)
      (async-session-settle session :second)
      (is (eq :first (async-session-result session))))))

;;; ---------------------------------------------------------------------------
;;; 18. FM2：全局焦点管理器（context registry + modal stack + history）
;;; ---------------------------------------------------------------------------

(defmethod navigable-clamp-position ((navigable fake-list) position)
  "FM2：列表变短/删除时把位置夹到合法范围（空表落 0）。"
  (let ((length (length (fake-list-items navigable))))
    (if (zerop length)
        0
        (max 0 (min position (1- length))))))

(defun make-manager-fixture (&key (history-limit 64) (count-a 10) (count-b 10))
  "两个 pane（:A / :B）挂在 :ROOT 下；返回 manager + 两个 cursor/navigable。"
  (let* ((navigable-a (make-fake-list :count count-a))
         (navigable-b (make-fake-list :count count-b))
         (cursor-a (make-instance 'text-cursor
                                  :location (make-location
                                             :navigable navigable-a
                                             :position 0
                                             :revision 0)))
         (cursor-b (make-instance 'text-cursor
                                  :location (make-location
                                             :navigable navigable-b
                                             :position 0
                                             :revision 0)))
         (cursors (make-hash-table :test #'eq))
         (manager (make-focus-manager
                   :history-limit history-limit
                   :cursor-resolver
                   (lambda (id) (gethash id cursors)))))
    (setf (gethash (cursor-id cursor-a) cursors) cursor-a
          (gethash (cursor-id cursor-b) cursors) cursor-b)
    (focus-register-context manager (make-focus-context :id :root :kind :frame))
    (focus-register-context
     manager
     (make-focus-context :id :a :kind :pane :parent-id :root
                         :cursor-id (cursor-id cursor-a)
                         :location (cursor-location cursor-a)))
    (focus-register-context
     manager
     (make-focus-context :id :b :kind :pane :parent-id :root
                         :cursor-id (cursor-id cursor-b)
                         :location (cursor-location cursor-b)))
    (values manager cursor-a cursor-b navigable-a navigable-b)))

(defun location-position* (cursor)
  (location-position (cursor-location cursor)))

(test focus-manager-single-active-and-restore
  (multiple-value-bind (manager cursor-a cursor-b navigable-a)
      (make-manager-fixture)
    (declare (ignore navigable-a))
    (focus-activate manager :a)
    (is (eq :a (focus-manager-active-id manager)))
    (is (equal '(:root :a) (focus-manager-active-path manager)))
    (focus-jump manager (make-location :navigable
                                       (location-navigable (cursor-location cursor-a))
                                       :position 3 :revision 0))
    (is (= 3 (location-position* cursor-a)))
    (focus-activate manager :b)
    (is (eq :b (focus-manager-active-id manager)))
    (focus-jump manager (make-location :navigable
                                       (location-navigable (cursor-location cursor-b))
                                       :position 2 :revision 0))
    ;; A -> B -> A：A 的旧位置恢复，B 仍保存自己的位置。
    (focus-activate manager :a)
    (is (eq :a (focus-manager-active-id manager)))
    (is (= 3 (location-position* cursor-a)))
    (is (= 2 (location-position* cursor-b)))))

(test focus-manager-context-tree
  (multiple-value-bind (manager cursor-a)
      (make-manager-fixture)
    (declare (ignore cursor-a))
    (is (= 3 (focus-manager-context-count manager)))
    (is (equal '(:root) (focus-manager-root-ids manager)))
    (let ((root (focus-manager-context manager :root)))
      (is (equal '(:a :b) (sort (copy-list (focus-context-children root))
                                #'string< :key #'string)))
      (is (eq :root (focus-context-parent-id
                     (focus-manager-context manager :a)))))
    (is (equal '(:root :a) (focus-context-path manager :a)))
    (is (eq :pane (focus-context-kind (focus-manager-context manager :a))))))

(test focus-manager-activate-dedupes-and-history
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((generation (focus-manager-generation manager)))
      (focus-activate manager :a)
      (is (= generation (focus-manager-generation manager))
          "重复 activate 不动 generation")
      (is (equal '(:a) (focus-manager-history manager))))
    (focus-activate manager :b)
    (focus-activate manager :a)
    (is (equal '(:a :b :a) (focus-manager-history manager)))
    (is (= 2 (focus-manager-history-index manager)))))

(test focus-manager-revision-clamp
  (multiple-value-bind (manager cursor-a cursor-b navigable-a)
      (make-manager-fixture :count-a 10)
    (declare (ignore cursor-b))
    (focus-activate manager :a)
    (focus-jump manager (make-location :navigable navigable-a
                                       :position 9 :revision 0))
    (is (= 9 (location-position* cursor-a)))
    ;; 文档变短到 3 项并 bump revision；切走再切回必须夹到 2。
    (setf (fake-list-items navigable-a) (vector "x" "y" "z"))
    (incf (fake-list-revision navigable-a))
    (focus-activate manager :b)
    (focus-activate manager :a)
    (is (= 2 (location-position* cursor-a)))
    (is (= 1 (location-revision (cursor-location cursor-a))))
    ;; 空文档夹到 0。
    (setf (fake-list-items navigable-a) (vector))
    (incf (fake-list-revision navigable-a))
    (focus-activate manager :b)
    (focus-activate manager :a)
    (is (= 0 (location-position* cursor-a)))))

(test focus-manager-modal-enter-leave
  (multiple-value-bind (manager cursor-a)
      (make-manager-fixture)
    (declare (ignore cursor-a))
    (focus-activate manager :a)
    (let ((modal (make-focus-context
                  :id :question :kind :modal :owner :question
                  :cursor-id (focus-context-cursor-id
                              (focus-manager-context manager :a))
                  :location (focus-context-location
                             (focus-manager-context manager :a)))))
      (focus-enter manager modal)
      (is (eq :question (focus-manager-active-id manager)))
      (is (equal '(:question) (focus-manager-modal-stack manager)))
      (is (equal '(:root :a :question) (focus-manager-active-path manager)))
      ;; 同 kind 同 owner：复用，不重复压栈。
      (let ((again (make-focus-context :id :question-2 :kind :modal :owner :question
                                       :cursor-id (focus-context-cursor-id
                                                   (focus-manager-context
                                                    manager :a)))))
        (focus-enter manager again)
        (is (eq :question (focus-manager-active-id manager)))
        (is (= 4 (focus-manager-context-count manager))))
      ;; 不同 owner 嵌套：两层 modal。
      (let ((confirm (make-focus-context :id :confirm :kind :modal :owner :confirm)))
        (focus-enter manager confirm)
        (is (equal '(:confirm :question) (focus-manager-modal-stack manager)))
        (is (equal '(:root :a :question :confirm)
                   (focus-manager-active-path manager)))
        ;; Esc 只弹当前层，回到 question。
        (focus-leave manager)
        (is (eq :question (focus-manager-active-id manager))))
      (focus-leave manager)
      (is (eq :a (focus-manager-active-id manager)))
      (is (null (focus-manager-modal-stack manager)))
      ;; 没有 modal 时 leave 幂等。
      (let ((generation (focus-manager-generation manager)))
        (is (null (focus-leave manager)))
        (is (= generation (focus-manager-generation manager))))
      ;; 关闭的 level 从 registry 里移除，不留悬空 id。
      (is (null (focus-manager-context manager :question)))
      (is (null (focus-manager-context manager :question-2)))
      (is (null (focus-manager-context manager :confirm))))))

(test focus-manager-history-bound-and-forward
  (multiple-value-bind (manager)
      (make-manager-fixture :history-limit 3)
    (dolist (id '(:a :b :a :b :a :b))
      (focus-activate manager id))
    (is (= 3 (length (focus-manager-history manager))))
    (is (equal '(:b :a :b) (focus-manager-history manager)))
    (is (= 2 (focus-manager-history-index manager)))
    (focus-back manager)
    (is (eq :a (focus-manager-active-id manager)))
    (focus-back manager)
    (is (eq :b (focus-manager-active-id manager)))
    (is (null (focus-back manager)))
    (focus-forward manager)
    (is (eq :a (focus-manager-active-id manager)))
    (focus-forward manager)
    (is (eq :b (focus-manager-active-id manager)))
    (is (null (focus-forward manager)))))

(test focus-manager-history-truncates-forward
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (focus-activate manager :b)
    (focus-activate manager :a)
    (focus-back manager)                   ; -> :b
    (is (eq :b (focus-manager-active-id manager)))
    (focus-activate manager :a)            ; 新分支：丢掉 forward 项
    (is (equal '(:a :b :a) (focus-manager-history manager)))
    (is (null (focus-forward manager)))))

(test focus-manager-jump-does-not-touch-history
  (multiple-value-bind (manager cursor-a navigable-a)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((generation (focus-manager-generation manager))
          (history (focus-manager-history manager))
          (index (focus-manager-history-index manager)))
      (focus-jump manager (make-location :navigable navigable-a
                                         :position 6 :revision 0))
      (is (= 6 (location-position* cursor-a)))
      (is (equal history (focus-manager-history manager)))
      (is (= index (focus-manager-history-index manager)))
      (is (= generation (focus-manager-generation manager))))))

(test focus-manager-sync-tree
  (multiple-value-bind (manager)
      (make-manager-fixture)
    ;; 悬空 parent：提升为 root，不留悬空 id。
    (focus-register-context
     manager (make-focus-context :id :orphan :kind :pane :parent-id :missing))
    (focus-sync-tree manager)
    (is (null (focus-context-parent-id (focus-manager-context manager :orphan))))
    (is (member :orphan (focus-manager-root-ids manager)))
    ;; 关闭 active pane：active 落回 parent（:root）。
    (focus-activate manager :b)
    (focus-unregister-context manager :b)
    (focus-sync-tree manager)
    (is (null (focus-manager-context manager :b)))
    (is (eq :root (focus-manager-active-id manager)))
    (is (equal '(:root) (focus-manager-active-path manager)))
    ;; 关闭 root（连同 children）：无关的 :orphan 仍在，active 落到它。
    (focus-unregister-context manager :root)
    (focus-sync-tree manager)
    (is (= 1 (focus-manager-context-count manager)))
    (is (eq :orphan (focus-manager-active-id manager)))
    (focus-unregister-context manager :orphan)
    (focus-sync-tree manager)
    (is (zerop (focus-manager-context-count manager)))
    (is (null (focus-manager-active-id manager)))
    (is (null (focus-manager-active-path manager)))))

(test focus-manager-transaction-rollback
  (multiple-value-bind (manager cursor-a navigable-a)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((generation (focus-manager-generation manager))
          (history (focus-manager-history manager))
          (position (location-position* cursor-a)))
      (handler-case
          (with-focus-manager-transition (manager :reason :command)
            (focus-jump manager (make-location
                                 :navigable navigable-a :position 5 :revision 0))
            (focus-activate manager :b)
            (error "boom"))
        (error () nil))
      ;; manager 槽和 live cursor 都回滚。
      (is (eq :a (focus-manager-active-id manager)))
      (is (= generation (focus-manager-generation manager)))
      (is (equal history (focus-manager-history manager)))
      (is (= position (location-position* cursor-a)))
      (is (eq :a (focus-manager-active-id manager))))))

(test focus-manager-transaction-queue
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (let ((order '()))
      (with-focus-manager-transition (manager :reason :command)
        (push :outer order)
        ;; 事务内再进一个切换：入队，外层提交后重放。
        (with-focus-manager-transition (manager :reason :command)
          (push :inner order))
        (is (equal '(:outer) order)))
      (is (equal '(:inner :outer) order))
      (is (= 2 (focus-manager-generation manager))))))

;;; ---------------------------------------------------------------------------
;;; 19. FM2 §3.5：子环境声明焦点协议（表格 / 数学 / 只读默认）
;;; ---------------------------------------------------------------------------

(defclass fake-table ()
  ((rows :initarg :rows :initform 2 :reader fake-table-rows)
   (columns :initarg :columns :initform 2 :reader fake-table-columns)
   (revision :initform 0 :accessor fake-table-revision)))

(defun fake-table-total (table)
  (* (fake-table-rows table) (fake-table-columns table)))

(defun fake-table-position (table index)
  (multiple-value-bind (row column) (floor index (fake-table-columns table))
    (list row column)))

(defun fake-table-index (table position)
  (destructuring-bind (row column) position
    (+ (* row (fake-table-columns table)) column)))

(defmethod navigable-next ((table fake-table) position (unit (eql :cell)))
  (let ((next (1+ (fake-table-index table position))))
    (when (< next (fake-table-total table))
      (fake-table-position table next))))

(defmethod navigable-prev ((table fake-table) position (unit (eql :cell)))
  (let ((previous (1- (fake-table-index table position))))
    (when (>= previous 0)
      (fake-table-position table previous))))

(defmethod navigable-item-at ((table fake-table) position)
  (and (consp position)
       (destructuring-bind (row column) position
         (and (<= 0 row) (< row (fake-table-rows table))
              (<= 0 column) (< column (fake-table-columns table))))
       position))

(defmethod navigable-capabilities ((table fake-table))
  '(:cell :row :column))

(defmethod navigable-revision ((table fake-table))
  (fake-table-revision table))

(defmethod navigable-focus-mode ((table fake-table))
  :caret)

(defmethod navigable-default-position ((table fake-table))
  (declare (ignore table))
  (list 0 0))

(defmethod navigable-clamp-position ((table fake-table) position)
  (let ((index (if (navigable-item-at table position)
                   (fake-table-index table position)
                   0)))
    (fake-table-position table (max 0 (min index (1- (fake-table-total table)))))))

(defmethod navigable-hit-test ((table fake-table) x y space)
  (declare (ignore space))
  (let ((row (floor y 20))
        (column (floor x 40)))
    (when (and (<= 0 row) (< row (fake-table-rows table))
               (<= 0 column) (< column (fake-table-columns table)))
      (make-focus-move
       :location (make-location :navigable table :position (list row column)
                                :revision (navigable-revision table))
       :direction :forward))))

(defclass fake-cell ()
  ((parent :initarg :parent :reader fake-cell-parent)
   (position :initarg :position :initform '(0 0) :reader fake-cell-position)
   (text :initarg :text :initform "cell" :reader fake-cell-text)
   (revision :initform 0 :reader fake-cell-revision)))

(defmethod navigable-capabilities ((cell fake-cell))
  '(:character))

(defmethod navigable-focus-mode ((cell fake-cell))
  :caret)

(defmethod navigable-default-position ((cell fake-cell))
  (declare (ignore cell))
  0)

(defmethod navigable-next ((cell fake-cell) position (unit (eql :character)))
  (when (< position (1- (length (fake-cell-text cell))))
    (1+ position)))

(defmethod navigable-prev ((cell fake-cell) position (unit (eql :character)))
  (when (plusp position)
    (1- position)))

(defmethod navigable-revision ((cell fake-cell))
  (fake-cell-revision cell))

(defmethod navigable-exit ((cell fake-cell) position)
  (declare (ignore position))
  (values (fake-cell-parent cell) (fake-cell-position cell)))

(defmethod navigable-enter ((table fake-table) position)
  (when (navigable-item-at table position)
    (values (make-instance 'fake-cell
                           :parent table
                           :position position
                           :text "cell")
            0)))

(test focus-environment-table-contract
  (let* ((table (make-instance 'fake-table :rows 2 :columns 2))
         (start (navigable-default-position table)))
    (is (equal '(:cell :row :column) (navigable-capabilities table)))
    (is (eq :caret (navigable-focus-mode table)))
    (is (equal '(0 0) start))
    ;; 单位移动：cell 按行优先。
    (let ((move (navigable-focus-move table start :forward :cell)))
      (is (equal '(0 1) (location-position (focus-move-location move))))
      (is (null (focus-move-boundary move))))
    ;; 最后一个 cell 再 forward：:end，不越界。
    (let ((move (navigable-focus-move table '(1 1) :forward :cell)))
      (is (equal '(1 1) (location-position (focus-move-location move))))
      (is (eq :end (focus-move-boundary move)))
      (is (eq :forward (focus-move-direction move))))
    ;; 开头 backward：:beginning。
    (let ((move (navigable-focus-move table '(0 0) :backward :cell)))
      (is (eq :beginning (focus-move-boundary move))))
    ;; hit-test 命中具体 cell，不是整块。
    (let ((hit (navigable-hit-test table 45 25 :device)))
      (is (not (null hit)))
      (is (equal '(1 1) (location-position (focus-move-location hit)))))
    (is (null (navigable-hit-test table 500 500 :device)))
    ;; 进入/退出嵌套 cell：cell 内部按字符移动，到头 :exit 交回管理器。
    (multiple-value-bind (cell position) (navigable-enter table '(1 0))
      (is (not (null cell)))
      (is (= 0 position))
      (is (null (navigable-next cell 3 :character)))
      (multiple-value-bind (parent parent-position)
          (navigable-exit cell 3)
        (is (eq table parent))
        (is (equal '(1 0) parent-position)))
      (let ((move (navigable-focus-move cell 0 :forward :character)))
        (is (= 1 (location-position (focus-move-location move))))
        (is (null (focus-move-boundary move)))))))

(defclass fake-readonly ()
  ((text :initarg :text :initform "read only" :reader fake-readonly-text)
   (revision :initform 0 :reader fake-readonly-revision)))

(defmethod navigable-capabilities ((object fake-readonly)) '(:character))
(defmethod navigable-focus-mode ((object fake-readonly)) :selection)
(defmethod navigable-default-position ((object fake-readonly)) 0)
(defmethod navigable-next ((object fake-readonly) position (unit (eql :character)))
  (when (< position (1- (length (fake-readonly-text object))))
    (1+ position)))
(defmethod navigable-prev ((object fake-readonly) position (unit (eql :character)))
  (when (plusp position) (1- position)))
(defmethod navigable-revision ((object fake-readonly)) (fake-readonly-revision object))

(defclass fake-unfocusable () ())

(defmethod navigable-focus-mode ((object fake-unfocusable)) :none)

(test focus-environment-readonly-and-none
  (let* ((readonly (make-instance 'fake-readonly))
         (cursor (make-instance 'list-cursor
                                :location (make-location :navigable readonly
                                                         :position 0 :revision 0))))
    (is (eq :selection (navigable-focus-mode readonly)))
    ;; 只读仍可移动/选择/复制：cursor-move 不产生编辑事务。
    (cursor-move cursor (make-move-operation :unit :character :direction :next))
    (is (= 1 (location-position (cursor-location cursor))))
    (is (not (cursor-transaction-active-p cursor))))
  ;; :none 的 context 管理器跳过。
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-register-context
     manager
     (make-focus-context
      :id :output :kind :pane :parent-id :root
      :location (make-location :navigable (make-instance 'fake-unfocusable)
                               :position 0 :revision 0)))
    (is (null (focus-focusable-p manager :output)))
    (is (focus-focusable-p manager :a))))

(test focus-environment-safe-defaults
  ;; 没实现可选方法的 navigable 仍能走通用入口，不崩。
  (let ((navigable (make-fake-list :count 4)))
    (is (eq :caret (navigable-focus-mode navigable)))
    (is (null (navigable-default-position navigable)))
    (is (null (navigable-hit-test navigable 3 4 :device)))
    (is (null (navigable-exit navigable 0)))
    (is (null (navigable-focus-state navigable 0)))
    (is (null (navigable-restore-focus-state navigable 'whatever)))
    (is (= 2 (navigable-clamp-position navigable 2)))
    (is (null (navigable-describe-focus navigable)))
    (let ((move (navigable-focus-move navigable 1 :forward :item :count 5)))
      (is (= 3 (location-position (focus-move-location move))))
      (is (eq :end (focus-move-boundary move))))
    (let ((move (navigable-focus-move navigable 1 :backward :item :count 5)))
      (is (= 0 (location-position (focus-move-location move))))
      (is (eq :beginning (focus-move-boundary move))))))

;;; ---------------------------------------------------------------------------
;;; 20. FM2：focus-move 值语义/打印
;;; ---------------------------------------------------------------------------

(test focus-move-value
  (let ((move (make-focus-move :boundary :end :direction :forward)))
    (is (focus-move-p move))
    (is (eq :end (focus-move-boundary move)))
    (is (eq :forward (focus-move-direction move)))
    (is (null (focus-move-location move)))
    (is (search "FOCUS-MOVE" (princ-to-string move)))))

(test focus-manager-back-never-pops-modal
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (focus-activate manager :b)
    (focus-activate manager :a)
    (let ((modal (make-focus-context :id :mx :kind :modal :owner :mx)))
      (focus-enter manager modal)
      (is (eq :mx (focus-manager-active-id manager)))
      ;; back 只走 history；modal 打开时它不抢 Esc 的活，也不改 active。
      (is (null (focus-back manager)))
      (is (null (focus-forward manager)))
      (is (eq :mx (focus-manager-active-id manager)))
      (is (equal '(:mx) (focus-manager-modal-stack manager)))
      (focus-leave manager)
      (is (eq :a (focus-manager-active-id manager))))))

(test focus-manager-activate-prunes-ended-modal
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((modal (make-focus-context :id :mx :kind :modal :owner :mx)))
      (focus-enter manager modal)
      (is (eq :mx (focus-manager-active-id manager)))
      ;; 直接切到另一个 pane：旧的 modal level 结束，registry 不能留悬空。
      (focus-activate manager :b)
      (is (eq :b (focus-manager-active-id manager)))
      (is (null (focus-manager-context manager :mx)))
      (is (null (focus-manager-modal-stack manager)))
      (is (equal '(:root :b) (focus-manager-active-path manager))))))

;;; ---------------------------------------------------------------------------
;;; 21. FM4 F4.1：context state / active path / key index / prune
;;; ---------------------------------------------------------------------------

(test focus-context-state-and-path-snapshot
  (multiple-value-bind (manager cursor-a)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((context (focus-manager-context manager :a))
          (path (focus-manager-path manager)))
      (is (typep (focus-context-state context) 'focus-state))
      (is (eq (cursor-id cursor-a)
              (focus-state-cursor-id (focus-context-state context))))
      (is (location= (cursor-location cursor-a)
                     (focus-state-location (focus-context-state context))))
      (is (equal '(:root :a) (focus-path-context-ids path)))
      (is (eq :a (focus-path-active-id path)))
      (is (= 2 (length (focus-path-states path))))
      (is (focus-path= path (focus-manager-path manager)))
      (is (focus-context= context
                          (focus-manager-context manager :a)))
      (is (not (focus-path= path
                            (make-focus-path :context-ids '(:root)
                                             :active-id :root
                                             :generation (focus-manager-generation manager))))))))

(test focus-context-key-index-and-duplicate
  (let* ((manager (make-focus-manager :history-limit 8)))
    (focus-register-context manager
                            (make-focus-context :id :root :kind :frame))
    (focus-register-context manager
                            (make-focus-context :id :a :kind :scope
                                                :parent-id :root
                                                :key '(:scope :doc)))
    (is (eq :a (focus-context-id (focus-find-context-by-key manager '(:scope :doc)))))
    (signals focus-error
      (focus-register-context manager
                              (make-focus-context :id :b :kind :scope
                                                  :parent-id :root
                                                  :key '(:scope :doc))))
    ;; Unregister releases the key.
    (focus-unregister-context manager :a)
    (is (null (focus-find-context-by-key manager '(:scope :doc))))))

(test focus-prune-ephemeral-only
  (let* ((manager (make-focus-manager :history-limit 8)))
    (focus-register-context manager
                            (make-focus-context :id :root :kind :frame))
    (focus-register-context manager
                            (make-focus-context :id :a :kind :pane :parent-id :root))
    (focus-register-context manager
                            (make-focus-context :id :s1 :kind :scope :parent-id :a
                                                :key '(:scope :one)
                                                :lifetime :ephemeral))
    (focus-register-context manager
                            (make-focus-context :id :s2 :kind :scope :parent-id :a
                                                :key '(:scope :two)
                                                :lifetime :persistent))
    (focus-activate manager :a)
    (focus-prune-ephemeral manager)
    (is (null (focus-manager-context manager :s1)))
    (is (not (null (focus-manager-context manager :s2))))
    ;; Active ephemeral context is not pruned.
    (focus-register-context manager
                            (make-focus-context :id :s3 :kind :scope :parent-id :a
                                                :key '(:scope :three)
                                                :lifetime :ephemeral))
    (focus-activate manager :s3)
    (focus-prune-ephemeral manager)
    (is (eq :s3 (focus-manager-active-id manager)))
    (is (not (null (focus-manager-context manager :s3))))))

(test binding-context-id-leaf
  (let* ((cursor (make-instance 'text-cursor))
         (binding (make-instance 'binding
                                 :kind :editor
                                 :cursor cursor
                                 :context-id :a
                                 :generation 3)))
    (is (eq :a (binding-context-id binding)))
    (let ((snapshot (eikonal.focus::%snapshot-binding binding)))
      (is (eq :a (binding-snapshot-context-id snapshot))))))

;;; ---------------------------------------------------------------------------
;;; 21b. UC2：binding 叶子携带 cursor 的选区/活动标志/goal/marks
;;; ---------------------------------------------------------------------------

(test binding-snapshot-carries-cursor-state
  (let* ((frame (make-focus-frame))
         (navigable (make-fake-list))
         (cursor (make-registered-cursor frame navigable 2 :class 'text-cursor))
         (anchor (make-location :navigable navigable :position 1 :revision 0)))
    (setf (cursor-anchor cursor) anchor
          (cursor-selection-active-p cursor) t
          (text-cursor-goal cursor) '(:goal 5)
          (cursor-marks cursor) (list anchor))
    (activate-binding frame cursor :kind :editor :pane :pane-1 :event-target :pane-1)
    (let* ((binding (current-binding frame))
           (snapshot (eikonal.focus::%snapshot-binding binding)))
      (is (location= anchor (binding-anchor binding)))
      (is (eq t (binding-selection-active-p binding)))
      (is (equal '(:goal 5) (binding-goal binding)))
      (is (equal (list anchor) (binding-marks binding)))
      (is (location= anchor (binding-snapshot-anchor snapshot)))
      (is (eq t (binding-snapshot-selection-active-p snapshot)))
      (is (equal '(:goal 5) (binding-snapshot-goal snapshot)))
      (is (equal (list anchor) (binding-snapshot-marks snapshot)))
      ;; 快照不是 live alias；从快照恢复写回 cursor。
      (eikonal.focus:cursor-move
       cursor (eikonal.focus:make-move-operation :unit :item :direction :next))
      (is (location= anchor (binding-snapshot-anchor snapshot))
          "cursor 移动后快照 anchor 不变")
      (setf (cursor-anchor cursor) nil
            (cursor-selection-active-p cursor) nil
            (text-cursor-goal cursor) nil
            (cursor-marks cursor) nil)
      (eikonal.focus::%binding-from-snapshot frame snapshot)
      (is (location= anchor (cursor-anchor cursor)))
      (is (eq t (cursor-selection-active-p cursor)))
      (is (equal '(:goal 5) (text-cursor-goal cursor)))
      (is (equal (list anchor) (cursor-marks cursor))))))

(test focus-context-keeps-inactive-selection
  (multiple-value-bind (manager cursor-a cursor-b)
      (make-manager-fixture)
    (declare (ignore cursor-b))
    (focus-activate manager :a)
    (let ((anchor (make-location
                   :navigable (location-navigable (cursor-location cursor-a))
                   :position 2 :revision 0)))
      ;; ANCHOR 在但活动选区已清除：快照必须保持“失活”，不能从 consp 反推。
      (setf (cursor-anchor cursor-a) anchor
            (cursor-selection-active-p cursor-a) nil
            (text-cursor-goal cursor-a) '(:goal 9))
      (focus-snapshot-active manager)
      (let ((context (focus-manager-context manager :a)))
        (is (location= anchor (car (focus-context-selection context))))
        (is (null (focus-context-selection-active-p context)))
        (is (equal '(:goal 9) (focus-context-goal context))))
      (focus-activate manager :b)
      (focus-activate manager :a)
      (is (location= anchor (cursor-anchor cursor-a)))
      (is (null (cursor-selection-active-p cursor-a))
          "A→B→A 后 anchor 在、选区仍失活")
      (is (equal '(:goal 9) (text-cursor-goal cursor-a)))
      ;; 再显式打开活动选区，切换后恢复为活动。
      (setf (cursor-selection-active-p cursor-a) t)
      (focus-snapshot-active manager)
      (focus-activate manager :b)
      (focus-activate manager :a)
      (is (eq t (cursor-selection-active-p cursor-a)))
      (is (location= anchor (cursor-anchor cursor-a))))))

(test focus-manager-leaf-binding-projection
  (multiple-value-bind (manager cursor-a cursor-b)
      (make-manager-fixture)
    (declare (ignore cursor-b))
    (focus-activate manager :a)
    (let ((anchor (make-location
                   :navigable (location-navigable (cursor-location cursor-a))
                   :position 3 :revision 0)))
      (setf (cursor-anchor cursor-a) anchor
            (cursor-selection-active-p cursor-a) t
            (text-cursor-goal cursor-a) '(:goal 11)
            (cursor-marks cursor-a) (list anchor))
      (let* ((binding (focus-manager-binding manager))
             (snapshot (eikonal.focus::%snapshot-binding binding)))
        (is (eikonal.focus:binding-p binding))
        (is (eq :a (binding-context-id binding)))
        (is (eq cursor-a (binding-cursor binding)))
        (is (eq :a (binding-pane binding)))
        (is (eq :editor (binding-kind binding)))
        (is (location= (cursor-location cursor-a) (binding-snapshot-location snapshot)))
        (is (location= anchor (binding-anchor binding)))
        (is (eq t (binding-selection-active-p binding)))
        (is (equal '(:goal 11) (binding-goal binding)))
        (is (equal (list anchor) (binding-marks binding)))
        ;; 只读投影：不写 cursor/manager。
        (is (equal (focus-manager-active-path manager)
                   (focus-path-context-ids (focus-manager-path manager))))))))


;;; ---------------------------------------------------------------------------
;;; 22. FM4 F4.2：scope 代数（enter/exit/suspend/resume/reconcile）
;;; ---------------------------------------------------------------------------

(defclass fake-scope (fake-list)
  ((scope-key :initarg :scope-key :initform nil :reader fake-scope-key)))

(defmethod navigable-key ((scope fake-scope))
  (fake-scope-key scope))

(test focus-scope-enter-exit-resume
  (multiple-value-bind (manager cursor-a cursor-b navigable-a)
      (make-manager-fixture)
    (declare (ignore cursor-b))
    (focus-activate manager :a)
    (let* ((scope (make-instance 'fake-scope
                                 :scope-key '(:fake :one)
                                 :items (fake-list-items navigable-a)))
           (key '(:scope :one)))
      (let ((child (focus-enter-scope manager :a key scope :position 2)))
        (is (eq :scope (focus-context-kind child)))
        (is (eq (focus-context-id child) (focus-manager-active-id manager)))
        (is (= 2 (location-position (cursor-location cursor-a))))
        (is (equal (list :root :a (focus-context-id child))
                   (focus-manager-active-path manager)))
        ;; Same key reuses the suspended child and restores its state.
        (focus-exit-scope manager (focus-context-id child))
        (is (eq :a (focus-manager-active-id manager)))
        (is (= 0 (location-position (cursor-location cursor-a))))
        (let ((again (focus-enter-scope manager :a key scope)))
          (is (eq (focus-context-id child) (focus-context-id again)))
          (is (= 2 (location-position (cursor-location cursor-a)))))
        ;; Suspend the active scope, activate another pane, then resume.
        (focus-suspend-scope manager (focus-context-id child))
        (focus-activate manager :b)
        (is (eq :b (focus-manager-active-id manager)))
        (focus-resume-scope manager (focus-context-id child))
        (is (eq (focus-context-id child) (focus-manager-active-id manager)))
        (is (= 2 (location-position (cursor-location cursor-a))))
        ;; Reconcile maps a suspended scope to the new revision.
        (focus-exit-scope manager (focus-context-id child))
        (setf (fake-list-revision scope) 1)
        (multiple-value-bind (updated pruned)
            (focus-reconcile-scope manager :revision 1)
          (is (plusp updated))
          (is (zerop pruned)))
        (is (= 1 (location-revision (focus-context-location child))))
        ;; A suspended ephemeral scope is pruned; the pane stays.
        (focus-prune-ephemeral manager)
        (is (null (focus-manager-context manager (focus-context-id child))))
        (is (not (null (focus-manager-context manager :a))))))))

(test focus-scope-suspend-keeps-context
  (multiple-value-bind (manager cursor-a cursor-b navigable-a)
      (make-manager-fixture)
    (declare (ignore cursor-b))
    (focus-activate manager :a)
    (let* ((scope (make-instance 'fake-scope
                                 :scope-key '(:fake :two)
                                 :items (fake-list-items navigable-a)))
           (child (focus-enter-scope manager :a '(:scope :two) scope :position 3)))
      (focus-suspend-scope manager (focus-context-id child))
      (is (= 3 (location-position (cursor-location cursor-a))))
      (is (not (null (focus-manager-context manager (focus-context-id child)))))
      (focus-exit-scope manager (focus-context-id child))
      (is (= 0 (location-position (cursor-location cursor-a)))))))

;;; ---------------------------------------------------------------------------
;;; 23. FM4 F4.3：modal layer（base-path / anchor / LIFO）
;;; ---------------------------------------------------------------------------

(test focus-modal-push-pop-base-path
  (multiple-value-bind (manager cursor-a)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let* ((modal (make-focus-context :id :mx :kind :modal :owner :mx))
           (pushed (focus-push-modal manager modal :anchor '(:at 10 20))))
      (is (eq pushed modal))
      (is (eq :mx (focus-manager-active-id manager)))
      (is (eq :a (focus-context-parent-id modal)))
      (is (equal '(:root :a) (focus-path-context-ids
                              (focus-context-base-path modal))))
      (is (equal '(:at 10 20) (focus-context-modal-anchor modal)))
      (let ((popped (focus-pop-modal manager)))
        (is (eq modal popped))
        (is (eq :a (focus-manager-active-id manager)))
        (is (null (focus-manager-context manager :mx)))
        (is (= 0 (location-position (cursor-location cursor-a))))))))

(test focus-modal-lifo-and-reanchor
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((m1 (make-focus-context :id :m1 :kind :modal :owner :m1))
          (m2 (make-focus-context :id :m2 :kind :modal :owner :m2)))
      (focus-push-modal manager m1 :anchor :one)
      (focus-push-modal manager m2 :anchor :two)
      (is (eq :m2 (focus-manager-active-id manager)))
      (is (equal '(:m2 :m1) (focus-manager-modal-stack manager)))
      (focus-reanchor manager :m2 :two-new)
      (is (eq :two-new (focus-context-modal-anchor m2)))
      ;; Esc pops only the top modal.
      (focus-pop-modal manager)
      (is (eq :m1 (focus-manager-active-id manager)))
      (is (equal '(:m1) (focus-manager-modal-stack manager)))
      (focus-pop-modal manager)
      (is (eq :a (focus-manager-active-id manager)))
      (is (null (focus-manager-modal-stack manager))))))

(test focus-modal-from-scope-returns-to-scope
  (multiple-value-bind (manager cursor-a cursor-b navigable-a)
      (make-manager-fixture)
    (declare (ignore cursor-b))
    (focus-activate manager :a)
    (let* ((scope (make-instance 'fake-scope
                                 :scope-key '(:fake :modal-scope)
                                 :items (fake-list-items navigable-a)))
           (child (focus-enter-scope manager :a '(:scope :modal-scope) scope
                                     :position 3))
           (modal (make-focus-context :id :picker-modal :kind :modal
                                      :owner :picker)))
      (focus-push-modal manager modal :anchor :editor-caret)
      (is (eq :picker-modal (focus-manager-active-id manager)))
      (focus-pop-modal manager)
      (is (eq (focus-context-id child) (focus-manager-active-id manager)))
      (is (= 3 (location-position (cursor-location cursor-a)))))))

(test focus-pane-a-b-a-restores-selection-and-goal
  (multiple-value-bind (manager cursor-a)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((anchor (make-location :navigable (location-navigable (cursor-location cursor-a))
                                 :position 2 :revision 0)))
      (setf (cursor-anchor cursor-a) anchor
            (cursor-selection-active-p cursor-a) t
            (text-cursor-goal cursor-a) '(:goal 7))
      (focus-snapshot-active manager)
      (focus-activate manager :b)
      ;; B has its own state; A's snapshot must survive.
      (focus-activate manager :a)
      (is (location= anchor (cursor-anchor cursor-a)))
      (is (equal '(:goal 7) (text-cursor-goal cursor-a)))
      (is (eq :a (focus-manager-active-id manager))))))

;;; ---------------------------------------------------------------------------
;;; 24. FM4 F4.5：沿 active path 合成 owner/command-table/capabilities/IME
;;; ---------------------------------------------------------------------------

(test focus-path-policy-composition
  (let* ((manager (make-focus-manager :history-limit 8)))
    (focus-register-context
     manager (make-focus-context
              :id :root :kind :frame
              :command-table :frame-table
              :capabilities '(:select :edit)
              :ime-policy :frame-ime
              :pointer-policy :frame-pointer))
    (focus-register-context
     manager (make-focus-context
              :id :pane :kind :pane :parent-id :root
              :owner :editor
              :command-table :pane-table
              :capabilities '(:select :read-only)
              :pointer-policy :pane-pointer))
    (focus-register-context
     manager (make-focus-context
              :id :scope :kind :scope :parent-id :pane
              :key '(:scope :x)
              :capabilities '(:select)))
    (focus-register-context
     manager (make-focus-context
              :id :modal :kind :modal :parent-id :scope
              :owner :question
              :command-table :question-table
              :ime-policy :question-ime
              :capabilities '(:select :read-only)))
    (focus-activate manager :modal)
    (let ((path (focus-manager-path manager))
          (policies (focus-path-policies manager (focus-manager-path manager))))
      (is (eq :question (getf policies :owner)))
      (is (eq :question-table (getf policies :command-table)))
      (is (eq :question-ime (getf policies :ime)))
      (is (eq :pane-pointer (getf policies :pointer)))
      (is (equal '(:select) (getf policies :capabilities)))
      (is (eq :modal (getf policies :active-id)))
      (is (eq :question-table
              (focus-path-command-table manager path)))
      (is (eq :question-ime
              (focus-path-ime-policy manager path)))
      (is (eq :pane-pointer
              (focus-path-pointer-policy manager path)))
      (is (equal '(:select)
                 (focus-path-capabilities manager path)))
      (is (eq :question (focus-path-owner manager path)))
      ;; modal 关掉后，命令表/owner 回落到 pane，capabilities 仍是 pane 的交集。
      (focus-unregister-context manager :modal)
      (focus-activate manager :pane)
      (let ((pane-path (focus-manager-path manager)))
        (is (eq :pane-table (focus-path-command-table manager pane-path)))
        (is (eq :editor (focus-path-owner manager pane-path)))
        (is (equal '(:select)
                   (focus-path-capabilities manager pane-path)))))))

;;; ---------------------------------------------------------------------------
;;; 25. FM4 F4.6：path 事务 / deferred repair / queue request
;;; ---------------------------------------------------------------------------

(test focus-manager-transition-records-path-plan
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (focus-activate manager :b)
    (let ((plan (focus-manager-last-plan manager)))
      (is (focus-plan-p plan))
      (is (equal '(:root :a)
                 (focus-path-context-ids (focus-plan-from-path plan))))
      (is (equal '(:root :b)
                 (focus-path-context-ids (focus-plan-to-path plan))))
      (is (eq :complete (focus-plan-projection-status plan)))
      (is (equal '(:root :b)
                 (getf (focus-manager-last-transition manager) :to-path))))))

(test focus-manager-transition-error-rolls-back-path
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((before (focus-manager-path manager)))
      (handler-case
          (with-focus-manager-transition (manager :reason :command)
            (focus-activate manager :b)
            (error "boom"))
        (error () nil))
      (is (focus-path= before (focus-manager-path manager)))
      (is (eq :a (focus-manager-active-id manager))))))

(test focus-path-plan-deferred-repair
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let* ((from (focus-manager-path manager))
           (to (make-focus-path :context-ids '(:root :b)
                                :active-id :b
                                :generation (focus-manager-generation manager)))
           (plan (make-focus-path-plan :from-path from :to-path to
                                       :reason :command
                                       :generation (focus-manager-generation manager)))
           (result (apply-focus-path-plan manager plan :projection :deferred)))
      (is (eq :deferred result))
      (is (not (null (focus-manager-pending-repair manager))))
      (is (eq :a (focus-manager-active-id manager)))
      (is (focus-manager-repair-projection manager))
      (is (eq :b (focus-manager-active-id manager)))
      (is (null (focus-manager-pending-repair manager))))))

(test focus-queue-request-revalidates
  (multiple-value-bind (manager)
      (make-manager-fixture)
    (focus-activate manager :a)
    (let ((ran nil))
      (focus-manager-enqueue-request
       manager
       (make-focus-queue-request :context-id :b :reason :command
                                 :generation (focus-manager-generation manager)
                                 :thunk (lambda () (setf ran :ok))))
      (with-focus-manager-transition (manager :reason :command)
        (focus-activate manager :a))
      (is (eq :ok ran))
      (is (eq :b (focus-manager-active-id manager))))
    ;; Deleted target is dropped, not applied.
    (let ((ran nil))
      (focus-manager-enqueue-request
       manager
       (make-focus-queue-request :context-id :missing :reason :command
                                 :thunk (lambda () (setf ran :bad))))
      (with-focus-manager-transition (manager :reason :command)
        (focus-activate manager :a))
      (is (null ran)))
    ;; Expired request is dropped.
    (let ((ran nil))
      (focus-manager-enqueue-request
       manager
       (make-focus-queue-request :context-id :b :reason :command
                                 :valid-until 0
                                 :thunk (lambda () (setf ran :bad))))
      (with-focus-manager-transition (manager :reason :command)
        (focus-activate manager :a))
      (is (null ran)))))
