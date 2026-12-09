;;; document 代数的 property tests（DT1.1 第一片）。
;;;
;;; 这里不是又一组固定样例：给定 seed，生成随机文档与随机合法操作，再检查
;;; L1（插入后删除原区间恢复原状）、L3（replace = delete + insert）、
;;; L4（undo/redo 往返）、L10（空区间删除是 no-op）这些定律。失败时打印 seed
;;; 与被违反的定律，因此可以复现。
;;;
;;; 生成器故意小：text-run / line-break，位置用 make-document-position，
;;; 状态比较用 plain text + 注解数（不比 revision，因为 undo/redo 会前进它）。

(in-package #:eikonal.document.tests)

(in-suite :document)

;;; ---------------------------------------------------------------------------
;;; 可复现的生成器
;;; ---------------------------------------------------------------------------

(defvar *property-seed* 1)

(defun seed-random (seed)
  (setf *property-seed* (logand #xffffffff (1+ seed))))

(defun random-int (limit)
  "A deterministic integer in [0, LIMIT)."
  (let ((x *property-seed*))
    (setf x (logxor x (ash x 13)))
    (setf x (logxor x (ash x -17)))
    (setf x (logxor x (ash x 5)))
    (setf *property-seed* (logand #xffffffff x))
    (mod (ash *property-seed* -8) limit)))

(defun random-char ()
  (char "ab中" (random-int 3)))

(defun random-string ()
  (let ((length (1+ (random-int 4))))
    (make-string length :initial-element (random-char))))

(defun random-node ()
  (if (zerop (random-int 4))
      (make-line-break)
      (make-text-run (random-string))))

(defun random-document ()
  "At least one node: an empty document has only one gap, and a non-empty range
cannot be drawn from it."
  (make-simple-document
   :nodes (loop repeat (1+ (random-int 5)) collect (random-node))))

(defun random-gap (document)
  "A legal position: a node boundary, or an offset inside a text run."
  (let* ((count (document-node-count document))
         (index (random-int (1+ count)))
         (node (and (< index count)
                    (eikonal.document:document-node-at document index)))
         (offset (if (and node
                          (eq (eikonal.document:node-kind node) :text))
                     (random-int (1+ (length (eikonal.document:node-text node))))
                     0)))
    (make-document-position index offset)))

(defun random-insert-nodes ()
  (loop repeat (1+ (random-int 3))
        collect (make-text-run (random-string))))

(defun random-nonempty-range (document)
  "A range whose endpoints differ, so a delete is not the no-op law."
  (let* ((count (document-node-count document))
         (gaps (loop for index from 0 to count
                     append (let ((node (and (< index count)
                                             (eikonal.document:document-node-at
                                              document index))))
                              (if (and node
                                       (eq (eikonal.document:node-kind node) :text))
                                  (loop for offset from 0
                                        to (length (eikonal.document:node-text node))
                                        collect (make-document-position index offset))
                                  (list (make-document-position index 0))))))
         (start (nth (random-int (length gaps)) gaps))
         (end (nth (random-int (length gaps)) gaps)))
    (cond ((eikonal.document::position= start end)
           ;; Two draws can coincide; the next gap in the list is a distinct one.
           (let* ((index (position start gaps :test #'eikonal.document::position=))
                  (other (nth (mod (1+ index) (length gaps)) gaps)))
             (if (eikonal.document::position< start other)
                 (make-document-range start other)
                 (make-document-range other start))))
          ((eikonal.document::position< start end)
           (make-document-range start end))
          (t (make-document-range end start)))))

(defun document-text-state (document)
  "文本状态；L2/L3 只比正文（它们按节点拷贝/重建，注解不在这个定律里）。"
  (document-plain-text document))

(defun canonical-flat-spot (document position)
  "Canonical (INDEX OFFSET) for a top-level position.

A run end and the next node's start are the same gap; the document canonicalizes
annotations after a remap, and the two spellings must not fail L1/L4.
"
  (let* ((path (document-position-path position))
         (index (aref path 0))
         (offset (document-position-offset position)))
    (if (and (= (length path) 1)
             (< index (document-node-count document))
             (eq (eikonal.document:node-kind
                  (eikonal.document:document-node-at document index))
                 :text)
             (>= offset (length (eikonal.document:node-text
                                 (eikonal.document:document-node-at document index)))))
        (list (list (1+ index)) 0)
        (list (coerce path 'list) offset))))

(defun annotation-state (document annotation)
  (list (canonical-flat-spot document (annotation-start annotation))
        (canonical-flat-spot document (annotation-end annotation))))

(defun document-state (document)
  "正文 + 注解端点；L1/L4 用它，注解位置错了就能看出来（旧版只比条数）。"
  (list (document-plain-text document)
        (sort (mapcar (lambda (annotation) (annotation-state document annotation))
                      (document-annotations document))
              #'string< :key (lambda (entry) (format nil "~s" entry)))))

(defun state= (a b)
  (equal (document-text-state a) (document-text-state b)))

;;; ---------------------------------------------------------------------------
;;; 定律
;;; ---------------------------------------------------------------------------

(defvar *properties-run* 0)
(defvar *properties-failures* 0)

(defun note-property-failure (name &optional condition)
  "Record one failed law; never re-signal.

The old version re-signalled the error, which only fails inside FiveAM.  A
standalone probe (dt1-properties.lisp) has no handler, so SIGNAL returned and
the probe printed PROPERTY-FAILED but exited 0.  Callers now decide from
*PROPERTIES-FAILURES* and the probe exits non-zero.
"
  (incf *properties-failures*)
  (format *error-output* "~&PROPERTY-FAILED seed=~d law=~a~@[: ~a~]~%"
          *property-seed* name condition)
  nil)

(defun check-property (name body)
  (incf *properties-run*)
  (handler-case
      (if (funcall body) t (note-property-failure name))
    (error (condition) (note-property-failure name condition))))

(defun law-l1-insert-then-delete (seed)
  (seed-random seed)
  (let* ((document (random-annotated-document))
         (before (document-state document))
         (gap (random-gap document))
         (nodes (random-insert-nodes))
         (after (document-insert document gap nodes)))
    (document-delete document (make-document-range gap after))
    (equal before (document-state document))))

(defun law-l3-replace-equals-delete-then-insert (seed)
  (seed-random seed)
  (let* ((document (random-document))
         (range (random-nonempty-range document))
         (nodes (random-insert-nodes))
         (other (simple-document-copy document)))
    (document-replace document range nodes)
    (document-delete other range)
    (document-insert other (document-range-start range) nodes)
    (state= document other)))

(defun law-l4-undo-redo-round-trip (seed)
  (seed-random seed)
  (let* ((document (random-annotated-document))
         (before (document-state document)))
    (document-insert document (random-gap document) (random-insert-nodes))
    (let ((after (document-state document)))
      (document-undo document)
      (unless (equal before (document-state document))
        (return-from law-l4-undo-redo-round-trip nil))
      (document-redo document)
      (equal after (document-state document)))))

(defun law-l10-empty-delete-is-noop (seed)
  (seed-random seed)
  (let* ((document (random-document))
         (gap (random-gap document))
         (revision (eikonal.document:document-revision document))
         (undo-depth (document-undo-depth document)))
    (document-delete document (make-document-range gap gap))
    (and (= revision (eikonal.document:document-revision document))
         (= undo-depth (document-undo-depth document)))))

(defun simple-document-copy (document)
  "A fresh document with the same top-level nodes (nodes are immutable)."
  (make-simple-document
   :nodes (loop for index below (document-node-count document)
                collect (eikonal.document:document-node-at document index))))

(defun law-l2-delete-then-reinsert (seed)
  (seed-random seed)
  (let* ((document (random-document))
         (range (random-nonempty-range document))
         (nodes (document-fragment-nodes (document-fragment document range)))
         (before (document-text-state document)))
    (document-delete document range)
    (document-insert document (document-range-start range) nodes)
    (equal before (document-text-state document))))

(defun law-l8-fragment-concatenate (seed)
  (seed-random seed)
  (let* ((first (random-document))
         (second (random-document))
         (left (document-fragment first))
         (right (document-fragment second))
         (joined (fragment-concatenate left right)))
    (and (= (fragment-node-count joined)
            (+ (fragment-node-count left) (fragment-node-count right)))
         (string= (document-fragment-plain-text joined)
                  (concatenate 'string
                               (document-fragment-plain-text left)
                               (document-fragment-plain-text right))))))

(defun law-l9-run-end-and-next-gap-are-one (seed)
  "Run end and the next node's start are one editing gap: the same insert lands
in the same place.  (They are distinct POSITION objects: the path still names
which run the gap belongs to, so `position=' is not the right predicate.)"
  (seed-random seed)
  (let* ((left-length (1+ (random-int 6)))
         (right-length (1+ (random-int 6)))
         (nodes (list (make-text-run
                       (make-string left-length :initial-element (random-char)))
                      (make-text-run
                       (make-string right-length :initial-element (random-char)))))
         (first (make-simple-document :nodes nodes))
         (second (make-simple-document :nodes nodes)))
    (document-insert first (make-document-position 0 left-length)
                     (list (make-text-run "X")))
    (document-insert second (make-document-position 1 0)
                     (list (make-text-run "X")))
    (string= (document-plain-text first) (document-plain-text second))))

(defun law-l11-new-edit-clears-redo (seed)
  (seed-random seed)
  (let* ((document (random-document))
         (gap (random-gap document)))
    (document-insert document gap (random-insert-nodes))
    (document-undo document)
    (and (plusp (document-redo-depth document))
         (progn
           (document-insert document gap (random-insert-nodes))
           (zerop (document-redo-depth document))))))

;;; ---------------------------------------------------------------------------
;;; 注解、fragment 文本、位置映射（DT1.3）
;;; ---------------------------------------------------------------------------

(defun annotated-abcdef ()
  "One text run, one annotation over bcd (offsets 1..4)."
  (let ((document (make-simple-document :nodes (list (make-text-run "abcdef")))))
    (document-add-annotation
     document
     (make-annotation (make-document-position 0 1)
                      (make-document-position 0 4)
                      (list :probe t)))
    document))

(defun attributes-at (document offset)
  (annotation-attributes-at (document-annotations document)
                            (make-document-position 0 offset)))

(defun node-flat-length (node)
  (case (eikonal.document:node-kind node)
    (:text (length (eikonal.document:node-text node)))
    (:line-break 1)
    (t 0)))

(defun flat-offset (document position)
  "Flat character offset of POSITION (only for top-level, path-length-1 positions)."
  (let ((index (aref (document-position-path position) 0)))
    (+ (loop for i below index
             sum (node-flat-length
                  (eikonal.document:document-node-at document i)))
       (document-position-offset position))))

(defun annotation-flat-span (document)
  "The single annotation's [start end) as flat character offsets, or NIL."
  (let ((annotation (first (document-annotations document))))
    (when annotation
      (list (flat-offset document (annotation-start annotation))
            (flat-offset document (annotation-end annotation))))))

(defun random-annotated-run ()
  "A single text run plus an annotation over [A, B) with B - A >= 2."
  (let* ((length (+ 4 (random-int 6)))
         (string (make-string length :initial-element (random-char)))
         (a (random-int (- length 1)))
         (b (+ a 2 (random-int (- length a 1))))
         (document (make-simple-document :nodes (list (make-text-run string)))))
    (document-add-annotation
     document
     (make-annotation (make-document-position 0 a)
                      (make-document-position 0 b)
                      (list :probe t)))
    (values document string a b)))

(defun random-annotated-document ()
  "RANDOM-DOCUMENT plus one annotation over part of a text run, when there is one."
  (let* ((document (random-document))
         (count (document-node-count document))
         (candidates (loop for index below count
                           for node = (eikonal.document:document-node-at document index)
                           when (and (eq (eikonal.document:node-kind node) :text)
                                     (plusp (length (eikonal.document:node-text node))))
                             collect index)))
    (when candidates
      (let* ((index (nth (random-int (length candidates)) candidates))
             (node (eikonal.document:document-node-at document index))
             (length (length (eikonal.document:node-text node)))
             (a (random-int length))
             (b (+ a 1 (random-int (- length a)))))
        (document-add-annotation
         document
         (make-annotation (make-document-position index a)
                          (make-document-position index b)
                          (list :generated t)))))
    document))

(defun law-l5-annotation-boundaries-and-interior (seed)
  ;; 随机 run + 随机注解区间。用扁平字符偏移比较跨度：插入可能拆/并节点，
  ;; 只看同一个 run 的 offset 会误判（2026-12-09）。
  (seed-random seed)
  (multiple-value-bind (at-start text a b) (random-annotated-run)
    (declare (ignore text))
    (document-insert at-start (make-document-position 0 a)
                     (list (make-text-run "X")))
    (and
     ;; 插在注解起点：新字符在注解外，跨度整体后移一格。
     (equal (list (1+ a) (1+ b)) (annotation-flat-span at-start))
     ;; 插在注解终点：新字符也在注解外，跨度不变。
     (multiple-value-bind (at-end text a b) (random-annotated-run)
       (declare (ignore text))
       (document-insert at-end (make-document-position 0 b)
                        (list (make-text-run "X")))
       (and (equal (list a b) (annotation-flat-span at-end))
            ;; 插在严格内部：新字符被覆盖，终点后移一格。
            (multiple-value-bind (inside text a b) (random-annotated-run)
              (declare (ignore text))
              (document-insert inside (make-document-position 0 (1+ a))
                               (list (make-text-run "X")))
              (equal (list a (1+ b)) (annotation-flat-span inside))))))))

(defun law-l6-annotation-shrinks-or-vanishes (seed)
  ;; 删注解首字符 -> 跨度缩短；删整个跨度 -> 注解消失；undo 恢复。
  (seed-random seed)
  (multiple-value-bind (shrunk text a b) (random-annotated-run)
    (declare (ignore text))
    (document-delete shrunk (make-document-range
                             (make-document-position 0 a)
                             (make-document-position 0 (1+ a))))
    (and (equal (list a (1- b)) (annotation-flat-span shrunk))
         (multiple-value-bind (removed text a b) (random-annotated-run)
           (declare (ignore text))
           (document-delete removed (make-document-range
                                     (make-document-position 0 a)
                                     (make-document-position 0 b)))
           (and (null (document-annotations removed))
                (progn (document-undo removed)
                       (equal (list a b) (annotation-flat-span removed))))))))

(defun law-l7-fragment-text-is-the-slice (seed)
  (seed-random seed)
  (multiple-value-bind (document text a b) (random-annotated-run)
    (let ((fragment (document-fragment
                     document
                     (make-document-range (make-document-position 0 a)
                                          (make-document-position 0 b)))))
      (string= (subseq text a b) (document-fragment-plain-text fragment)))))

(defun law-l12-position-mapping-round-trip (seed)
  ;; 节点级映射：随机文档 + 随机插入点 I + 其后的位置 J；插入一个节点后
  ;; 再删掉它，J 的路径回到原处。MAP-POSITION-* 只看路径，不看 run 内 offset。
  (seed-random seed)
  (let* ((document (make-simple-document
                    :nodes (list (make-text-run "a") (make-text-run "b")
                                 (make-text-run "c") (make-text-run "d"))))
         (count (document-node-count document))
         (i (random-int count))
         (j (+ i (random-int (- count i))))
         (original (make-document-position j 0))
         (after-insert (eikonal.document::map-position-after-insertion
                        original (make-document-position i 0) 1))
         (after-delete (eikonal.document::map-position-after-deletion
                        after-insert
                        (make-document-range
                         (make-document-position i 0)
                         (make-document-position (1+ i) 0)))))
    (and (= j (document-position-index after-delete))
         (zerop (document-position-offset after-delete)))))

(defun law-l13-nested-annotation-shifts-and-undoes (seed)
  "DP1 nested path: add/read an annotation inside a block, shift the block with a
root insert before it, and get the annotation back with undo.  DP1.1 keeps
insert/delete root-only, so the shift is a root-level insert of a new node."
  (seed-random seed)
  (let* ((document (make-simple-document
                    :nodes (list (make-block
                                  :paragraph (list (make-text-run "abc"))))))
         (inside (make-document-position-path #(0 0) 0))
         (annotation (make-annotation inside
                                      (make-document-position-path #(0 0) 2)
                                      (list :probe t))))
    (document-add-annotation document annotation)
    (let ((read-before (annotation-attributes-at
                        (document-annotations document) inside)))
      (document-insert document (make-document-position 0 0)
                       (list (make-text-run "X")))
      (let ((shifted (annotation-attributes-at
                      (document-annotations document)
                      (make-document-position-path #(1 0) 0)))
            (past-end (annotation-attributes-at
                       (document-annotations document)
                       (make-document-position-path #(1 0) 2))))
        (document-undo document)
        (and (equal '(:probe t) read-before)
             (equal '(:probe t) shifted)
             (null past-end)
             (equal '(:probe t)
                    (annotation-attributes-at
                     (document-annotations document) inside)))))))

(defun run-document-properties (iterations)
  "Run every law once per seed; answer (values RUNS FAILURES).

FAILURES is the number of laws that returned NIL or signalled.  The FiveAM test
and the standalone probe both assert it is zero (2026-12-09: the probe used to
print failures and exit 0).
"
  (setf *properties-run* 0
        *properties-failures* 0)
  (loop for seed from 1 to iterations
        do (check-property 'l1-insert-then-delete
                           (lambda () (law-l1-insert-then-delete seed)))
           (check-property 'l3-replace-equals-delete-then-insert
                           (lambda () (law-l3-replace-equals-delete-then-insert seed)))
           (check-property 'l4-undo-redo-round-trip
                           (lambda () (law-l4-undo-redo-round-trip seed)))
           (check-property 'l10-empty-delete-is-noop
                           (lambda () (law-l10-empty-delete-is-noop seed)))
           (check-property 'l2-delete-then-reinsert
                           (lambda () (law-l2-delete-then-reinsert seed)))
           (check-property 'l8-fragment-concatenate
                           (lambda () (law-l8-fragment-concatenate seed)))
           (check-property 'l9-run-end-and-next-gap-are-one
                           (lambda () (law-l9-run-end-and-next-gap-are-one seed)))
           (check-property 'l11-new-edit-clears-redo
                           (lambda () (law-l11-new-edit-clears-redo seed)))
           (check-property 'l5-annotation-boundaries
                           (lambda () (law-l5-annotation-boundaries-and-interior seed)))
           (check-property 'l6-annotation-shrinks-or-vanishes
                           (lambda () (law-l6-annotation-shrinks-or-vanishes seed)))
           (check-property 'l7-fragment-text
                           (lambda () (law-l7-fragment-text-is-the-slice seed)))
           (check-property 'l12-position-mapping-round-trip
                           (lambda () (law-l12-position-mapping-round-trip seed)))
           (check-property 'l13-nested-annotation-shift
                           (lambda () (law-l13-nested-annotation-shifts-and-undoes seed))))
  (values *properties-run* *properties-failures*))

(test document-algebra-properties
  (multiple-value-bind (runs failures) (run-document-properties 100)
    (is (= runs 1300))
    (is (zerop failures))))
