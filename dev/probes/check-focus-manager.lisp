;;; check-focus-manager.lisp --- FM2 全局焦点管理器探针（S0）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-manager.lisp
;;;
;;; 纯层：不加载 CLIM、不开窗。检查 context registry / 单 active / 快照恢复 /
;;; revision 夹取 / 重复 activate 去重 / enter-leave 幂等 / sync-tree /
;;; 事务回滚 / generation / 固定 seed 的随机 fuzz。这是探针，不是门禁。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defpackage #:focus-manager-probe
  (:use #:common-lisp)
  (:shadowing-import-from #:eikonal.focus #:space)
  (:export #:run))
(in-package #:focus-manager-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

;;; ---------------------------------------------------------------------------
;;; fixture：假列表 navigable + 两个 pane cursor
;;; ---------------------------------------------------------------------------

(defclass probe-nav ()
  ((length :initarg :length :accessor probe-nav-length)
   (revision :initform 0 :accessor probe-nav-revision)))

(defun make-probe-nav (length)
  (make-instance 'probe-nav :length length))

(defmethod eikonal.focus:navigable-next ((n probe-nav) position (unit (eql :item)))
  (when (< position (1- (probe-nav-length n))) (1+ position)))
(defmethod eikonal.focus:navigable-prev ((n probe-nav) position (unit (eql :item)))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-item-at ((n probe-nav) position)
  (and (integerp position)
       (<= 0 position)
       (< position (probe-nav-length n))))
(defmethod eikonal.focus:navigable-capabilities ((n probe-nav)) '(:item))
(defmethod eikonal.focus:navigable-revision ((n probe-nav)) (probe-nav-revision n))
(defmethod eikonal.focus:position= ((n probe-nav) first second)
  (declare (ignore n))
  (= first second))
(defmethod eikonal.focus:navigable-clamp-position ((n probe-nav) position)
  (if (zerop (probe-nav-length n))
      0
      (max 0 (min position (1- (probe-nav-length n))))))

(defun make-fixture (&key (history-limit 64) (count-a 10) (count-b 10))
  (let* ((nav-a (make-probe-nav count-a))
         (nav-b (make-probe-nav count-b))
         (cursor-a (make-instance 'eikonal.focus:text-cursor
                                  :location (eikonal.focus:make-location
                                             :navigable nav-a :position 0
                                             :revision 0)))
         (cursor-b (make-instance 'eikonal.focus:text-cursor
                                  :location (eikonal.focus:make-location
                                             :navigable nav-b :position 0
                                             :revision 0)))
         (cursors (make-hash-table :test #'eq))
         (manager (eikonal.focus:make-focus-manager
                   :history-limit history-limit
                   :cursor-resolver (lambda (id) (gethash id cursors)))))
    (setf (gethash (eikonal.focus:cursor-id cursor-a) cursors) cursor-a
          (gethash (eikonal.focus:cursor-id cursor-b) cursors) cursor-b)
    (eikonal.focus:focus-register-context
     manager (eikonal.focus:make-focus-context :id :root :kind :frame))
    (eikonal.focus:focus-register-context
     manager
     (eikonal.focus:make-focus-context
      :id :a :kind :pane :parent-id :root
      :cursor-id (eikonal.focus:cursor-id cursor-a)
      :location (eikonal.focus:cursor-location cursor-a)))
    (eikonal.focus:focus-register-context
     manager
     (eikonal.focus:make-focus-context
      :id :b :kind :pane :parent-id :root
      :cursor-id (eikonal.focus:cursor-id cursor-b)
      :location (eikonal.focus:cursor-location cursor-b)))
    (values manager cursor-a cursor-b nav-a nav-b)))

(defun cursor-position (cursor)
  (eikonal.focus:location-position
   (eikonal.focus:cursor-location cursor)))

(defun jump (manager navigable position)
  (eikonal.focus:focus-jump
   manager (eikonal.focus:make-location :navigable navigable
                                        :position position :revision 0)))

;;; ---------------------------------------------------------------------------
;;; 1. 单 active + A -> B -> A 恢复
;;; ---------------------------------------------------------------------------

(multiple-value-bind (manager cursor-a cursor-b nav-a nav-b)
    (make-fixture)
  (eikonal.focus:focus-activate manager :a)
  (jump manager nav-a 4)
  (eikonal.focus:focus-activate manager :b)
  (jump manager nav-b 2)
  (eikonal.focus:focus-activate manager :a)
  (check "A -> B -> A 后 active 是 A" (eq :a (eikonal.focus:focus-manager-active-id manager)))
  (check "A 的旧位置恢复（4）" (= 4 (cursor-position cursor-a)))
  (check "B 仍保存自己的位置（2）" (= 2 (cursor-position cursor-b)))
  (check "active path 只有 root -> A"
         (equal '(:root :a) (eikonal.focus:focus-manager-active-path manager)))
  (check "active id 唯一且是 active path 的终点"
         (let ((active (eikonal.focus:focus-manager-active-id manager))
               (path (eikonal.focus:focus-manager-active-path manager)))
           (and active
                (eq active (car (last path)))
                (= (length path)
                   (length (remove-duplicates path :test #'eq))))))
  (check "registry 三项，无悬空"
         (and (= 3 (eikonal.focus:focus-manager-context-count manager))
              (eikonal.focus:focus-manager-context manager :root)
              (eikonal.focus:focus-manager-context manager :a)
              (eikonal.focus:focus-manager-context manager :b))))

;;; ---------------------------------------------------------------------------
;;; 2. 重复 activate 去重；history 有界；back/forward
;;; ---------------------------------------------------------------------------

(multiple-value-bind (manager)
    (make-fixture :history-limit 4)
  (eikonal.focus:focus-activate manager :a)
  (let ((generation (eikonal.focus:focus-manager-generation manager)))
    (eikonal.focus:focus-activate manager :a)
    (check "重复 activate 同 id 不 bump generation"
           (= generation (eikonal.focus:focus-manager-generation manager)))
    (check "重复 activate 不重复记 history"
           (equal '(:a) (eikonal.focus:focus-manager-history manager))))
  (eikonal.focus:focus-activate manager :b)
  (eikonal.focus:focus-activate manager :a)
  (eikonal.focus:focus-activate manager :b)
  (eikonal.focus:focus-activate manager :a)
  (check "history 有界（limit 4）"
         (<= (length (eikonal.focus:focus-manager-history manager)) 4)
         (format nil "~s" (eikonal.focus:focus-manager-history manager)))
  (let ((history (eikonal.focus:focus-manager-history manager))
        (index (eikonal.focus:focus-manager-history-index manager)))
    (eikonal.focus:focus-back manager)
    (check "back 落到 history 的上一项"
           (eq (nth (1- index) history)
               (eikonal.focus:focus-manager-active-id manager)))
    (eikonal.focus:focus-forward manager)
    (check "forward 落回最后一项"
           (eq (car (last history)) (eikonal.focus:focus-manager-active-id manager)))))

;;; ---------------------------------------------------------------------------
;;; 3. revision 夹取 / 文档变短
;;; ---------------------------------------------------------------------------

(multiple-value-bind (manager cursor-a cursor-b nav-a)
    (make-fixture :count-a 10)
  (declare (ignore cursor-b))
  (eikonal.focus:focus-activate manager :a)
  (jump manager nav-a 9)
  (setf (probe-nav-length nav-a) 3)
  (incf (probe-nav-revision nav-a))
  (eikonal.focus:focus-activate manager :b)
  (eikonal.focus:focus-activate manager :a)
  (check "文档变短后位置夹到 2" (= 2 (cursor-position cursor-a)))
  (check "恢复的 location 用新 revision"
         (= 1 (eikonal.focus:location-revision
               (eikonal.focus:cursor-location cursor-a))))
  (setf (probe-nav-length nav-a) 0)
  (incf (probe-nav-revision nav-a))
  (eikonal.focus:focus-activate manager :b)
  (eikonal.focus:focus-activate manager :a)
  (check "空文档夹到 0" (= 0 (cursor-position cursor-a))))

;;; ---------------------------------------------------------------------------
;;; 4. enter/leave：嵌套、复用、幂等、不留悬空
;;; ---------------------------------------------------------------------------

(multiple-value-bind (manager)
    (make-fixture)
  (eikonal.focus:focus-activate manager :a)
  (let ((question (eikonal.focus:make-focus-context
                   :id :question :kind :modal :owner :question))
        (confirm (eikonal.focus:make-focus-context
                  :id :confirm :kind :modal :owner :confirm)))
    (eikonal.focus:focus-enter manager question)
    (check "enter 后 active 是 modal"
           (eq :question (eikonal.focus:focus-manager-active-id manager)))
    (check "modal-stack 一层" (equal '(:question)
                                     (eikonal.focus:focus-manager-modal-stack manager)))
    (eikonal.focus:focus-enter manager
                              (eikonal.focus:make-focus-context
                               :id :question-2 :kind :modal :owner :question))
    (check "同 kind 同 owner 复用，不重复压栈"
           (and (eq :question (eikonal.focus:focus-manager-active-id manager))
                (null (eikonal.focus:focus-manager-context manager :question-2))))
    (eikonal.focus:focus-enter manager confirm)
    (check "不同 owner 可以嵌套"
           (equal '(:confirm :question)
                  (eikonal.focus:focus-manager-modal-stack manager)))
    (eikonal.focus:focus-leave manager)
    (check "leave 只弹一层" (eq :question
                                (eikonal.focus:focus-manager-active-id manager)))
    (eikonal.focus:focus-leave manager)
    (check "再 leave 回到 pane" (eq :a (eikonal.focus:focus-manager-active-id manager)))
    (let ((generation (eikonal.focus:focus-manager-generation manager)))
      (check "无 modal 时 leave 幂等"
             (and (null (eikonal.focus:focus-leave manager))
                  (= generation (eikonal.focus:focus-manager-generation manager)))))
    (check "结束的 level 从 registry 摘掉"
           (and (null (eikonal.focus:focus-manager-context manager :question))
                (null (eikonal.focus:focus-manager-context manager :confirm)))))
  ;; 直接 activate 到别的 pane：旧 modal 结束。
  (let ((mx (eikonal.focus:make-focus-context :id :mx :kind :modal :owner :mx)))
    (eikonal.focus:focus-enter manager mx)
    (eikonal.focus:focus-activate manager :b)
    (check "切 pane 时旧 modal 不悬空"
           (and (eq :b (eikonal.focus:focus-manager-active-id manager))
                (null (eikonal.focus:focus-manager-context manager :mx))
                (null (eikonal.focus:focus-manager-modal-stack manager))))))

;;; ---------------------------------------------------------------------------
;;; 5. sync-tree：关闭 active / 非 active / 悬空 parent
;;; ---------------------------------------------------------------------------

(multiple-value-bind (manager)
    (make-fixture)
  (eikonal.focus:focus-activate manager :a)
  (eikonal.focus:focus-unregister-context manager :b)
  (eikonal.focus:focus-sync-tree manager)
  (check "关闭非 active pane 不动 active"
         (eq :a (eikonal.focus:focus-manager-active-id manager)))
  (eikonal.focus:focus-unregister-context manager :a)
  (eikonal.focus:focus-sync-tree manager)
  (check "关闭 active pane 落回 parent（root）"
         (eq :root (eikonal.focus:focus-manager-active-id manager)))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context
            :id :orphan :kind :pane :parent-id :missing))
  (eikonal.focus:focus-sync-tree manager)
  (check "悬空 parent 提升为 root"
         (and (null (eikonal.focus:focus-context-parent-id
                     (eikonal.focus:focus-manager-context manager :orphan)))
              (member :orphan (eikonal.focus:focus-manager-root-ids manager))))
  (check "sync-tree 后 active 仍在 registry"
         (eikonal.focus:focus-manager-context
          manager (eikonal.focus:focus-manager-active-id manager))))

;;; ---------------------------------------------------------------------------
;;; 6. 事务回滚 / generation 单调
;;; ---------------------------------------------------------------------------

(multiple-value-bind (manager cursor-a nav-a)
    (make-fixture)
  (eikonal.focus:focus-activate manager :a)
  (let ((generation (eikonal.focus:focus-manager-generation manager))
        (history (eikonal.focus:focus-manager-history manager))
        (position (cursor-position cursor-a)))
    (handler-case
        (eikonal.focus:with-focus-manager-transition (manager :reason :command)
          (jump manager nav-a 5)
          (eikonal.focus:focus-activate manager :b)
          (error "rollback"))
      (error () nil))
    (check "失败事务恢复 active" (eq :a (eikonal.focus:focus-manager-active-id manager)))
    (check "失败事务恢复 generation"
           (= generation (eikonal.focus:focus-manager-generation manager)))
    (check "失败事务恢复 history"
           (equal history (eikonal.focus:focus-manager-history manager)))
    (check "失败事务恢复 live cursor 位置"
           (= position (cursor-position cursor-a))))
  (let ((generations '()))
    (loop repeat 3
          do (eikonal.focus:focus-activate manager :b)
             (push (eikonal.focus:focus-manager-generation manager) generations)
             (eikonal.focus:focus-activate manager :a))
    (check "generation 单调递增"
           (apply #'< (nreverse generations)))))

;;; ---------------------------------------------------------------------------
;;; 7. 固定 seed 随机 fuzz：每一步检查结构不变量
;;; ---------------------------------------------------------------------------

(defun random-elt (sequence state)
  (elt sequence (random (length sequence) state)))

(let ((manager (make-fixture :history-limit 8))
      (state (sb-ext:seed-random-state 20261212))
      (ids '(:a :b))
      (invariant-failures '()))
  (labels ((note (label)
             (push label invariant-failures))
           (assert-invariants ()
             (let* ((active (eikonal.focus:focus-manager-active-id manager))
                    (path (eikonal.focus:focus-manager-active-path manager))
                    (stack (eikonal.focus:focus-manager-modal-stack manager))
                    (history (eikonal.focus:focus-manager-history manager)))
               (unless (eikonal.focus:focus-manager-generation
                        manager)
                 (note :no-generation))
               (unless (null (eikonal.focus:focus-manager-transition-in-flight
                              manager))
                 (note :in-flight-left))
               (unless (<= (length history)
                           (eikonal.focus:focus-manager-history-limit manager))
                 (note :history-over-limit))
               (unless (or (null active)
                           (eikonal.focus:focus-manager-context manager active))
                 (note :active-not-registered))
               (unless (or (null path) (eq active (car (last path))))
                 (note :path-does-not-end-at-active))
               (unless (= (length path) (length (remove-duplicates path :test #'eq)))
                 (note :duplicate-path-id))
               (dolist (id stack)
                 (unless (member id path :test #'eq)
                   (note :stack-item-not-on-path)))
               (let ((modal-ids '()))
                 (maphash (lambda (id context)
                            (declare (ignore id))
                            (when (member (eikonal.focus:focus-context-kind context)
                                          '(:modal :command))
                              (push (eikonal.focus:focus-context-id context)
                                    modal-ids)))
                          (let ((table (make-hash-table :test #'eq)))
                            (dolist (pair (eikonal.focus:focus-manager-contexts manager))
                              (setf (gethash (car pair) table) (cdr pair)))
                            table))
                 (dolist (id modal-ids)
                   (unless (member id path :test #'eq)
                     (note :dangling-modal)))))))
    (loop repeat 300
          do (case (random 7 state)
        (0 (eikonal.focus:focus-activate manager (random-elt ids state)))
        (1 (eikonal.focus:focus-enter
            manager
            (eikonal.focus:make-focus-context
             :id (intern (format nil "M-~d" (random 5 state)) :keyword)
             :kind :modal
             :owner (random-elt '(:q :c :s) state))))
        (2 (eikonal.focus:focus-leave manager))
        (3 (eikonal.focus:focus-back manager))
        (4 (eikonal.focus:focus-forward manager))
        (5 (eikonal.focus:focus-sync-tree manager))
        (6 (when (eikonal.focus:focus-active-context manager)
             (eikonal.focus:focus-jump
              manager
              (eikonal.focus:make-location
               :navigable (eikonal.focus:location-navigable
                           (eikonal.focus:focus-context-location
                            (eikonal.focus:focus-manager-context manager :a)))
               :position (random 10 state) :revision 0)))))
      (assert-invariants))
    (check "fuzz 300 步无结构不变量失败"
           (null invariant-failures)
           (format nil "~s" (subseq invariant-failures 0 (min 5 (length invariant-failures)))))))

;;; ---------------------------------------------------------------------------
;;; 8. 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 焦点管理器探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-MANAGER-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-MANAGER-FAILED~%")
           (uiop:quit 1)))
