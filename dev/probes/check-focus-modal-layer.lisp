;;; check-focus-modal-layer.lisp --- FM4 F4.3: modal layer (base-path/anchor).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-modal-layer.lisp
;;;
;;; Pure layer: push snapshots the active path as base-path and sets the modal
;;; parent to the push-time leaf; pop restores the base leaf; nested modals are
;;; LIFO; reanchor changes only the anchor; a modal opened from a scope returns
;;; to that scope, not to the pane root.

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

(defclass modal-scope ()
  ((items :initform (coerce (loop for i below 10 collect i) 'vector)
          :reader modal-scope-items)
   (key :initarg :key :reader modal-scope-key)
   (revision :initform 0 :accessor modal-scope-revision)))

(defmethod eikonal.focus:navigable-key ((nav modal-scope)) (modal-scope-key nav))
(defmethod eikonal.focus:navigable-capabilities ((nav modal-scope))
  (declare (ignore nav)) '(:item))
(defmethod eikonal.focus:navigable-revision ((nav modal-scope))
  (modal-scope-revision nav))
(defmethod eikonal.focus:navigable-clamp-position ((nav modal-scope) position)
  (max 0 (min position (1- (length (modal-scope-items nav))))))

(let* ((cursor (make-instance 'eikonal.focus:text-cursor :id :c))
       (manager (eikonal.focus:make-focus-manager
                 :history-limit 8
                 :cursor-resolver (lambda (id) (and (eq id :c) cursor))))
       (scope-nav (make-instance 'modal-scope :key '(:fake :modal-scope))))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context :id :root :kind :frame))
  (eikonal.focus:focus-register-context
   manager (eikonal.focus:make-focus-context
            :id :a :kind :pane :parent-id :root :cursor-id :c))
  (eikonal.focus:focus-activate manager :a)
  (let* ((m1 (eikonal.focus:make-focus-context :id :m1 :kind :modal :owner :m1))
         (m2 (eikonal.focus:make-focus-context :id :m2 :kind :modal :owner :m2)))
    (eikonal.focus:focus-push-modal manager m1 :anchor '(:at 1 2))
    (check "push modal 设 parent = push 时叶子"
           (eq :a (eikonal.focus:focus-context-parent-id m1)))
    (check "push modal 快照 base-path"
           (equal '(:root :a)
                  (eikonal.focus:focus-path-context-ids
                   (eikonal.focus:focus-context-base-path m1))))
    (check "push modal 设 anchor"
           (equal '(:at 1 2) (eikonal.focus:focus-context-modal-anchor m1)))
    (eikonal.focus:focus-push-modal manager m2 :anchor :two)
    (check "modal 是 LIFO"
           (equal '(:m2 :m1) (eikonal.focus:focus-manager-modal-stack manager)))
    (eikonal.focus:focus-reanchor manager :m2 :two-new)
    (check "reanchor 只改 anchor"
           (eq :two-new (eikonal.focus:focus-context-modal-anchor m2)))
    (eikonal.focus:focus-pop-modal manager)
    (check "pop 只弹最上层"
           (eq :m1 (eikonal.focus:focus-manager-active-id manager)))
    ;; A modal pushed from a scope must return to that scope.
    (eikonal.focus:focus-pop-modal manager)
    (let* ((child (eikonal.focus:focus-enter-scope
                   manager :a
                   (eikonal.focus:focus-scope-key :a scope-nav)
                   scope-nav :position 4))
           (m3 (eikonal.focus:make-focus-context :id :m3 :kind :modal
                                                 :owner :m3)))
      (eikonal.focus:focus-push-modal manager m3 :anchor :scope-anchor)
      (check "scope 里 push modal 的 base-path 含 scope"
             (equal (list :root :a (eikonal.focus:focus-context-id child))
                    (eikonal.focus:focus-path-context-ids
                     (eikonal.focus:focus-context-base-path m3))))
      (eikonal.focus:focus-pop-modal manager)
      (check "modal-from-scope 回到 scope"
             (eq (eikonal.focus:focus-context-id child)
                 (eikonal.focus:focus-manager-active-id manager)))
      (check "回到 scope 后位置仍是 4"
             (= 4 (eikonal.focus:location-position
                   (eikonal.focus:cursor-location cursor)))))))

(format t "~&@@@ FOCUS-MODAL-LAYER：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
