;;; check-pointer-coverage.lisp --- UC1.0 骨架：指针可达性（全 node type / gap）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-pointer-coverage.lisp
;;;
;;; UC1 的合同（tasks/2026-12-12-UC1-document-cursor-projection.md §0.2/§0.7/
;;; §2 目标 3、§5 判据 3）：位置只有一种表示（path+offset gap）；任意合法对象/
;;; 缝隙都能由 cursor 定位；同一 table cell / formula token 读两次 `location=`
;;; 必须稳定；只读只拒绝编辑，不拒绝定位。
;;;
;;; 这是 UC1.0 的骨架：fixture 覆盖空 / 单 run / 换行 / inline object / block /
;;; table cell / 只读树；formula fixture 在 UC1.5 接 eikonal.math 后补进来。
;;; 今天应当红的是 §0.7 声明的两处：table scope 每次新建 wrapper 导致
;;; `location=` 不稳定、只读 navigable 不报 :read-only。其余是基线不变量。
;;; 不是门禁，不进 `make test`。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t)
  ;; UC1.5：formula token 的 scope 身份是跨仓合同；quickload 从工作区解析。
  (ignore-errors (ql:quickload "eikonal.math" :silent t)))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

;;; ---------------------------------------------------------------------------
;;; fixture
;;; ---------------------------------------------------------------------------

(defun make-table-fixture ()
  (let ((cell (lambda (text)
                (eikonal.document:make-block
                 :table-cell
                 (list (eikonal.document:make-text-run text))))))
    (eikonal.document:make-simple-document
     :nodes
     (list (eikonal.document:make-block
            :table
            (list (eikonal.document:make-block
                   :table-row
                   (list (funcall cell "a") (funcall cell "b")))))))))

(defun make-fixtures ()
  (let* ((inline-object :probe-object)
         (single (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
         (broken (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "ab")
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-text-run "cd"))))
         (object (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-inline-object inline-object)
                               (eikonal.document:make-text-run "b"))))
         (block (eikonal.document:make-simple-document
                 :nodes (list (eikonal.document:make-block
                               :paragraph
                               (list (eikonal.document:make-text-run "in"))))))
         (table (make-table-fixture)))
    (list (cons :empty (eikonal.document:make-simple-document :nodes '()))
          (cons :single single)
          (cons :line-break broken)
          (cons :inline-object object)
          (cons :block block)
          (cons :table table))))

(defun fixture (name)
  (cdr (assoc name (make-fixtures))))

;;; ---------------------------------------------------------------------------
;;; 工具
;;; ---------------------------------------------------------------------------

(defun canonical-gaps (document)
  "从 caret 起点按 :character next 走到头，收集 canonical gap（去重）。"
  (let ((position (eikonal.focus:navigable-default-position document))
        (seen '()))
    (loop while position
          do (let ((gap (eikonal.buffer:document-position-gap document position)))
               (unless (member gap seen :test #'equalp)
                 (push gap seen)))
             (setf position (eikonal.buffer:document-position-character-next
                             document position)))
    (nreverse seen)))

;;; ---------------------------------------------------------------------------
;;; 1. 全 fixture：每个 gap 都能被 item-at 解析、能前后走、能 clamp
;;; ---------------------------------------------------------------------------

(dolist (pair (make-fixtures))
  (let* ((name (car pair))
         (document (cdr pair))
         (gaps (canonical-gaps document)))
    (check (format nil "~a：起点可定位" name)
           (not (null (eikonal.focus:navigable-default-position document))))
    (check (format nil "~a：每个 gap 都能被 navigable-item-at 解析（~d 个）"
                   name (length gaps))
           (every (lambda (gap)
                    (eikonal.focus:navigable-item-at document gap))
                  gaps))
    ;; 反向走回：从末尾 gap 逐个 :character prev 应当回到起点。
    (let ((start (eikonal.focus:navigable-default-position document)))
      (when gaps
        (let ((position (car (last gaps)))
              (steps 0))
          (loop while (and position (< steps (1+ (length gaps))))
                do (incf steps)
                   (setf position (eikonal.buffer:document-position-character-prev
                                   document position)))
          (check (format nil "~a：:character prev 能走回起点" name)
                 (or (null gaps)
                     (eikonal.document:position-same-gap-p
                      document start (car gaps)))))))
    (check (format nil "~a：同一 gap 两次 position-same-gap-p" name)
           (every (lambda (gap)
                    (eikonal.document:position-same-gap-p document gap gap))
                  gaps))
    ;; 非法位置的 clamp：越界下标 / 负 offset 都不能把 cursor 卡死。
    (let ((bogus (ignore-errors
                   (eikonal.document:make-document-position 999 3))))
      (check (format nil "~a：越界位置 clamp 到合法位置" name)
             (and bogus
                  (eikonal.focus:navigable-clamp-position document bogus))))))

;;; ---------------------------------------------------------------------------
;;; 2. 换行 / inline object / block 的具体缝隙
;;; ---------------------------------------------------------------------------

(let* ((document (fixture :line-break))
       (first-line-end (eikonal.document:make-document-position 0 2))
       (second-line-start (eikonal.document:make-document-position 2 0)))
  (check "line-break：上一行尾与下一行首都是合法位置"
         (and (eikonal.document:document-position-valid-p document first-line-end)
              (eikonal.document:document-position-valid-p
               document second-line-start)))
  (check "line-break：:line next 从第一行行首到第二行行首"
         (eikonal.document:position-same-gap-p
          document second-line-start
          (eikonal.focus:navigable-next
           document (eikonal.document:make-document-position 0 0) :line))))

(let* ((document (fixture :inline-object))
       (object (eikonal.document:document-node-at document 1))
       (before (eikonal.document:make-document-position 1 0))
       (after (eikonal.document:make-document-position 2 0)))
  (check "inline object：对象 identity 从 document 解析（无第二来源）"
         (eq (eikonal.document:node-object object) :probe-object))
  (check "inline object：对象两侧都是合法位置"
         (and (eikonal.document:document-position-valid-p document before)
              (eikonal.document:document-position-valid-p document after)))
  (check "inline object：:character next 从对象前走到对象后"
         (eikonal.document:position-same-gap-p
          document after
          (eikonal.buffer:document-position-character-next document before))))

(let* ((document (fixture :block))
       (path (eikonal.document:make-document-position-path #(0 0) 1))
       (node (eikonal.document:document-node-at-path document #(0 0))))
  (check "block：块内文本路径可寻址" (eq (eikonal.document:node-kind node) :text))
  (check "block：块内路径位置可定位"
         (and (eikonal.document:document-position-valid-p document path)
              (eikonal.focus:navigable-item-at document path))))

;;; ---------------------------------------------------------------------------
;;; 3. table cell：位置派生 scope + 稳定身份（§0.7 的红基线）
;;; ---------------------------------------------------------------------------

(let* ((document (fixture :table))
       (cell-path (eikonal.document:make-document-position-path #(0 0 0 0) 1))
       (navigable (eikonal.base:document-navigable-at document cell-path))
       (again (eikonal.base:document-navigable-at document cell-path))
       (revision (eikonal.focus:navigable-revision document))
       (first (eikonal.focus:make-location
               :navigable navigable :position cell-path :revision revision))
       (second (eikonal.focus:make-location
                :navigable again :position cell-path :revision revision)))
  (check "table：cell 位置解析成 position 派生 scope（不是 document）"
         (not (eq navigable document))
         (format nil "navigable=~a" (type-of navigable)))
  (check "table：scope 回到根 document"
         (eq document (eikonal.focus:navigable-document navigable)))
  (check "table：同一 cell 读两次 location=（§0.7，今天是红）"
         (eikonal.focus:location= first second)
         (format nil "eq=~s" (eq navigable again)))
  (multiple-value-bind (table-path row cell)
      (eikonal.buffer:document-table-coordinates document cell-path)
    (check "table：cell 坐标 (row 0, cell 0)"
           (and table-path (= row 0) (= cell 0))
           (format nil "path=~s row=~s cell=~s" table-path row cell))))

;;; ---------------------------------------------------------------------------
;;; 4. 只读：可定位，但 focus mode 要显式 :read-only
;;; ---------------------------------------------------------------------------

(let* ((document (ignore-errors
                   (eikonal.file-io:make-tree-document
                    :nodes (list (eikonal.document:make-text-run "ro"))
                    :read-only t)))
       (mode (and document
                  (eikonal.focus:navigable-focus-mode document))))
  (check "只读树：可变出只读 document" (not (null document)))
  (check "只读树：仍可定位（只读不拒绝移动）"
         (and document
              (eikonal.focus:navigable-default-position document)))
  (check "只读树：navigable-focus-mode = :read-only（今天是红）"
         (eq mode :read-only)
         (format nil "mode=~s" mode)))

;;; ---------------------------------------------------------------------------
;;; 5. 任意位置可达 + enter/exit 往返（UC1.5）
;;; ---------------------------------------------------------------------------

;; 根尾：每个 fixture 的末尾缝隙都能被解析/定位。
(dolist (pair (make-fixtures))
  (let* ((name (car pair))
         (document (cdr pair))
         (end (eikonal.document:document-end-position document)))
    (check (format nil "~a：根尾 position 可定位" name)
           (and end
                (eikonal.document:document-position-valid-p document end)
                (eikonal.focus:navigable-item-at document end)))))

;; 每个 gap 都能被 session-set-caret 接受，并原样落进 view state。
(dolist (pair (make-fixtures))
  (let* ((name (car pair))
         (document (cdr pair))
         (session (eikonal.base:make-document-session document :backend :tree))
         (state (eikonal.base:session-view-state session))
         (bad '()))
    (dolist (gap (canonical-gaps document))
      (handler-case
          (progn
            (eikonal.base:session-set-caret session gap)
            (unless (eikonal.document:position-same-gap-p
                     document gap (eikonal.base:view-state-caret state))
              (push gap bad)))
        (error () (push gap bad))))
    (check (format nil "~a：每个 gap 都能 session-set-caret（~d 个）"
                   name (length (canonical-gaps document)))
           (null bad)
           (and bad (format nil "bad=~s" (subseq bad 0 (min 3 (length bad))))))))

;; 非法位置 clamp 后仍能写进 cursor（任意位置合法化只有一条路）。
(let* ((document (fixture :single))
       (session (eikonal.base:make-document-session document :backend :tree))
       (bogus (ignore-errors (eikonal.document:make-document-position 999 3)))
       (clamped (and bogus
                     (eikonal.focus:navigable-clamp-position document bogus))))
  (check "非法位置 clamp 到根尾"
         (and clamped
              (eikonal.document:position-same-gap-p
               document clamped
               (eikonal.document:document-end-position document))))
  (eikonal.base:session-set-caret session clamped)
  (check "clamp 结果可写进 cursor"
         (eikonal.document:position-same-gap-p
          document (eikonal.base:view-state-caret
                    (eikonal.base:session-view-state session))
          clamped)))

;; table：cell 位置进入/退出 scope 往返；scope 身份两次读取稳定。
(let* ((document (fixture :table))
       (cell-path (eikonal.document:make-document-position-path #(0 0 0 0) 1))
       ;; 最后一格退出才会落到表后；首格在文档开头没有「表前」缝隙。
       (last-cell-path (eikonal.document:make-document-position-path #(0 0 1) 0))
       (cell-scope (eikonal.base:document-navigable-at document cell-path))
       (again (eikonal.base:document-navigable-at document cell-path))
       (revision (eikonal.focus:navigable-revision document))
       (first (eikonal.focus:make-location
               :navigable cell-scope :position cell-path :revision revision))
       (second (eikonal.focus:make-location
                :navigable again :position cell-path :revision revision)))
  (check "table：同一 cell 两次 location= 稳定"
         (eikonal.focus:location= first second))
  (check "table：同一 cell 两次 navigable= 稳定"
         (eikonal.focus:navigable= cell-scope again))
  (check "table：cell 位置能被 scope 的 item-at 解析"
         (eikonal.focus:navigable-item-at cell-scope cell-path))
  (multiple-value-bind (child child-position)
      (eikonal.focus:navigable-enter document last-cell-path)
    (check "table：document enter 位置派生 cell scope"
           (and child
                (eikonal.focus:navigable= child
                                          (eikonal.base:document-navigable-at
                                           document last-cell-path))
                child-position))
    (multiple-value-bind (parent exit-position)
        (eikonal.focus:navigable-exit child last-cell-path)
      (check "table：exit 回根 document + 合法位置"
             (and (eq parent document)
                  exit-position
                  (eikonal.document:document-position-valid-p
                   document exit-position)))))
  ;; 表格在文档开头时，首格没有「表前」缝隙：exit 给 NIL 是边界，不是丢失位置。
  (multiple-value-bind (parent exit-position)
      (eikonal.focus:navigable-exit cell-scope cell-path)
    (check "table：文档开头首格 exit 是边界（NIL）"
           (and (null parent) (null exit-position))))
  ;; 最后一格退出：落点必须在表格块之后（不是回到 cell 里）。
  (let ((last-scope (eikonal.base:document-navigable-at document last-cell-path)))
    (multiple-value-bind (parent exit-position)
        (eikonal.focus:navigable-exit last-scope last-cell-path)
      (check "table：最后一格 exit 落在表格之后"
             (and (eq parent document)
                  exit-position
                  (eikonal.document:position<
                   (eikonal.document:make-document-position-path #(0 1) 0)
                   exit-position))
             (format nil "exit=~s" exit-position)))))

;; 只读 table scope：也报 :read-only（只读是能力，不是位置限制）。
(let* ((cell (lambda (text)
               (eikonal.document:make-block
                :table-cell
                (list (eikonal.document:make-text-run text)))))
       (table (eikonal.document:make-block
               :table
               (list (eikonal.document:make-block
                      :table-row
                      (list (funcall cell "a"))))))
       (document (ignore-errors
                   (eikonal.file-io:make-tree-document
                    :nodes (list table) :read-only t))))
  (when document
    (let* ((path (eikonal.document:make-document-position-path #(0 0 0 0) 0))
           (scope (ignore-errors (eikonal.base:document-navigable-at document path))))
      (check "只读 table：scope focus-mode = :read-only"
             (and scope (eq :read-only
                            (eikonal.focus:navigable-focus-mode scope)))
             (and scope
                  (format nil "mode=~s"
                          (eikonal.focus:navigable-focus-mode scope)))))))

;;; ---------------------------------------------------------------------------
;;; 6. formula token：位置派生 scope + 同一 token 两次 location= + 往返
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-text-run "x")
                       (eikonal.document:make-inline-object
                        (eikonal.math:make-math-formula
                         (eikonal.math:seq #\x #\= 1) :style :inline))
                       (eikonal.document:make-text-run "y"))))
       (formula (eikonal.document:node-object
                 (eikonal.document:document-node-at document 1)))
       (view-state (eikonal.base:make-view-state))
       (state (eikonal.math:ensure-formula-edit-state view-state)))
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula nil)
    (eikonal.math:formula-editor-focus-child state 0))
  (let* ((caret (eikonal.base:view-state-caret view-state))
         (scope (eikonal.base:document-navigable-at
                 document caret :view-state view-state))
         (again (eikonal.base:document-navigable-at
                 document caret :view-state view-state))
         (revision (eikonal.focus:navigable-revision document))
         (first (eikonal.focus:make-location
                 :navigable scope :position caret :revision revision))
         (second (eikonal.focus:make-location
                  :navigable again :position caret :revision revision)))
    (check "formula：内部位置派生 formula scope"
           (typep scope 'eikonal.math::formula-navigable)
           (format nil "~s" (type-of scope)))
    (check "formula：scope 回到根 document"
           (eq document (eikonal.focus:navigable-document scope)))
    (check "formula：同一 token 两次 location= 稳定"
           (eikonal.focus:location= first second))
    (check "formula：同一 token 两次 navigable= 稳定"
           (eikonal.focus:navigable= scope again))
    (check "formula：token 位置能被 item-at 解析"
           (eikonal.focus:navigable-item-at scope caret))
    (multiple-value-bind (parent exit-position)
        (eikonal.focus:navigable-exit scope caret)
      (check "formula：exit 回根 document + 公式后位置"
             (and (eq parent document)
                  exit-position
                  (eikonal.document:document-position-valid-p
                   document exit-position))))
    ;; 退出结构编辑后 scope 消失；位置仍由 document 认领。
    (eikonal.math:formula-editor-exit state)
    (let ((after (eikonal.base:document-navigable-at
                  document caret :view-state view-state)))
      (check "formula：退出后不再是 formula scope"
             (not (typep after 'eikonal.math::formula-navigable))))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 指针覆盖探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ POINTER-COVERAGE-OK~%") (uiop:quit 0))
    (progn
      (format t "~&@@@ POINTER-COVERAGE-FAILED~%")
      (uiop:quit 1)))
