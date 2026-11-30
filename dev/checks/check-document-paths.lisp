;;; 审计：UD1 Stage 1 的路径位置（`document-position` = 路径 + 偏移）。
;;;
;;; 回答：
;;;   1. 旧扁平构造（`MAKE-DOCUMENT-POSITION`）与路径构造一一对应；
;;;   2. `POSITION<` 是路径字典序、祖先在子孙之前，并且是全序；
;;;   3. `DOCUMENT-NODE-AT-PATH` / `DOCUMENT-POSITION-FROM-PATH` 走得进块；
;;;   4. 插入/删除映射：扁平位置与旧语义逐项一致；嵌套位置按层调整、
;;;      祖先被删时折叠；
;;;   5. 属性测试：随机位置 + 随机编辑，映射保持单调（p<=q ⇒ map(p)<=map(q)），
;;;      且路径段不会变负。
;;;
;;;   sbcl --non-interactive --load check-document-paths.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.document" :silent t))

;;; ---------------------------------------------------------------------------
;;; 构造合成树：table → row → cell → text-run
;;; ---------------------------------------------------------------------------

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell
   (list (eikonal.document:make-text-run text))))

(defun make-row (&rest texts)
  (eikonal.document:make-block :table-row (mapcar #'make-cell texts)))

(defun make-table (&rest rows)
  (eikonal.document:make-block :table (apply #'list rows)))

(defun make-tree-document ()
  "顶层 4 个节点：text / table(2x2) / text / line-break。"
  (let* ((table (make-table (make-row "a" "bb") (make-row "ccc" "d")))
         (nodes (vector (eikonal.document:make-text-run "head")
                        table
                        (eikonal.document:make-text-run "tail")
                        (eikonal.document:make-line-break))))
    (make-instance 'eikonal.document:simple-document :nodes nodes)))

(defun path-of (&rest indices)
  (coerce indices 'simple-vector))

;;; ---------------------------------------------------------------------------
;;; 1. 构造器
;;; ---------------------------------------------------------------------------

(let ((flat (eikonal.document:make-document-position 3 2))
      (source (vector 3)))
  (check "扁平构造的路径是 #(index)"
         (equalp (eikonal.document:document-position-path flat) (vector 3)))
  (check "扁平构造的偏移"
         (= 2 (eikonal.document:document-position-offset flat)))
  (check "PATH 构造与扁平构造等价"
         (eikonal.document:position=
          (eikonal.document:make-document-position-path source 2) flat))
  (let ((position (eikonal.document:make-document-position-path source 0)))
    (setf (aref source 0) 99)
    (check "PATH 构造拷贝调用方的向量"
           (equalp (eikonal.document:document-position-path position) (vector 3)))))
(check "空路径报错"
       (handler-case
           (progn (eikonal.document:make-document-position-path (vector) 0) nil)
         (error () t)))

;;; ---------------------------------------------------------------------------
;;; 2. 排序：路径字典序 + 全序
;;; ---------------------------------------------------------------------------

(let ((p0 (eikonal.document:make-document-position-path (path-of 0) 5))
      (p1 (eikonal.document:make-document-position-path (path-of 1) 0))
      (a (eikonal.document:make-document-position-path (path-of 1 0) 0))
      (b (eikonal.document:make-document-position-path (path-of 1 0 1) 0))
      (c (eikonal.document:make-document-position-path (path-of 1 1) 0)))
  (check "兄弟按顺序" (eikonal.document:position< p0 p1))
  (check "祖先在子孙之前" (eikonal.document:position< p1 a))
  (check "深层祖先也在前" (eikonal.document:position< a b))
  (check "同层路径按分量比" (eikonal.document:position< b c))
  (check "同一路径比偏移"
         (eikonal.document:position<
          (eikonal.document:make-document-position-path (path-of 1 0) 0)
          (eikonal.document:make-document-position-path (path-of 1 0) 1)))
  (check "相同位置既不小也不大于"
         (not (or (eikonal.document:position< a a)
                  (eikonal.document:position< a a)))))

;; 全序：任意两点恰好一个成立（小于 / 大于 / 相等）。
(let ((positions (list (eikonal.document:make-document-position-path (path-of 0) 0)
                       (eikonal.document:make-document-position-path (path-of 0) 1)
                       (eikonal.document:make-document-position-path (path-of 1) 0)
                       (eikonal.document:make-document-position-path (path-of 1 0) 0)
                       (eikonal.document:make-document-position-path (path-of 1 0 0) 0)
                       (eikonal.document:make-document-position-path (path-of 1 0 0) 3)
                       (eikonal.document:make-document-position-path (path-of 1 1) 0))))
  (loop for first in positions
        always
        (loop for second in positions
              always (= 1 (count t (list (eikonal.document:position= first second)
                                         (eikonal.document:position< first second)
                                         (eikonal.document:position< second first)))))))

;;; ---------------------------------------------------------------------------
;;; 3. 路径 → 节点 / 位置
;;; ---------------------------------------------------------------------------

(let* ((document (make-tree-document))
       (leaf (eikonal.document:document-node-at-path
              document (path-of 1 0 1 0))))
  (check "NODE-AT-PATH 走到 cell 里的 text-run"
         (and leaf
              (eq :text (eikonal.document:node-kind leaf))
              (equal "bb" (eikonal.document:node-text leaf))))
  (check "NODE-AT-PATH 顶层与 DOCUMENT-NODE-AT 一致"
         (eq (eikonal.document:document-node-at-path document (path-of 2))
             (eikonal.document:document-node-at document 2)))
  (check "NODE-AT-PATH 越界给 NIL"
         (null (eikonal.document:document-node-at-path document (path-of 9))))
  (check "NODE-AT-PATH 穿过叶子给 NIL"
         (null (eikonal.document:document-node-at-path document (path-of 0 0))))
  (check "POSITION-FROM-PATH 给路径位置"
         (let ((position (eikonal.document:document-position-from-path
                          document (path-of 1 0 1 0) 1)))
           (and (= 4 (eikonal.document:document-position-depth position))
                (eikonal.document:position=
                 position
                 (eikonal.document:make-document-position-path
                  (path-of 1 0 1 0) 1)))))
  (check "POSITION-FROM-PATH 偏移越界报错"
         (handler-case
             (progn (eikonal.document:document-position-from-path
                     document (path-of 1 0 1 0) 99)
                    nil)
           (error () t)))
  (check "POSITION-FROM-PATH 块节点只收偏移 0"
         (handler-case
             (progn (eikonal.document:document-position-from-path
                     document (path-of 1) 1)
                    nil)
           (error () t))))

;;; ---------------------------------------------------------------------------
;;; 4. 映射：扁平兼容 + 嵌套按层
;;; ---------------------------------------------------------------------------

(defun map-insert (position index count &key (advance t))
  (eikonal.document:map-position-after-insertion
   position (eikonal.document:make-document-position index) count
   :advance advance))

(defun map-delete (position start end)
  (eikonal.document:map-position-after-deletion
   position (eikonal.document:make-document-range
             (eikonal.document:make-document-position start)
             (eikonal.document:make-document-position end))))

(let ((before (eikonal.document:make-document-position 1 0))
      (at (eikonal.document:make-document-position 2 0))
      (at-advance (eikonal.document:make-document-position 2 0))
      (after (eikonal.document:make-document-position 3 0)))
  (check "扁平：插入点之前不动"
         (eikonal.document:position= before (map-insert before 2 2)))
  (check "扁平：插入点（不 advance）不动"
         (eikonal.document:position= at (map-insert at 2 2 :advance nil)))
  (check "扁平：插入点（advance）后移"
         (eikonal.document:position=
          (eikonal.document:make-document-position 4 0)
          (map-insert at-advance 2 2)))
  (check "扁平：插入点之后后移"
         (eikonal.document:position=
          (eikonal.document:make-document-position 5 0)
          (map-insert after 3 2))))

(let* ((insert (eikonal.document:make-document-position-path (path-of 1 0 1)))
       (same (eikonal.document:make-document-position-path (path-of 1 0 1) 0))
       (inside (eikonal.document:make-document-position-path (path-of 1 0 1 0) 2))
       (next (eikonal.document:make-document-position-path (path-of 1 0 2) 0))
       (other-row (eikonal.document:make-document-position-path (path-of 1 1 0) 0))
       (ancestor (eikonal.document:make-document-position-path (path-of 1) 0)))
  (check "嵌套：插入点在节点内、偏移 0、不 advance 不动"
         (eikonal.document:position=
          same (eikonal.document:map-position-after-insertion same insert 2 :advance nil)))
  (check "嵌套：插入点节点整体后移"
         (eikonal.document:position=
          (eikonal.document:make-document-position-path (path-of 1 0 3) 0)
          (eikonal.document:map-position-after-insertion same insert 2)))
  (check "嵌套：节点内部一起后移"
         (eikonal.document:position=
          (eikonal.document:make-document-position-path (path-of 1 0 3 0) 2)
          (eikonal.document:map-position-after-insertion inside insert 2)))
  (check "嵌套：后面的兄弟后移"
         (eikonal.document:position=
          (eikonal.document:make-document-position-path (path-of 1 0 4) 0)
          (eikonal.document:map-position-after-insertion next insert 2)))
  (check "嵌套：别的一行不动"
         (eikonal.document:position=
          other-row
          (eikonal.document:map-position-after-insertion other-row insert 2)))
  (check "嵌套：祖先不动"
         (eikonal.document:position=
          ancestor
          (eikonal.document:map-position-after-insertion ancestor insert 2))))

(let* ((deleted (eikonal.document:make-document-range
                 (eikonal.document:make-document-position-path (path-of 1 0 1))
                 (eikonal.document:make-document-position-path (path-of 1 0 3))))
       (inside (eikonal.document:make-document-position-path (path-of 1 0 2 0) 5))
       (after (eikonal.document:make-document-position-path (path-of 1 0 4) 0))
       (before (eikonal.document:make-document-position-path (path-of 1 0 0) 3))
       (elsewhere (eikonal.document:make-document-position-path (path-of 2) 1))
       (ancestor (eikonal.document:make-document-position-path (path-of 1) 0)))
  (check "嵌套删除：被删子树折叠到删除起点"
         (eikonal.document:position=
          (eikonal.document:make-document-position-path (path-of 1 0 1) 0)
          (eikonal.document:map-position-after-deletion inside deleted)))
  (check "嵌套删除：终点之后的兄弟前移"
         (eikonal.document:position=
          (eikonal.document:make-document-position-path (path-of 1 0 2) 0)
          (eikonal.document:map-position-after-deletion after deleted)))
  (check "嵌套删除：起点之前的兄弟不动"
         (eikonal.document:position=
          before (eikonal.document:map-position-after-deletion before deleted)))
  (check "嵌套删除：别的子树不动"
         (eikonal.document:position=
          elsewhere (eikonal.document:map-position-after-deletion elsewhere deleted)))
  (check "嵌套删除：祖先不动"
         (eikonal.document:position=
          ancestor (eikonal.document:map-position-after-deletion ancestor deleted))))

;;; ---------------------------------------------------------------------------
;;; 5. 嵌套路径上的注解与选区映射（UD1 1.4 / 1.6 的映射层）
;;; ---------------------------------------------------------------------------

(defun nested-position (document &rest path-and-offset)
  (destructuring-bind (offset &rest path) path-and-offset
    (eikonal.document:document-position-from-path
     document (coerce path 'simple-vector) offset)))

(let* ((document (make-tree-document))
       (cell0 (path-of 1 0 0 0))
       (cell1 (path-of 1 0 1 0))
       (annotation (eikonal.document:make-annotation
                    (nested-position document 0 1 0 0 0)
                    (nested-position document 2 1 0 1 0)
                    '(:text-style :bold))))
  (check "注解跨越行里的两个单元格"
         (eikonal.document:annotation-covers-p
          annotation (nested-position document 1 1 0 1 0)))
  ;; 删掉第二行（row 1）：注解在第一行，两端都不该动。
  (let* ((deleted (eikonal.document:make-document-range
                   (nested-position document 0 1 1)
                   (nested-position document 0 1 2)))
         (mapped (eikonal.document:map-annotation-after-deletion annotation deleted)))
    (check "删除别的行后注解仍在" (not (null mapped)))
    (check "删除别的行后注解两端不变"
           (and mapped
                (eikonal.document:position=
                 (eikonal.document:annotation-start mapped)
                 (eikonal.document:annotation-start annotation))
                (eikonal.document:position=
                 (eikonal.document:annotation-end mapped)
                 (eikonal.document:annotation-end annotation)))))
  ;; 删掉第一个单元格：起点折叠到删除点，终点前移一格；剩下的部分仍覆盖第二个单元格。
  (let* ((deleted (eikonal.document:make-document-range
                   (nested-position document 0 1 0 0)
                   (nested-position document 0 1 0 1)))
         (mapped (eikonal.document:map-annotation-after-deletion annotation deleted)))
    (check "删除被覆盖的第一个单元格后注解还在" (not (null mapped)))
    (check "删除第一个单元格后注解仍覆盖第二个单元格"
           (and mapped
                (eikonal.document:annotation-covers-p
                 mapped (nested-position document 1 1 0 0 0))))
    (check "删除第一个单元格后终点前移一格"
           (and mapped
                (equalp (eikonal.document:document-position-path
                         (eikonal.document:annotation-end mapped))
                        (path-of 1 0 0 0))))))

;; 选区（range）用同一套映射：删除前面一个单元格，选区整体前移。
(let* ((document (make-tree-document))
       (selection (eikonal.document:make-document-range
                   (nested-position document 0 1 0 1 0)
                   (nested-position document 2 1 0 1 0)))
       (deleted (eikonal.document:make-document-range
                 (nested-position document 0 1 0 0)
                 (nested-position document 0 1 0 1)))
       (mapped (eikonal.document:map-range-after-deletion selection deleted)))
  (check "删除前面的单元格后选区前移"
         (equalp (eikonal.document:document-position-path
                  (eikonal.document:document-range-start mapped))
                 (path-of 1 0 0 0)))
  (check "删除前面的单元格后选区终点也前移"
         (equalp (eikonal.document:document-position-path
                  (eikonal.document:document-range-end mapped))
                 (path-of 1 0 0 0))))

;; 插入：在选区内插入不改变选区的路径深度（选区在单元格里）。
(let* ((document (make-tree-document))
       (selection (eikonal.document:make-document-range
                   (nested-position document 0 1 0 1 0)
                   (nested-position document 2 1 0 1 0)))
       (insert (nested-position document 0 1 1 0 0))
       (mapped (eikonal.document:map-range-after-insertion selection insert 1)))
  (check "在别的子树插入不改选区"
         (and (eikonal.document:position=
               (eikonal.document:document-range-start mapped)
               (eikonal.document:document-range-start selection))
              (eikonal.document:position=
               (eikonal.document:document-range-end mapped)
               (eikonal.document:document-range-end selection)))))

;;; ---------------------------------------------------------------------------
;;; 6. 属性测试：随机位置 + 随机编辑
;;; ---------------------------------------------------------------------------

(defun random-position ()
  "在同一棵合成树里随机取一个路径位置（深度 1..4）。"
  (let* ((depth (1+ (random 4)))
         (path (make-array depth)))
    (setf (aref path 0) (random 4))
    (loop for i from 1 below depth
          do (setf (aref path i) (random 3)))
    (eikonal.document:make-document-position-path path (random 4))))

(defun path-non-negative-p (position)
  (every (lambda (index) (not (minusp index)))
         (eikonal.document:document-position-path position)))

(let ((failures 0)
      (sequences 0)
      (start (get-internal-real-time)))
  (dotimes (round 1000)
    (incf sequences)
    (let* ((first (random-position))
           (second (random-position))
           (ordered (eikonal.document:position<= first second))
           (insert (eikonal.document:make-document-position-path
                    (vector (random 4) (random 3) (random 3))))
           (count (1+ (random 3)))
           (mapped-first (eikonal.document:map-position-after-insertion
                          first insert count))
           (mapped-second (eikonal.document:map-position-after-insertion
                           second insert count))
           (deleted (eikonal.document:make-document-range
                     (eikonal.document:make-document-position-path
                      (vector (random 4) (random 3)))
                     (eikonal.document:make-document-position-path
                      (vector (random 4) (random 3)))))
           (deleted-first (eikonal.document:map-position-after-deletion
                           first deleted))
           (deleted-second (eikonal.document:map-position-after-deletion
                            second deleted)))
      (flet ((bad (what)
               (incf failures)
               (when (<= failures 5)
                 (format t "~&@@@ 反例（~a）：first=~s second=~s~%"
                         what first second))))
        (unless (path-non-negative-p mapped-first) (bad "插入映射出现负路径"))
        (unless (path-non-negative-p mapped-second) (bad "插入映射出现负路径"))
        (unless (path-non-negative-p deleted-first) (bad "删除映射出现负路径"))
        (unless (path-non-negative-p deleted-second) (bad "删除映射出现负路径"))
        ;; 单调：原来 p<=q，插入/删除之后仍然 p'<=q'。
        (when ordered
          (unless (eikonal.document:position<= mapped-first mapped-second)
            (bad "插入映射破坏单调性"))
          (unless (eikonal.document:position<= deleted-first deleted-second)
            (bad "删除映射破坏单调性"))))))
  (let ((elapsed (/ (- (get-internal-real-time) start)
                    internal-time-units-per-second)))
    (check (format nil "1000 组随机编辑：映射单调、路径非负（~,2fs）" elapsed)
           (zerop failures)
           (format nil "~d 个反例" failures))
    (check "属性测试在 60 秒内跑完" (< elapsed 60))))

(let ((ok (report-audit :label "路径位置检查")))
  (format t "~&@@@ PATH-POSITIONS ~d 项，失败 ~d~%" *checks* *failures*)
  (finish-output)
  (unless *check-runner-active* (uiop:quit (if ok 0 1))))
