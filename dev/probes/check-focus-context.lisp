;;; check-focus-context.lisp --- FM4 F4.1: context tree / active path / state.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-context.lisp
;;;
;;; Pure layer (no CLIM).  F4.0 baseline: the manager already had a context
;;; registry (FM2), but the F4.1 shape was missing: no focus-state/focus-path
;;; values, no context key/modal-anchor/base-path/lifetime, no path snapshot,
;;; no key index, binding had no context-id.  This probe is the red/green line
;;; for that slice.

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

(defun focus-symbol (name)
  (nth-value 0 (find-symbol name "EIKONAL.FOCUS")))

(defun focus-fn (name)
  (let ((symbol (focus-symbol name)))
    (and symbol (fboundp symbol) symbol)))

;;; --- API surface (the red baseline checks these first) --------------------
(dolist (name '("FOCUS-STATE" "MAKE-FOCUS-STATE" "FOCUS-STATE-CURSOR-ID"
                "FOCUS-STATE-LOCATION" "FOCUS-PATH" "MAKE-FOCUS-PATH"
                "FOCUS-PATH=" "FOCUS-MANAGER-PATH"
                "FOCUS-CONTEXT-KEY" "FOCUS-CONTEXT-MODAL-ANCHOR"
                "FOCUS-CONTEXT-BASE-PATH" "FOCUS-CONTEXT-LIFETIME"
                "FOCUS-CONTEXT-OWNER" "BINDING-CONTEXT-ID"
                "FOCUS-FIND-CONTEXT-BY-KEY" "FOCUS-PRUNE-EPHEMERAL"))
  (check (format nil "外部符号 ~a" name)
         (eq :external (nth-value 1 (find-symbol name "EIKONAL.FOCUS")))))

(let ((make-focus-manager (focus-fn "MAKE-FOCUS-MANAGER"))
      (make-context (focus-fn "MAKE-FOCUS-CONTEXT"))
      (register (focus-fn "FOCUS-REGISTER-CONTEXT"))
      (activate (focus-fn "FOCUS-ACTIVATE"))
      (manager-path (focus-fn "FOCUS-MANAGER-PATH"))
      (path= (focus-fn "FOCUS-PATH="))
      (context-key (focus-fn "FOCUS-CONTEXT-KEY"))
      (prune (focus-fn "FOCUS-PRUNE-EPHEMERAL"))
      (find-by-key (focus-fn "FOCUS-FIND-CONTEXT-BY-KEY")))
  (when (and make-focus-manager make-context register activate manager-path
             path= context-key prune find-by-key)
    (let* ((manager (funcall make-focus-manager :history-limit 8))
           (root (funcall make-context :id :root :kind :frame :lifetime :persistent))
           (a (funcall make-context :id :a :kind :pane :parent-id :root
                       :key '(:pane :a) :lifetime :persistent))
           (b (funcall make-context :id :b :kind :scope :parent-id :a
                       :key '(:scope :doc) :lifetime :ephemeral)))
      (funcall register manager root)
      (funcall register manager a)
      (funcall register manager b)
      (funcall activate manager :b)
      (let* ((path (funcall manager-path manager))
             (ids (funcall (focus-fn "FOCUS-PATH-CONTEXT-IDS") path)))
        (check "active path 是 root -> leaf"
               (equal ids '(:root :a :b)) (format nil "ids=~s" ids))
        (check "path 的 active-id 是 :b"
               (eq (funcall (focus-fn "FOCUS-PATH-ACTIVE-ID") path) :b))
        (check "path 保存每层 focus-state"
               (= 3 (length (funcall (focus-fn "FOCUS-PATH-STATES") path))))
        (check "path 快照与 path= 可比较"
               (funcall path= path (funcall manager-path manager))))
      (check "context key 可读"
             (equal (funcall context-key b) '(:scope :doc)))
      (check "按 key 找 context"
             (eq (funcall find-by-key manager '(:scope :doc)) b))
      (check "重复 key 报错"
             (handler-case
                 (progn
                   (funcall register manager
                            (funcall make-context :id :c :kind :scope
                                     :parent-id :a :key '(:scope :doc)))
                   nil)
               (error () t)))
      ;; suspended ephemeral scope is pruned; active/persistent node is kept.
      (funcall activate manager :a)
      (funcall prune manager)
      (check "剪掉不在 active path 上的 ephemeral scope"
             (null (funcall find-by-key manager '(:scope :doc))))
      (check "persistent context 保留"
             (not (null (funcall (focus-fn "FOCUS-MANAGER-CONTEXT") manager :a))))
      ;; binding leaf carries context-id, not an owner.
      (let ((binding (make-instance (find-class (focus-symbol "BINDING"))
                                    :kind :editor
                                    :cursor (make-instance (find-class (focus-symbol "TEXT-CURSOR"))
                                                            :id :c)
                                    :context-id :b :generation 1)))
        (check "binding 带 context-id"
               (eq (funcall (focus-fn "BINDING-CONTEXT-ID") binding) :b))))))

(format t "~&@@@ FOCUS-CONTEXT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
