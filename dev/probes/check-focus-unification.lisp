;;; check-focus-unification.lisp --- FM1.6 第一片：纯层统一性矩阵（C1–C31 抽样）。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-focus-unification.lisp
;;;
;;; 这是“新增一个假 picker 不改焦点代码”的验收用例：探针只声明
;;;   候选（list-row）-> list-navigable -> list-cursor -> picker-model
;;; 然后全部走 eikonal.focus 的通用 API（cursor-move / activate-binding /
;;; with-focus-transition / damage / async-session）。
;;;
;;; 纯层，不加载 CLIM、不开窗；真实文本/picker/窗口容器的 GUI 矩阵、
;;; 多 frame OS 路由、golden/fuzz 仍归后续切片。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun signals-p (thunk type name)
  (handler-case
      (progn (funcall thunk)
             (check name nil "没有抛条件"))
    (error (condition)
      (check name (typep condition type) (princ-to-string condition)))))

;;; ---------------------------------------------------------------------------
;;; 假 picker：只提供“行 + 投影”，不碰 focus 代码
;;; ---------------------------------------------------------------------------

(defun make-unified-picker (&key (labels '("alpha" "beta" "gamma")))
  (let* ((rows (coerce (loop for label in labels
                             for index from 0
                             collect (eikonal.focus:make-list-row
                                      :label label :id label
                                      :source-index index))
                       'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
         (cursor (make-instance 'eikonal.focus:list-cursor
                                :location (eikonal.focus:make-location
                                           :navigable navigable
                                           :position 0 :revision 0))))
    (values (eikonal.focus:make-picker-model
             :source navigable :cursor cursor
             :row-height 22 :viewport-height 88 :width 320)
            cursor
            navigable)))

;;; ---------------------------------------------------------------------------
;;; C1/C2/C5/C6/C13：位置/指针/投影
;;; ---------------------------------------------------------------------------

(multiple-value-bind (picker cursor navigable) (make-unified-picker)
  (let* ((location (eikonal.focus:cursor-location cursor))
         (row (eikonal.focus:picker-row-at-cursor picker)))
    (check "C1 cursor 绑定 navigable + revision + 合法位置"
           (and (eq (eikonal.focus:picker-model-navigable picker)
                    (eikonal.focus:location-navigable location))
                (eql 0 (eikonal.focus:location-revision location))
                (eql 0 (eikonal.focus:location-position location))))
    (check "C1 空 picker 显式 detached（position NIL）"
           (progn
             (eikonal.focus:picker-set-query picker "zzz")
             (and (eikonal.focus:picker-empty-p picker)
                  (null (eikonal.focus:location-position
                         (eikonal.focus:cursor-location cursor))))))
    (eikonal.focus:picker-type-ahead-reset picker)
    ;; C2：候选保留按 :ID（行名）而不是裸 index。
    (eikonal.focus:cursor-jump
     cursor
     (eikonal.focus:make-location :navigable
                                  (eikonal.focus:picker-model-navigable picker)
                                  :position 1 :revision 0))
    (eikonal.focus:picker-set-query picker "bet")
    (let ((row (eikonal.focus:picker-row-at-cursor picker)))
      (check "C2 过滤后 cursor 仍落在同一行（按 :ID 保留）"
             (and row (string= "beta" (eikonal.focus:list-row-label row)))
             (format nil "row=~s count=~d" row
                     (eikonal.focus:picker-row-count picker))))
    (eikonal.focus:picker-type-ahead-reset picker)
    ;; C6：投影不写 cursor。
    (let ((before (eikonal.focus:cursor-location cursor)))
      (eikonal.focus:view-cursor-geometry picker cursor)
      (eikonal.focus:picker-visible-row-indices picker)
      (check "C6 求几何/可见行不改 cursor"
             (eikonal.focus:location= before
                                      (eikonal.focus:cursor-location cursor))))
    ;; C13：geometry ↔ rect ↔ point 互逆。
    (let ((ok t))
      (dolist (index '(0 1 2))
        (let* ((location (eikonal.focus:make-location
                          :navigable (eikonal.focus:picker-model-navigable picker)
                          :position index :revision 0))
               (geometry (first (eikonal.focus:view-location-geometry
                                 picker location)))
               (back (eikonal.focus:view-rect->cursor picker geometry)))
          (unless (eql index (eikonal.focus:location-position back))
            (setf ok nil))))
      (check "C13 geometry ↔ rect 互逆（3 行）" ok))))

;;; ---------------------------------------------------------------------------
;;; C3/C4/C7/C12/C15/C21/C26/C27/C30：binding/transition
;;; ---------------------------------------------------------------------------

(let ((frame (eikonal.focus:make-focus-frame)))
  (multiple-value-bind (picker cursor navigable) (make-unified-picker)
    (declare (ignore navigable))
    (eikonal.focus:register-cursor frame cursor)
    (let ((geometry (first (eikonal.focus:view-location-geometry
                            picker (eikonal.focus:cursor-location cursor))))
          (damage-entry nil))
      (setf damage-entry
            (eikonal.focus:make-damage-rect :geometry geometry :revision 1))
      (eikonal.focus:activate-binding
       frame cursor
       :kind :question :pane :transcript :event-target :transcript
       :command-table :question-table
       :reason :modal-push
       :damage (list damage-entry)
       :ime '(:op :close)
       :overlays '(:push :question))
      (let* ((binding (eikonal.focus:current-binding frame))
             (transition (eikonal.focus:frame-last-transition frame))
             (plan (eikonal.focus:transition-plan transition))
             (snapshot (eikonal.focus:focus-plan-to plan)))
        (check "C3 每帧恰好一个活动 binding"
               (and binding (eql 1 (length (eikonal.focus:frame-binding-stack frame)))))
        (check "C3 活动 cursor 唯一"
               (and (eikonal.focus:cursor-active-p frame cursor)
                    (null (eikonal.focus:cursor-active-p
                           frame (make-instance 'eikonal.focus:list-cursor)))))
        (check "C7 event-target/命令表由 binding 派生"
               (and (eq :transcript (eikonal.focus:binding-event-target binding))
                    (eq :question-table
                        (eikonal.focus:binding-command-table binding))))
        (check "C12 transition 带 from/to 快照 + damage/IME/overlay"
               (and (eikonal.focus:binding-snapshot-p snapshot)
                    (null (eikonal.focus:focus-plan-from plan))
                    (equal (list damage-entry)
                           (eikonal.focus:focus-plan-damage plan))
                    (equal '(:op :close) (eikonal.focus:focus-plan-ime plan))
                    (equal '(:push :question)
                           (eikonal.focus:focus-plan-overlays plan))))
        (check "C15 IME 效果被记录"
               (member '(:op :close)
                       (eikonal.focus::%frame-ime-log frame) :test #'equal))
        (check "C21 只有活动 cursor 画活动光标（唯一 binding cursor）"
               (eq cursor (eikonal.focus:binding-cursor binding)))
        (check "C29 damage/几何分开：damage 是旧/新几何 + revision"
               (and (eikonal.focus:damage-rect-p damage-entry)
                    (eikonal.focus:geometry-rect-p
                     (eikonal.focus:damage-rect-geometry damage-entry))))
        (check "C30 快照不是 live alias：cursor 移动不改 snapshot location"
               (let ((before (eikonal.focus:binding-snapshot-location snapshot)))
                 (eikonal.focus:cursor-move
                  cursor
                  (eikonal.focus:make-move-operation
                   :unit :item :direction :next))
                 (eikonal.focus:location= before
                                          (eikonal.focus:binding-snapshot-location
                                           snapshot))))
        (signals-p
         (lambda () (eikonal.focus:commit-focus-transition transition))
         'eikonal.focus:invalid-focus-state
         "C26 重复 commit 报 invalid-focus-state")
        (check "C27 journal 记录了 apply 的步骤"
               (plusp (length (eikonal.focus:transition-journal transition))))))))

;;; ---------------------------------------------------------------------------
;;; C4/C19：modal pop、嵌套排队、错误回滚
;;; ---------------------------------------------------------------------------

(multiple-value-bind (picker-a cursor-a) (make-unified-picker
                                         :labels '("a0" "a1"))
  (declare (ignore picker-a))
  (multiple-value-bind (picker-b cursor-b) (make-unified-picker
                                           :labels '("b0" "b1"))
    (declare (ignore picker-b))
    (let* ((frame (eikonal.focus:make-focus-frame))
           (snapshot-a
             (eikonal.focus:make-binding-snapshot
              :kind :editor :cursor-id (eikonal.focus:cursor-id cursor-a)
              :location (eikonal.focus:cursor-location cursor-a)
              :pane :pane-a :event-target :pane-a
              :command-table :editor-table :generation 0)))
      (eikonal.focus:register-cursor frame cursor-a)
      (eikonal.focus:register-cursor frame cursor-b)
      (eikonal.focus:activate-binding frame cursor-a
                                      :kind :editor :pane :pane-a
                                      :event-target :pane-a
                                      :reason :modal-push)
      (let ((snapshot-a (eikonal.focus::%snapshot-binding
                          (eikonal.focus:current-binding frame))))
        (eikonal.focus:activate-binding frame cursor-b
                                        :kind :question :pane :pane-q
                                        :event-target :pane-q
                                        :reason :modal-push)
        (check "C4 modal push 后深度 2"
               (eql 2 (length (eikonal.focus:frame-binding-stack frame))))
        (eikonal.focus::deactivate-binding frame :reason :modal-pop)
        (check "C4 modal pop 恢复原 binding（含 pane/event-target）"
               (and (eql 1 (length (eikonal.focus:frame-binding-stack frame)))
                    (eq cursor-a
                        (eikonal.focus:binding-cursor
                         (eikonal.focus:current-binding frame)))
                    (eq :pane-a
                        (eikonal.focus:binding-pane
                         (eikonal.focus:current-binding frame)))))
        ;; C19：转移中再次请求默认排队；错误转移回滚。
        (eikonal.focus:with-focus-transition (frame snapshot-a :reason :command)
          (eikonal.focus:activate-binding frame cursor-b
                                          :kind :editor :pane :pane-b
                                          :event-target :pane-b))
        (check "C19 转移中再次请求默认排队，最后一个生效"
               (eq cursor-b (eikonal.focus:binding-cursor
                             (eikonal.focus:current-binding frame))))
        (let ((before (eikonal.focus:current-binding frame)))
          (handler-case
              (eikonal.focus:with-focus-transition (frame snapshot-a :reason :command)
                (error "boom"))
            (error () nil))
          (check "C19 body 抛错回滚到 from"
                 (eq before (eikonal.focus:current-binding frame))))))))

;;; ---------------------------------------------------------------------------
;;; C8：cursor preview 事务
;;; ---------------------------------------------------------------------------

(multiple-value-bind (picker cursor) (make-unified-picker)
  (declare (ignore picker))
  (let ((origin (eikonal.focus:cursor-location cursor)))
    (eikonal.focus:cursor-begin-transaction cursor)
    (eikonal.focus:cursor-preview
     cursor
     (eikonal.focus:make-location
      :navigable (eikonal.focus:location-navigable origin)
      :position 2 :revision 0))
    (eikonal.focus:cursor-rollback cursor)
    (check "C8 preview abort 回滚 origin"
           (eikonal.focus:location= origin (eikonal.focus:cursor-location cursor)))
    (eikonal.focus:cursor-begin-transaction cursor)
    (eikonal.focus:cursor-preview
     cursor
     (eikonal.focus:make-location
      :navigable (eikonal.focus:location-navigable origin)
      :position 1 :revision 0))
    (eikonal.focus:cursor-commit cursor)
    (check "C8 preview commit 保留新位置"
           (eql 1 (eikonal.focus:location-position
                   (eikonal.focus:cursor-location cursor))))))

;;; ---------------------------------------------------------------------------
;;; C11/C18：多 frame 独立、frame focus 状态
;;; ---------------------------------------------------------------------------

(let* ((frame-a (eikonal.focus:make-focus-frame))
       (frame-b (eikonal.focus:make-focus-frame)))
  (multiple-value-bind (picker-a cursor-a) (make-unified-picker)
    (declare (ignore picker-a))
    (multiple-value-bind (picker-b cursor-b) (make-unified-picker)
      (declare (ignore picker-b))
      (eikonal.focus:activate-binding frame-a cursor-a
                                      :kind :editor :pane :pane-a
                                      :event-target :pane-a)
      (eikonal.focus:activate-binding frame-b cursor-b
                                      :kind :editor :pane :pane-b
                                      :event-target :pane-b)
      (check "C11 两个 frame 各一个 binding，互不共享"
             (and (eq cursor-a (eikonal.focus:binding-cursor
                                (eikonal.focus:current-binding frame-a)))
                  (eq cursor-b (eikonal.focus:binding-cursor
                                (eikonal.focus:current-binding frame-b)))
                  (not (eq (eikonal.focus:current-binding frame-a)
                           (eikonal.focus:current-binding frame-b)))))
      (eikonal.focus:handle-frame-focus frame-a :inactive)
      (check "C18 非 active frame 不收键，但仍保留 binding"
             (and (not (eikonal.focus:frame-accepts-key-p frame-a))
                  (eikonal.focus:frame-accepts-key-p frame-b)
                  (eq cursor-a (eikonal.focus:binding-cursor
                                (eikonal.focus:current-binding frame-a)))))
      (eikonal.focus:handle-frame-focus frame-a :active)
      (check "C18 重新 active 不跳焦点"
             (eq cursor-a (eikonal.focus:binding-cursor
                           (eikonal.focus:current-binding frame-a)))))))

;;; ---------------------------------------------------------------------------
;;; C20/C29：damage 幂等 + 每键不构造 transition
;;; ---------------------------------------------------------------------------

(multiple-value-bind (picker cursor) (make-unified-picker)
  (let* ((location (eikonal.focus:cursor-location cursor))
         (next (eikonal.focus:cursor-moved
                cursor
                (eikonal.focus:make-move-operation
                 :unit :item :direction :next)))
         (first (eikonal.focus:make-cursor-delta-between picker location next))
         (second (eikonal.focus:make-cursor-delta-between picker location next))
         (transitions eikonal.focus::*focus-transition-count*)
         (plans eikonal.focus::*focus-plan-count*))
    (check "C20 同一 old/new 的 damage 幂等"
           (eikonal.focus:damage=
            (first (eikonal.focus:cursor-delta-damage first))
            (first (eikonal.focus:cursor-delta-damage second))))
    (dotimes (index 100)
      (declare (ignore index))
      (eikonal.focus:cursor-moved
       cursor
       (eikonal.focus:make-move-operation :unit :item :direction :next)))
    (check "C29 100 次 cursor 移动不构造 transition/plan"
           (and (= transitions eikonal.focus::*focus-transition-count*)
                (= plans eikonal.focus::*focus-plan-count*)))))

;;; ---------------------------------------------------------------------------
;;; C22：async session 的 generation/取消/超时
;;; ---------------------------------------------------------------------------

(let ((session (make-instance 'eikonal.focus:async-session)))
  (let ((generation (eikonal.focus:async-session-begin
                     session :timeout-seconds 10 :now 0)))
    (check "C22 过期 generation 丢弃"
           (eq :stale (eikonal.focus:async-session-accept-result
                       session (1- generation) :late :now 1)))
    (check "C22 当前 generation 接受"
           (eq :accepted (eikonal.focus:async-session-accept-result
                          session generation :ok :now 1))))
  (let ((generation (eikonal.focus:async-session-begin
                     session :timeout-seconds 10 :now 0)))
    (check "C22 超时后不写结果"
           (and (eq :timed-out
                    (eikonal.focus:async-session-accept-result
                     session generation :late :now 11))
                (null (eikonal.focus:async-session-result session)))))
  (let ((generation (eikonal.focus:async-session-begin
                     session :timeout-seconds 10 :now 0)))
    (eikonal.focus:async-session-cancel session)
    (check "C22 取消后回调丢弃"
           (eq :stale (eikonal.focus:async-session-accept-result
                       session generation :late :now 1)))))

;;; ---------------------------------------------------------------------------
;;; C28：条件 + restart
;;; ---------------------------------------------------------------------------

(let ((frame (eikonal.focus:make-focus-frame)))
  (multiple-value-bind (picker cursor) (make-unified-picker)
    (declare (ignore picker))
    (let ((snapshot (eikonal.focus:make-binding-snapshot
                     :kind :editor :cursor-id (gensym "MISSING-")
                     :pane :pane-x :event-target :pane-x)))
      (handler-case
          (eikonal.focus:with-focus-transition (frame snapshot :reason :command) nil)
        (eikonal.focus:cursor-detached ()
          (check "C28 未注册 cursor 报 cursor-detached" t)))
      (check "C28 失败后没有半开 binding"
             (null (eikonal.focus:current-binding frame))))
    (eikonal.focus:register-cursor frame cursor)
    (eikonal.focus:activate-binding frame cursor :kind :editor
                                    :pane :pane-1 :event-target :pane-1)
    (let ((generation (eikonal.focus:frame-focus-generation frame)))
      (check "C28 stale-generation + continue-with-old-binding restart"
             (and (not (eikonal.focus:generation-current-p frame (1- generation)))
                  (null
                   (handler-bind ((eikonal.focus:stale-generation
                                    (lambda (condition)
                                      (declare (ignore condition))
                                      (invoke-restart
                                       'eikonal.focus:continue-with-old-binding))))
                     (eikonal.focus:ensure-current-generation
                      frame (1- generation)))))))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ FOCUS-UNIFICATION：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-UNIFICATION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-UNIFICATION-FAILED~%") (uiop:quit 1)))
