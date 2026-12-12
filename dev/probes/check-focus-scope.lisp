;;; check-focus-scope.lisp --- FM2 CE1：位置派生 scope（document / table / formula）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-scope.lisp
;;;
;;; CE1 验收：
;;;   * 普通位置 → document（enter 无 child）；
;;;   * :table 下的位置 → table-navigable（:cell/:row/:column/:table、revision、
;;;     describe、默认落点 = 首格首叶）；
;;;   * navigable-enter 从 document 进入 table scope；
;;;   * clamp/focus-state/restore 只接受 table scope 内的位置；
;;;   * 公式位置在 CE3 之前仍回落 document（本探针显式钉住这个缺口）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t)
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

(defun table-document (&key formula-in-first-cell)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-line-break)
                (eikonal.document:make-block
                 :table
                 (if formula-in-first-cell
                     (list (eikonal.document:make-block
                            :table-row
                            (list (eikonal.document:make-block
                                   :table-cell
                                   (list (eikonal.document:make-text-run "a")
                                         (eikonal.document:make-inline-object
                                          (eikonal.math:make-math-formula
                                           (eikonal.math:seq #\x #\= 1)
                                           :style :inline))
                                         (eikonal.document:make-text-run "b")))))
                                  (make-row "name" "value")
                                  (make-row "alpha" "beta"))
                     (list (make-row "name" "value")
                           (make-row "alpha" "beta"))))
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "after"))))

(defun document-at (document position)
  (eikonal.base:document-navigable-at
   document (eikonal.document:document-position-canonical document position)))

(defun same-position (document a b)
  (and a b (eikonal.document:position= a b)))

;;; 1. 普通位置 → document
(let* ((document (table-document))
       (root (eikonal.document:make-document-position 0 0)))
  (check "普通位置仍是 document"
         (eq (document-at document root) document))
  (check "document-enter 普通位置没有 child"
         (multiple-value-bind (child position)
             (eikonal.focus:navigable-enter document root)
           (declare (ignore position))
           (null child))))

;;; 2. 表格 scope
(let* ((document (table-document))
       (cell-position
         (eikonal.document:make-document-position-path (vector 2 0 0 0) 0))
       (navigable (document-at document cell-position)))
  (check "表格 cell 位置派生 table-navigable"
         (and (not (eq navigable document))
              (typep navigable 'eikonal.base::table-navigable))
         (format nil "navigable=~s" (type-of navigable)))
  (check "表格 scope 的 capabilities 是 (:cell :row :column :table)"
         (equal '(:cell :row :column :table)
                (eikonal.focus:navigable-capabilities navigable))
         (format nil "caps=~s" (eikonal.focus:navigable-capabilities navigable)))
  (check "表格 scope 的 revision = document revision"
         (= (eikonal.document:document-revision document)
            (eikonal.focus:navigable-revision navigable)))
  (check "表格 scope 的 document 是根 document"
         (eq document (eikonal.focus:navigable-document navigable)))
  (check "表格 scope 的默认落点是首格首叶"
         (same-position document
                        (eikonal.focus:navigable-default-position navigable)
                        cell-position)
         (format nil "default=~a"
                 (eikonal.focus:navigable-default-position navigable)))
  (let ((summary (eikonal.focus:navigable-focus-summary navigable cell-position)))
    (declare (ignore summary))
    (check "document 的 focus summary 是 (:kind :document)"
           (equal '(:kind :document)
                  (eikonal.focus:navigable-focus-summary document cell-position))))
  (multiple-value-bind (role description)
      (eikonal.focus:navigable-describe-focus navigable)
    (check "describe 是 table 角色 + table 描述"
           (and (eq role :table)
                (stringp description)
                (search "table" description))
           (format nil "~s ~s" role description)))
  (check "item-at 接受表格内位置"
         (same-position document
                        (eikonal.focus:navigable-item-at navigable cell-position)
                        cell-position))
  (check "item-at 拒绝表格外位置"
         (null (eikonal.focus:navigable-item-at
                navigable (eikonal.document:make-document-position 0 0))))
  (check "clamp 把表格外位置夹回首格"
         (same-position document
                        (eikonal.focus:navigable-clamp-position
                         navigable (eikonal.document:make-document-position 4 0))
                        cell-position))
  (let* ((state (eikonal.focus:navigable-focus-state navigable cell-position))
         (restored (eikonal.focus:navigable-restore-focus-state navigable state)))
    (check "focus-state/restore 往返同一个位置"
           (same-position document restored cell-position)
           (format nil "state=~s restored=~a" state restored)))
  (check "table scope 的 position= 按 document 位置比较"
         (eikonal.focus:position= navigable
                                  cell-position
                                  (eikonal.document:make-document-position-path
                                   (vector 2 0 0 0) 0)))
  ;; enter：document → table，并给默认落点
  (multiple-value-bind (child child-position)
      (eikonal.focus:navigable-enter document cell-position)
    (check "document-enter 表格位置返回 table scope + 默认落点"
           (and (typep child 'eikonal.base::table-navigable)
                (same-position document child-position cell-position))
           (format nil "child=~s pos=~a" (type-of child) child-position))))

;;; 3. 表格里的公式：CE3 之前最内层仍是 table（公式 provider 尚未注册）
(let* ((document (table-document :formula-in-first-cell t))
       (formula (eikonal.document:document-node-at-path
                 document (vector 2 0 0 1)))
       (formula-position
         (eikonal.document:make-document-position-path (vector 2 0 0 1) 0)))
  (check "表格里的公式节点存在" (not (null formula)))
  (let ((navigable (document-at document formula-position)))
    (check "CE3 前：表格里的公式位置仍由 table scope 认领（记偏差）"
           (typep navigable 'eikonal.base::table-navigable)
           (format nil "navigable=~s" (type-of navigable)))))

(format t "~&@@@ FOCUS-SCOPE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-SCOPE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-SCOPE-FAILED~%") (uiop:quit 1)))
