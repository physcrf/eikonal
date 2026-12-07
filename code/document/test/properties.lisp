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
  (list (document-plain-text document)
        (length (document-annotations document))))

(defun state= (a b)
  (equal (document-text-state a) (document-text-state b)))

;;; ---------------------------------------------------------------------------
;;; 定律
;;; ---------------------------------------------------------------------------

(defvar *properties-run* 0)

(defun check-property (name body)
  (incf *properties-run*)
  (handler-case
      (unless (funcall body)
        (error "property ~a failed at seed ~d" name *property-seed*))
    (error (condition)
      (format *error-output* "~&PROPERTY-FAILED seed=~d law=~a: ~a~%"
              *property-seed* name condition)
      (signal condition))))

(defun law-l1-insert-then-delete (seed)
  (seed-random seed)
  (let* ((document (random-document))
         (before (document-text-state document))
         (gap (random-gap document))
         (nodes (random-insert-nodes))
         (after (document-insert document gap nodes)))
    (document-delete document (make-document-range gap after))
    (equal before (document-text-state document))))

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
  (let* ((document (random-document))
         (before (document-text-state document)))
    (document-insert document (random-gap document) (random-insert-nodes))
    (let ((after (document-text-state document)))
      (document-undo document)
      (unless (equal before (document-text-state document))
        (return-from law-l4-undo-redo-round-trip nil))
      (document-redo document)
      (equal after (document-text-state document)))))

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
  (let* ((nodes (list (make-text-run "abc") (make-text-run "de")))
         (first (make-simple-document :nodes nodes))
         (second (make-simple-document :nodes nodes)))
    (document-insert first (make-document-position 0 3)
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

(defun law-l5-annotation-boundaries-and-interior (seed)
  (seed-random seed)
  (let ((at-start (annotated-abcdef))
        (at-end (annotated-abcdef))
        (inside (annotated-abcdef)))
    (document-insert at-start (make-document-position 0 1)
                     (list (make-text-run "X")))
    (document-insert at-end (make-document-position 0 4)
                     (list (make-text-run "X")))
    (document-insert inside (make-document-position 0 2)
                     (list (make-text-run "X")))
    (and
     ;; Insert at the span's start: the new character is outside the annotation.
     (null (attributes-at at-start 1))
     (equal (list :probe t) (attributes-at at-start 2))
     ;; Insert at the span's end: outside as well.
     (null (attributes-at at-end 4))
     (equal (list :probe t) (attributes-at at-end 1))
     ;; Insert strictly inside: the new character is covered and the span grew.
     (equal '(:probe t) (attributes-at inside 2)))))

(defun law-l6-annotation-shrinks-or-vanishes (seed)
  (seed-random seed)
  (let ((shrunk (annotated-abcdef))
        (removed (annotated-abcdef)))
    (document-delete shrunk (make-document-range
                             (make-document-position 0 2)
                             (make-document-position 0 3)))
    (document-delete removed (make-document-range
                              (make-document-position 0 1)
                              (make-document-position 0 4)))
    (and
     ;; Middle deletion shrinks the span: d is now the second covered character.
     (equal (list :probe t) (attributes-at shrunk 2))
     (null (attributes-at shrunk 4))
     ;; A deletion covering the whole span removes the annotation.
     (null (document-annotations removed))
     ;; Undo restores it.
     (progn (document-undo removed)
            (equal (list :probe t) (attributes-at removed 2))))))

(defun law-l7-fragment-text-is-the-slice (seed)
  (seed-random seed)
  (let* ((document (annotated-abcdef))
         (fragment (document-fragment
                    document
                    (make-document-range (make-document-position 0 1)
                                         (make-document-position 0 4)))))
    (string= "bcd" (document-fragment-plain-text fragment))))

(defun law-l12-position-mapping-round-trip (seed)
  (seed-random seed)
  (let* ((document (make-simple-document
                    :nodes (list (make-text-run "a") (make-text-run "b")
                                 (make-text-run "c") (make-text-run "d"))))
         (original (make-document-position 2 0))
         (after-insert (eikonal.document::map-position-after-insertion
                        original (make-document-position 1 0) 1))
         (after-delete (eikonal.document::map-position-after-deletion
                        after-insert
                        (make-document-range (make-document-position 1 0)
                                             (make-document-position 2 0)))))
    (eikonal.document::position= original after-delete)))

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
  (setf *properties-run* 0)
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
  *properties-run*)

(test document-algebra-properties
  (let ((runs (run-document-properties 100)))
    (is (= runs 1300))))
