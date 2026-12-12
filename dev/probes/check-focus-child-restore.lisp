;;; check-focus-child-restore.lisp --- FM2 CE4：子环境 location 的保存/恢复/失效回退。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-child-restore.lisp
;;;
;;; 覆盖：
;;;   * 表格 cell 位置存进 focus manager 的 context，A→B→A 后位置/scope 不变；
;;;   * back/forward 只在 context 之间切，恢复的是保存的 position；
;;;   * 公式 focus-state 快照/恢复（path/offset/anchor）；
;;;   * 公式失效（结构编辑退出）后 restore 返回 NIL，manager 回退到从位置重新
;;;     派生的 scope（document），不把 stale formula scope 留在 location 里。
;;;
;;; 纯层 + headless 公式状态，不打开 frame。

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun make-row (&rest texts)
  (eikonal.document:make-block
   :table-row (mapcar #'make-cell texts)))

(defun table-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-line-break)
                (eikonal.document:make-block
                 :table (list (make-row "name" "value")
                              (make-row "alpha" "beta")))
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "after"))))

(defun cell-position (row column)
  (eikonal.document:make-document-position-path (vector 2 row column 0) 0))

(defun formula-document ()
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1) :style :inline)))
    (values (eikonal.document:make-simple-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defun same-position (a b)
  (and a b (eikonal.document:position= a b)))

;;; ---------------------------------------------------------------------------
;;; 1. 表格 cell 的 A→B→A 恢复
;;; ---------------------------------------------------------------------------

(let* ((document (table-document))
       (first-cell (cell-position 0 0))
       (second-cell (cell-position 1 1))
       (scope (eikonal.base:document-navigable-at document first-cell))
       (cursor-a (make-instance 'eikonal.focus:text-cursor
                                :location (eikonal.focus:make-location
                                           :navigable scope
                                           :position first-cell
                                           :revision (eikonal.focus:navigable-revision scope))))
       (cursor-b (make-instance 'eikonal.focus:text-cursor
                                :location (eikonal.focus:make-location
                                           :navigable document
                                           :position (eikonal.document:make-document-position 0 0)
                                           :revision (eikonal.document:document-revision document))))
       (manager (eikonal.focus:make-focus-manager
                 :cursor-resolver
                 (lambda (id)
                   (ecase id (:a cursor-a) (:b cursor-b))))))
  (eikonal.focus:focus-register-context
   manager
   (eikonal.focus:make-focus-context
    :id :a :kind :pane
    :cursor-id :a
    :location (eikonal.focus:cursor-location cursor-a)
    :focus-state (eikonal.focus:navigable-focus-state scope first-cell)))
  (eikonal.focus:focus-register-context
   manager
   (eikonal.focus:make-focus-context
    :id :b :kind :pane
    :cursor-id :b
    :location (eikonal.focus:cursor-location cursor-b)))
  ;; A → B → A
  (eikonal.focus:focus-activate manager :a)
  (check "A 激活后 cursor 在表格 scope"
         (eq scope (eikonal.focus:location-navigable
                    (eikonal.focus:cursor-location cursor-a))))
  ;; 用户把 A 的 caret 移到另一格
  (setf (eikonal.focus:cursor-location cursor-a)
        (eikonal.focus:make-location
         :navigable scope :position second-cell
         :revision (eikonal.focus:navigable-revision scope)))
  (eikonal.focus:focus-snapshot-active manager)
  (eikonal.focus:focus-activate manager :b)
  (eikonal.focus:focus-activate manager :a)
  (let* ((location (eikonal.focus:cursor-location cursor-a))
         (navigable (eikonal.focus:location-navigable location))
         (position (eikonal.focus:location-position location)))
    (check "A→B→A 后 cursor 回到保存的 cell"
           (same-position position second-cell)
           (format nil "pos=~a" position))
    (check "A→B→A 后 scope 是 table-navigable"
           (let ((derived (eikonal.base:document-navigable-at document position)))
             (and (typep derived 'eikonal.base::table-navigable)
                  (equalp (eikonal.base::table-navigable-path derived)
                          (eikonal.base::table-navigable-path scope))))
           (format nil "navigable=~s" (type-of navigable))))
  ;; back/forward 只切 context，位置仍是保存值
  (eikonal.focus:focus-back manager)
  (check "back 回到 B"
         (eq :b (eikonal.focus:focus-manager-active-id manager)))
  (eikonal.focus:focus-forward manager)
  (check "forward 回到 A 且位置不变"
         (and (eq :a (eikonal.focus:focus-manager-active-id manager))
              (same-position
               (eikonal.focus:location-position
                (eikonal.focus:cursor-location cursor-a))
               second-cell)))
  (check "table focus-state 可恢复到同一位置"
         (same-position
          (eikonal.focus:navigable-restore-focus-state
           scope (eikonal.focus:navigable-focus-state scope second-cell))
          second-cell)))

;;; ---------------------------------------------------------------------------
;;; 2. 公式 focus-state 恢复 / 失效回退
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document formula) (formula-document)
  (let* ((view-state (eikonal.editor.api:make-view-state))
         (state (eikonal.math:ensure-formula-edit-state view-state)))
    (let ((eikonal.math::*formula-edit-document* document))
      (eikonal.math:formula-editor-focus state formula nil)
      (eikonal.math:formula-editor-focus-child state 0))
    (let* ((position (eikonal.editor.api:view-state-caret view-state))
           (scope (eikonal.base:document-navigable-at
                   document position :view-state view-state))
           (snapshot (eikonal.focus:navigable-focus-state scope position)))
      (check "公式 scope/focus-state 就绪"
             (and (typep scope 'eikonal.math::formula-navigable) snapshot))
      ;; 移动到另一格后恢复快照
      (eikonal.math::formula-editor-focus-next state)
      (check "移动后位置变了"
             (not (same-position (eikonal.editor.api:view-state-caret view-state)
                                 position)))
      (let ((restored (eikonal.focus:navigable-restore-focus-state scope snapshot)))
        (check "公式 focus-state 恢复到原 path/offset"
               (same-position restored position)
               (format nil "restored=~a expected=~a" restored position)))
      ;; 失效：退出结构编辑后 restore 返回 NIL
      (eikonal.math:formula-editor-exit state)
      (check "公式退出后 restore 返回 NIL"
             (null (eikonal.focus:navigable-restore-focus-state scope snapshot)))
      ;; manager 的失效回退：重新派生 document scope，而不是留着 stale formula
      (let* ((cursor (make-instance 'eikonal.focus:text-cursor
                                    :location (eikonal.focus:make-location
                                               :navigable scope
                                               :position position
                                               :revision (eikonal.focus:navigable-revision scope))))
             (manager (eikonal.focus:make-focus-manager
                       :cursor-resolver (lambda (id)
                                          (declare (ignore id))
                                          cursor))))
        (eikonal.focus:focus-register-context
         manager
         (eikonal.focus:make-focus-context
          :id :formula :kind :pane
          :cursor-id :formula
          :location (eikonal.focus:cursor-location cursor)
          :focus-state snapshot))
        (eikonal.focus:focus-activate manager :formula)
        (let* ((location (eikonal.focus:cursor-location cursor))
               (navigable (eikonal.focus:location-navigable location)))
          (check "失效公式 restore 后回退到 document scope"
                 (eq navigable document)
                 (format nil "navigable=~s" (type-of navigable)))
          (check "失效回退后位置仍是合法 document 位置"
                 (and (eikonal.focus:location-position location)
                      (ignore-errors
                        (eikonal.document:document-position-valid-p
                         document (eikonal.focus:location-position location))))))))))

(format t "~&@@@ FOCUS-CHILD-RESTORE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-CHILD-RESTORE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-CHILD-RESTORE-FAILED~%") (uiop:quit 1)))
