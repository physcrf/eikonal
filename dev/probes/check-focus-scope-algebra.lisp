;;; check-focus-scope-algebra.lisp --- FM4 F4.2: scope algebra (pure layer).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-scope-algebra.lisp
;;;
;;; A -> scope -> B -> same scope -> exit: the scope is suspended, reused and
;;; its state restored; reconcile maps a stale revision; a suspended ephemeral
;;; scope is pruned while its persistent pane survives.

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defclass fake-navigable ()
  ((items :initarg :items :initform (coerce (loop for i below 10 collect i)
                                             'vector)
          :reader fake-items)
   (key :initarg :key :reader fake-key)
   (revision :initarg :revision :initform 0 :accessor fake-revision)))

(defmethod eikonal.focus:navigable-key ((nav fake-navigable))
  (fake-key nav))
(defmethod eikonal.focus:navigable-capabilities ((nav fake-navigable))
  (declare (ignore nav))
  '(:item))
(defmethod eikonal.focus:navigable-revision ((nav fake-navigable))
  (fake-revision nav))
(defmethod eikonal.focus:navigable-document ((nav fake-navigable))
  nav)
(defmethod eikonal.focus:navigable-next ((nav fake-navigable) position (unit (eql :item)))
  (when (< (1+ position) (length (fake-items nav))) (1+ position)))
(defmethod eikonal.focus:navigable-prev ((nav fake-navigable) position (unit (eql :item)))
  (when (plusp position) (1- position)))
(defmethod eikonal.focus:navigable-item-at ((nav fake-navigable) position)
  (when (< -1 position (length (fake-items nav)))
    (aref (fake-items nav) position)))
(defmethod eikonal.focus:navigable-clamp-position ((nav fake-navigable) position)
  (max 0 (min position (1- (length (fake-items nav))))))

(let* ((nav-a (make-instance 'fake-navigable :key '(:fake :a)))
       (nav-b (make-instance 'fake-navigable :key '(:fake :b)))
       (scope-nav (make-instance 'fake-navigable :key '(:fake :scope)))
       (cursor-a (make-instance 'eikonal.focus:text-cursor
                                :id :a
                                :location (eikonal.focus:make-location
                                           :navigable nav-a :position 0 :revision 0)))
       (cursor-b (make-instance 'eikonal.focus:text-cursor
                                :id :b
                                :location (eikonal.focus:make-location
                                           :navigable nav-b :position 0 :revision 0)))
       (manager (eikonal.focus:make-focus-manager
                 :history-limit 8
                 :cursor-resolver (lambda (id)
                                    (case id (:a cursor-a) (:b cursor-b))))))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context :id :root :kind :frame))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context
            :id :a :kind :pane :parent-id :root
            :cursor-id :a :location (eikonal.focus:cursor-location cursor-a)))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context
            :id :b :kind :pane :parent-id :root
            :cursor-id :b :location (eikonal.focus:cursor-location cursor-b)))
  (eikonal.focus:focus-activate manager :a)
  (let* ((key (eikonal.focus:focus-scope-key :a scope-nav))
         (child (eikonal.focus:focus-enter-scope manager :a key scope-nav
                                                 :position 4)))
    (check "enter scope 快照 parent 并移动同一个 cursor"
           (and (eq (eikonal.focus:focus-manager-active-id manager)
                    (eikonal.focus:focus-context-id child))
                (= 4 (eikonal.focus:location-position
                      (eikonal.focus:cursor-location cursor-a)))))
    (eikonal.focus:focus-exit-scope manager (eikonal.focus:focus-context-id child))
    (check "exit scope 恢复 parent 位置"
           (= 0 (eikonal.focus:location-position
                 (eikonal.focus:cursor-location cursor-a))))
    (eikonal.focus:focus-activate manager :b)
    (let ((again (eikonal.focus:focus-enter-scope manager :a key scope-nav)))
      (check "同一 scope key 复用挂起 context"
             (eq (eikonal.focus:focus-context-id child)
                 (eikonal.focus:focus-context-id again)))
      (check "resume 恢复 scope 位置"
             (= 4 (eikonal.focus:location-position
                   (eikonal.focus:cursor-location cursor-a)))))
    (eikonal.focus:focus-exit-scope manager (eikonal.focus:focus-context-id child))
    (setf (fake-revision scope-nav) 2)
    (multiple-value-bind (updated pruned)
        (eikonal.focus:focus-reconcile-scope manager :revision 2)
      (check "reconcile 更新挂起 scope 的 revision"
             (and (plusp updated) (zerop pruned)))
      (check "scope location 带新 revision"
             (= 2 (eikonal.focus:location-revision
                   (eikonal.focus:focus-context-location child)))))
    (eikonal.focus:focus-prune-ephemeral manager)
    (check "剪掉不在 active path 上的 ephemeral scope"
           (null (eikonal.focus:focus-manager-context
                  manager (eikonal.focus:focus-context-id child))))
    (check "pane 仍保留"
           (not (null (eikonal.focus:focus-manager-context manager :a))))))

(format t "~&@@@ FOCUS-SCOPE-ALGEBRA：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
