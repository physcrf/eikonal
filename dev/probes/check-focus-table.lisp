;;; check-focus-table.lisp --- FM2 CE2：表格 scope 的单位移动与退出（纯层）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-table.lisp
;;;
;;; 表格：2×2，路径 #(2)；单元格文字首位置 #(2 row cell 0) 0。
;;; 断言 :cell 行主序、:row/:column/:table、行尾/行首/首格/末格边界，
;;; navigable-focus-move 的 :exit，以及 navigable-exit 的表前/表后位置。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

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
  (eikonal.document:make-document-position-path
   (vector 2 row column 0) 0))

(defun same-position (document a b)
  (and a b (eikonal.document:position= a b)))

(let* ((document (table-document))
       (scope (eikonal.base:document-navigable-at document (cell-position 0 0))))
  (check "表格 scope 就绪"
         (typep scope 'eikonal.base::table-navigable))

  (check "table 的 focus summary 带 row/column/path"
         (let ((summary (eikonal.focus:navigable-focus-summary
                         scope (cell-position 1 0))))
           (and (eq :table (getf summary :kind))
                (= 1 (getf summary :row))
                (= 0 (getf summary :column))
                (equalp (vector 2) (getf summary :path))))
         (format nil "~s"
                 (eikonal.focus:navigable-focus-summary scope (cell-position 1 0))))

  ;; 坐标
  (let ((coordinates
          (multiple-value-list
           (eikonal.buffer:document-table-coordinates
            document (cell-position 1 1)))))
    (check "坐标 = (table-path 1 1)"
           (and (equalp (vector 2) (first coordinates))
                (= 1 (second coordinates))
                (= 1 (third coordinates)))
           (format nil "~s" coordinates)))

  (check "可写表格的 focus-mode 是 :caret"
         (eq :caret (eikonal.focus:navigable-focus-mode scope))
         (format nil "~s" (eikonal.focus:navigable-focus-mode scope)))
  (let ((read-only-document
          (eikonal.base:make-tree-document
           :read-only t
           :nodes (list (eikonal.document:make-text-run "before")
                        (eikonal.document:make-line-break)
                        (eikonal.document:make-block
                         :table (list (make-row "name" "value")
                                      (make-row "alpha" "beta")))))))
    (let ((read-only-scope
            (eikonal.base:document-navigable-at read-only-document (cell-position 0 0))))
      (check "只读表格的 focus-mode 是 :read-only"
             (eq :read-only (eikonal.focus:navigable-focus-mode read-only-scope))
             (format nil "~s" (eikonal.focus:navigable-focus-mode read-only-scope)))))

  ;; :cell 行主序
  (check ":cell forward (0,0) -> (0,1)"
         (same-position document
                        (eikonal.focus:navigable-next scope (cell-position 0 0) :cell)
                        (cell-position 0 1)))
  (check ":cell forward (0,1) -> (1,0)"
         (same-position document
                        (eikonal.focus:navigable-next scope (cell-position 0 1) :cell)
                        (cell-position 1 0)))
  (check ":cell forward (1,0) -> (1,1)"
         (same-position document
                        (eikonal.focus:navigable-next scope (cell-position 1 0) :cell)
                        (cell-position 1 1)))
  (check ":cell forward 末格 -> NIL"
         (null (eikonal.focus:navigable-next scope (cell-position 1 1) :cell)))
  (check ":cell backward (1,1) -> (1,0)"
         (same-position document
                        (eikonal.focus:navigable-prev scope (cell-position 1 1) :cell)
                        (cell-position 1 0)))
  (check ":cell backward 首格 -> NIL"
         (null (eikonal.focus:navigable-prev scope (cell-position 0 0) :cell)))

  ;; :row / :column / :table
  (check ":row 下 (0,1) -> (1,1)"
         (same-position document
                        (eikonal.focus:navigable-next scope (cell-position 0 1) :row)
                        (cell-position 1 1)))
  (check ":row 上 (1,0) -> (0,0)"
         (same-position document
                        (eikonal.focus:navigable-prev scope (cell-position 1 0) :row)
                        (cell-position 0 0)))
  (check ":column 右 (0,0) -> (0,1)"
         (same-position document
                        (eikonal.focus:navigable-next scope (cell-position 0 0) :column)
                        (cell-position 0 1)))
  (check ":column 行尾 -> NIL"
         (null (eikonal.focus:navigable-next scope (cell-position 0 1) :column)))
  (check ":table forward -> 末格"
         (same-position document
                        (eikonal.focus:navigable-next scope (cell-position 0 0) :table)
                        (cell-position 1 1)))
  (check ":table backward -> 首格"
         (same-position document
                        (eikonal.focus:navigable-prev scope (cell-position 1 1) :table)
                        (cell-position 0 0)))

  ;; focus-move：位置 + 边界
  (let ((move (eikonal.focus:navigable-focus-move
               scope (cell-position 0 0) :forward :cell)))
    (check "focus-move :cell forward 落到下一格、无边界"
           (and (same-position document
                               (eikonal.focus:location-position
                                (eikonal.focus:focus-move-location move))
                               (cell-position 0 1))
                (null (eikonal.focus:focus-move-boundary move)))))
  (let ((move (eikonal.focus:navigable-focus-move
               scope (cell-position 1 1) :forward :cell)))
    (check "focus-move 末格 forward 边界 :exit"
           (eq :exit (eikonal.focus:focus-move-boundary move))
           (format nil "boundary=~s" (eikonal.focus:focus-move-boundary move))))
  (let ((move (eikonal.focus:navigable-focus-move
               scope (cell-position 0 0) :backward :cell)))
    (check "focus-move 首格 backward 边界 :exit"
           (eq :exit (eikonal.focus:focus-move-boundary move))))
  (let ((move (eikonal.focus:navigable-focus-move
               scope (cell-position 0 1) :forward :column)))
    (check "focus-move :column 行尾边界 :end（不是 :exit）"
           (eq :end (eikonal.focus:focus-move-boundary move))
           (format nil "boundary=~s" (eikonal.focus:focus-move-boundary move))))

  ;; exit 位置
  (multiple-value-bind (parent exit-position)
      (eikonal.focus:navigable-exit scope (cell-position 1 1))
    (check "末格 exit 返回 document + 表后位置"
           (and (eq parent document) exit-position)
           (format nil "parent=~s pos=~a" (type-of parent) exit-position))
    (check "表后位置不在表格 scope 里"
           (and exit-position
                (null (eikonal.focus:navigable-item-at scope exit-position)))))
  (multiple-value-bind (parent exit-position)
      (eikonal.focus:navigable-exit scope (cell-position 0 0))
    (check "首格 exit 返回 document + 表前位置"
           (and (eq parent document) exit-position)
           (format nil "pos=~a" exit-position))
    (check "表前位置在表格起点之前"
           (and exit-position
                (eikonal.document:position<
                 exit-position
                 (eikonal.document:make-document-position-path (vector 2 0 0 0) 0))))))

(format t "~&@@@ FOCUS-TABLE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-TABLE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-TABLE-FAILED~%") (uiop:quit 1)))
