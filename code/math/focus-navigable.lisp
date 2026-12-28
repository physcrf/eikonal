;;;; focus-navigable.lisp --- FM2 S4c CE3：公式子环境的 eikonal.focus 适配器。
;;;;
;;;; 公式的位置真相仍是 document position + `document-position-internal`
;;;; （FM2 D2）：这里不引入第二套坐标。scope 只在**结构编辑器真的在这个公式里**
;;;; 时出现（`FORMULA-EDITOR-ACTIVE-P` + caret 在公式节点上）；否则位置由 document
;;;; （或它所在的表格）认领，普通点击/移动不受影响。
;;;;
;;;; 单位（FM2 D3）：
;;;;   :token          当前内容格的下/上一格（复用 FORMULA-EDITOR-FOCUS-SIBLING）
;;;;   :subexpression  进入第一个内容子式 / 回到父级（FOCUS-CHILD / FOCUS-PARENT）
;;;;   :script         基 ↔ 上下标（与上下键同一套显式规则 FORMULA-EDITOR-MOVE）
;;;;
;;;; 移动是可逆包装：快照 path/offset/anchor → 调现有输入引擎 → 读回；失败恢复，
;;;; 不在适配器里重写输入引擎。
(cl:in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 位置与 scope 身份
;;; ---------------------------------------------------------------------------

(defun %formula-document-path (state)
  "STATE 里公式在 document 里的节点路径。"
  (or (formula-edit-state-node-path state)
      (let* ((view-state (formula-edit-state-view-state state))
             (caret (and view-state (api:view-state-caret view-state))))
        (and caret (api:document-position-path caret)))))

(defun %formula-position-p (position state)
  "POSITION 的节点路径是否就是 STATE 的公式节点。"
  (let ((path (and position (api:document-position-path position)))
        (formula-path (%formula-document-path state)))
    (and path formula-path (equalp path formula-path))))

(defclass formula-navigable ()
  ((state :initarg :state :reader formula-navigable-state)
   (formula :initarg :formula :reader formula-navigable-formula)
   (node-path :initarg :node-path :reader formula-navigable-path)
   (document :initarg :document :reader formula-navigable-document))
  (:documentation
   "一个**正在结构编辑**的公式的焦点 scope；位置是 document position + internal。"))

(defmethod print-object ((navigable formula-navigable) stream)
  (print-unreadable-object (navigable stream :type t)
    (format stream "identity=~a path=~a"
            ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
            (ignore-errors (formula-identity (formula-navigable-formula navigable)))
            (formula-navigable-path navigable))))

(defmethod eikonal.focus:navigable-document ((navigable formula-navigable))
  (formula-navigable-document navigable))

(defmethod eikonal.focus:navigable-capabilities ((navigable formula-navigable))
  (declare (ignore navigable))
  '(:token :subexpression :script))

(defmethod eikonal.focus:navigable-revision ((navigable formula-navigable))
  (eikonal.document:document-revision (formula-navigable-document navigable)))

(defmethod eikonal.focus:navigable-focus-mode ((navigable formula-navigable))
  "只读页/只读公式复制整条，但仍可移动/选择；编辑闸在命令层。

view-state 拿不到 session，这里直接问 document 的只读标志（buffer/document 都实现
`EIKONAL.BASE:DOCUMENT-READ-ONLY-P`）。
"
  ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
  (if (ignore-errors
        (eikonal.base:document-focus-read-only-p
         (formula-navigable-document navigable)))
      :read-only
      :caret))

(defun %current-formula-position (navigable)
  "当前 state 的 document 位置（带 internal）；没有给节点起点。"
  (let* ((state (formula-navigable-state navigable))
         (view-state (formula-edit-state-view-state state))
         (caret (and view-state (api:view-state-caret view-state)))
         (path (formula-navigable-path navigable)))
    (if (and caret (%formula-position-p caret state))
        caret
        (api:make-document-position-path
         path 0
         (formula-internal-coordinate
          (formula-edit-state-path-slot state)
          (formula-edit-state-offset-slot state))))))

(defmethod eikonal.focus:navigable-default-position ((navigable formula-navigable))
  (%current-formula-position navigable))

(defmethod eikonal.focus:navigable-item-at ((navigable formula-navigable) position)
  (when (%formula-position-p position (formula-navigable-state navigable))
    position))

(defmethod eikonal.focus:position= ((navigable formula-navigable) first second)
  (declare (ignore navigable))
  (and first second (eikonal.document:position= first second)))

(defmethod eikonal.focus:navigable-clamp-position ((navigable formula-navigable)
                                                   position)
  (or (eikonal.focus:navigable-item-at navigable position)
      (eikonal.focus:navigable-default-position navigable)))

;;; ---------------------------------------------------------------------------
;;; 移动：可逆包装现有输入引擎
;;; ---------------------------------------------------------------------------

(defun %formula-snapshot (state)
  (list :path (formula-edit-state-path-slot state)
        :offset (formula-edit-state-offset-slot state)
        :anchor (formula-edit-state-anchor state)
        :gap (formula-edit-state-gap state)))

(defun %formula-restore (state snapshot)
  ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
  (ignore-errors
    (formula-editor-focus state (formula-edit-state-formula-or-error state)
                          (getf snapshot :path)
                          (getf snapshot :offset)))
  ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
  (ignore-errors (setf (formula-edit-state-anchor state) (getf snapshot :anchor)))
  (let ((gap (getf snapshot :gap)))
    (when (and gap
               (formula-gap-valid-p (formula-edit-state-formula-or-error state)
                                    gap))
      (setf (formula-edit-state-gap state) gap)))
  state)

(defun %formula-move-token (navigable direction)
  "内容格前后移动；越界返回 NIL（由调用方译成 :exit）。"
  (let* ((state (formula-navigable-state navigable))
         (forward-p (member direction '(:forward :down) :test #'eq))
         (snapshot (%formula-snapshot state)))
    (handler-case
        (progn
          (if forward-p
              (formula-editor-focus-next state)
              (formula-editor-focus-previous state))
          t)
      (error ()
        (%formula-restore state snapshot)
        nil))))

(defun %formula-move-subexpression (navigable direction)
  "进入第一个内容子式（:down/:forward）或回父级（:up/:backward）；到根返回 NIL。"
  (let* ((state (formula-navigable-state navigable))
         (enter-p (member direction '(:down :forward) :test #'eq))
         (snapshot (%formula-snapshot state)))
    (handler-case
        (progn
          (if enter-p
              (let* ((current (formula-editor-current state))
                     (indices (formula-content-argument-indices current)))
                (unless indices (error "no content argument"))
                (formula-editor-focus-child state (first indices)))
              ;; 根上没有父级：这是 :exit，不是「聚焦根」的空操作。
              (if (null (formula-edit-state-path state))
                  (return-from %formula-move-subexpression nil)
                  (formula-editor-focus-parent state)))
          t)
      (error ()
        (%formula-restore state snapshot)
        nil))))

(defun %formula-move-script (navigable direction)
  "基 ↔ 上下标：:down/:forward 从基进脚本，:up/:backward 从脚本回基。

上下键方向由脚本自己的上下标决定（上标朝上、下标朝下才是进脚本），交给
FORMULA-EDITOR-MOVE 执行同一套显式规则；没有可走的归属层返回 NIL。
"
  (let* ((state (formula-navigable-state navigable))
         (formula (formula-navigable-formula navigable))
         (current (formula-edit-state-path state))
         (forward (member direction '(:down :forward) :test #'eq))
         (snapshot (%formula-snapshot state)))
    (when current
      (let* ((expression (formula-node formula))
             (value (formula-path-value expression current))
             (entry (cond
                      ((formula-script-expression-p value)
                       (let ((indices (formula-content-argument-indices value)))
                         (list current
                               (append current (list (first indices)))
                               (append current (list (second indices)))
                               (formula-sup-expression-p value))))
                      (t (find-if
                          (lambda (entry)
                            (destructuring-bind (script base script-arg sup-p)
                                entry
                              (declare (ignore sup-p))
                              (if forward
                                  (and (not (equal current script))
                                       (formula-editor-path-prefix-p
                                        base current))
                                  (formula-editor-path-prefix-p
                                   script-arg current))))
                          (formula-editor-script-ancestors formula current))))))
        (when entry
          (destructuring-bind (script base script-arg sup-p) entry
            (declare (ignore script base script-arg))
            (let ((key (if forward
                           (if sup-p :up :down)
                           (if sup-p :down :up))))
              (handler-case
                  (and (formula-editor-move state key) t)
                (error ()
                  (%formula-restore state snapshot)
                  nil)))))))))

(defmethod eikonal.focus:navigable-focus-move ((navigable formula-navigable)
                                               position direction unit
                                               &key (count 1))
  (if (member unit '(:token :subexpression :script) :test #'eq)
      (let ((current position)
            (boundary nil)
            (moved t))
        (loop repeat count
              while moved
              do (setf moved
                       (ecase unit
                         (:token (%formula-move-token navigable direction))
                         (:subexpression
                          (%formula-move-subexpression navigable direction))
                         (:script
                          (%formula-move-script navigable direction))))
                 (unless moved
                   (setf boundary
                         (if (eq unit :token) :exit
                             (if (member direction '(:up :backward))
                                 :exit
                                 :end)))))
        (let* ((new-position (%current-formula-position navigable))
               (state (formula-navigable-state navigable))
               (view-state (formula-edit-state-view-state state)))
          ;; 把内部坐标写回 document caret；position 是唯一真相。
          (when (and view-state (%formula-position-p new-position state))
            (setf (api:view-state-caret view-state) new-position))
          (eikonal.focus:make-focus-move
           :location (eikonal.focus:make-location
                      :navigable navigable
                      :position new-position
                      :revision (eikonal.focus:navigable-revision navigable))
           :boundary (unless moved boundary)
           :direction direction)))
      (call-next-method)))

(defmethod eikonal.focus:navigable-exit ((navigable formula-navigable) position)
  "退出公式：父 document + 公式节点之后的第一个可停缝隙。"
  (declare (ignore position))
  (let* ((document (formula-navigable-document navigable))
         (path (formula-navigable-path navigable))
         (end (api:make-document-position-path path 0)))
    ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
    (let ((after (ignore-errors
                   (eikonal.document:document-gap-next document
                                                       (eikonal.document:document-position-canonical
                                                        document end)))))
      (when after
        (values document after)))))

;;; ---------------------------------------------------------------------------
;;; 快照 / 恢复 / 描述
;;; ---------------------------------------------------------------------------

(defmethod eikonal.focus:navigable-focus-state ((navigable formula-navigable)
                                                position)
  (declare (ignore position))
  (let* ((state (formula-navigable-state navigable))
         (view-state (formula-edit-state-view-state state)))
    (list :formula (formula-identity (formula-navigable-formula navigable))
          :node-path (formula-navigable-path navigable)
          :path (formula-edit-state-path-slot state)
          :offset (formula-edit-state-offset-slot state)
          :anchor (formula-edit-state-anchor state)
          :gap (formula-edit-state-gap state)
          :caret (and view-state (api:view-state-caret view-state))
          :revision (eikonal.focus:navigable-revision navigable))))

(defmethod eikonal.focus:navigable-restore-focus-state
    ((navigable formula-navigable) snapshot)
  (let* ((state (formula-navigable-state navigable))
         (document (formula-navigable-document navigable))
         (formula (formula-navigable-formula navigable))
         (same-formula
           ;; 结构编辑器可能已经退出（formula 被清掉）：失效快照不能把编辑器
           ;; 复活，restore 必须返回 NIL 让 manager 回退。
           (and (formula-editor-active-p state)
                (eq formula (formula-edit-state-formula state))
                (eql (getf snapshot :formula) (formula-identity formula))))
         (same-path
           (equalp (getf snapshot :node-path) (formula-navigable-path navigable)))
         (valid-path
           (and same-formula
                ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
                (ignore-errors
                  (formula-path-valid-p (formula-node formula)
                                        (getf snapshot :path))))))
    (when (and same-formula same-path valid-path)
      ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
      (ignore-errors
        (formula-editor-focus state formula
                              (getf snapshot :path)
                              (getf snapshot :offset)))
      ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
      (ignore-errors (setf (formula-edit-state-anchor state)
                           (getf snapshot :anchor)))
      (let ((gap (getf snapshot :gap)))
        (when (and gap
                   (formula-gap-valid-p formula gap))
          (setf (formula-edit-state-gap state) gap)))
      (let ((position (%current-formula-position navigable)))
        (when (and position
                   ; swallow-ok: 公式焦点快照/恢复/退出位置的探测回落；失效快照返回 NIL 让 manager 回退
                   (ignore-errors
                     (eikonal.document:document-position-valid-p document
                                                                 position)))
          (values position snapshot))))))

(defmethod eikonal.focus:navigable-focus-summary ((navigable formula-navigable)
                                                  position)
  "状态栏摘要：formula + 节点路径 + 内部 path + 只读。"
  (declare (ignore position))
  (let* ((state (formula-navigable-state navigable)))
    (list :kind :formula
          :path (formula-navigable-path navigable)
          :formula-path (formula-edit-state-path-slot state)
          :read-only (eq :read-only
                         (eikonal.focus:navigable-focus-mode navigable)))))

(defmethod eikonal.focus:navigable-describe-focus ((navigable formula-navigable))
  (values :formula
          (format nil "formula ~a"
                  (formula-navigable-path navigable))))

;;; ---------------------------------------------------------------------------
;;; provider：只有编辑器真的在这个公式里时，位置才派生 formula scope
;;; ---------------------------------------------------------------------------

(defun %formula-scope-provider (navigable position view-state)
  (when (and view-state
             (typep navigable 'eikonal.document:document))
    (let* ((state (formula-edit-state-of view-state))
           (formula (and state (formula-edit-state-formula state))))
      (when (and state formula
                 (formula-editor-active-p state)
                 (%formula-position-p position state))
        (make-instance 'formula-navigable
                       :state state
                       :formula formula
                       :node-path (%formula-document-path state)
                       :document navigable)))))

(eikonal.focus:register-navigable-scope-provider #'%formula-scope-provider
                                                :priority 30)
