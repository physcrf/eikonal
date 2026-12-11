;;; CM3 T1：缝隙代数的 property 测试（纯层）。
;;;
;;; 对每种形状枚举**全部**合法缝隙（文字 run 的每个字符位、对象/换行、块尾隙、
;;; 根尾隙），检查：
;;;   1. valid-p 全函数；canonical 幂等、结果合法、把 run 末尾折成下一个缝隙；
;;;   2. 按 position< 排序是严格全序；
;;;   3. 相邻缝隙 gap-next / gap-prev 互为逆（边界除外）；
;;;   4. gap-atoms 的左右原子与相邻缝隙一致（结构性点跳过）；
;;;   5. gap-container 的 kind/槽位与实际容器一致。
;;; 形状包含：纯文本、对象、换行、嵌套块、空块、只有空块的文档、空文档。

(in-package #:eikonal.document.tests)

(in-suite :document)

(defun gap-test-object ()
  "An inline object the gap tests can compare by identity."
  (make-inline-object (list :test-object)))

(defun gap-test-shapes ()
  "Returns (values DOCUMENT GAPS* EXTRA-SPELLINGS*): caret gaps in document order.

A caret gap is a legal position that is not a block node's own position: text
offsets 0..len-1, inline objects, line breaks, container tails and the root
tail.  Run-end spellings are kept separately for the canonical checks."
  (flet ((build ()
           (make-simple-document
            :nodes (list (make-text-run "abc")
                         (make-line-break)
                         (make-text-run "de")
                         (gap-test-object)
                         (make-block :heading
                                     (list (make-text-run "hi")
                                           (make-block :list
                                                       (list (make-text-run "xy")
                                                             (gap-test-object)
                                                             (make-line-break)))
                                           (make-line-break)))
                         (make-block :quote '())
                         (make-text-run "z")))))
    (let ((document (build))
          (gaps '())
          (spellings '()))
      (labels ((walk (path count child-at)
                 (dotimes (slot (1+ count))
                   (let ((node (and (< slot count) (funcall child-at slot))))
                     (cond
                       ((null node)
                        ;; 容器尾隙
                        (push (make-document-position-path
                               (concatenate 'simple-vector path (vector slot))
                               0)
                              gaps))
                       ((eq (node-kind node) :text)
                        (let ((text (node-text node)))
                          (loop for offset from 0 below (length text)
                                do (push (make-document-position-path
                                          (concatenate 'simple-vector path
                                                       (vector slot))
                                          offset)
                                         gaps))
                          ;; run 末尾的另一种写法（canonical 要折掉）
                          (push (make-document-position-path
                                 (concatenate 'simple-vector path (vector slot))
                                 (length text))
                                spellings)))
                       ((eq (node-kind node) :block)
                        (walk (concatenate 'simple-vector path (vector slot))
                              (length (node-children node))
                              (lambda (index) (nth index (node-children node)))))
                       (t
                        (push (make-document-position-path
                               (concatenate 'simple-vector path (vector slot))
                               0)
                              gaps)))))))
        (walk #() (document-node-count document)
              (lambda (index) (document-node-at document index)))
        (values document
                (sort gaps #'position<)
                (sort spellings #'position<))))))

(defun gap-sorted (document)
  (let ((gaps '()))
    (labels ((walk (path count child-at)
               (dotimes (slot (1+ count))
                 (let ((node (and (< slot count) (funcall child-at slot))))
                   (cond
                     ((null node)
                      (let ((gap (make-document-position-path
                                  (concatenate 'simple-vector path (vector slot)) 0)))
                        (unless (find gap gaps :test #'eikonal.document::position=)
                          (push gap gaps))))
                     ((eq (node-kind node) :text)
                      (let ((text (node-text node)))
                        (loop for offset from 0 below (length text)
                              do (pushnew (make-document-position-path
                                           (concatenate 'simple-vector path (vector slot))
                                           offset)
                                          gaps :test #'eikonal.document::position=))))
                     ((eq (node-kind node) :block)
                      (walk (concatenate 'simple-vector path (vector slot))
                            (length (node-children node))
                            (lambda (index) (nth index (node-children node)))))
                     (t
                      (pushnew (make-document-position-path
                                (concatenate 'simple-vector path (vector slot)) 0)
                               gaps :test #'eikonal.document::position=)))))))
      (walk #() (document-node-count document)
            (lambda (index) (document-node-at document index))))
    (sort gaps #'position<)))

;;; ---------------------------------------------------------------------------
;;; 1. 合法性与规范写法
;;; ---------------------------------------------------------------------------

(test gap.valid-p-is-total
  "Every enumerated gap is valid; out-of-range paths/offsets are not."
  (multiple-value-bind (document gaps)
      (gap-test-shapes)
    (is (plusp (length gaps)))
    (dolist (gap gaps)
      (is (document-position-valid-p document gap))
      (is (document-position-gap-p document gap)))
    ;; 非法：路径越界、offset 超过 run、非文字节点非零 offset、空路径。
    (is (not (document-position-valid-p
              document (make-document-position (document-node-count document) 1))))
    (dolist (path '((0 3) (99 0) (4 1 3 0) (4 1 4)))
      (is (not (document-position-valid-p
                document (make-document-position-path (coerce path 'vector) 0)))))
    (is (not (document-position-valid-p
              document (make-document-position-path #(1) 2)))))) ; line-break 只收 0

(test table-cell-rejects-non-paragraph-content
  "A table cell is one paragraph: text + inline objects, no line break/block."
  (signals error
    (make-block :table-cell (list (make-line-break))))
  (signals error
    (make-block :table-cell
                (list (make-block :quote (list (make-text-run "q"))))))
  (let* ((cell (make-block :table-cell (list (make-text-run "x"))))
         (table (make-block :table
                            (list (make-block :table-row (list cell)))))
         (document (make-simple-document :nodes (list table))))
    ;; Text insertion is legal and lands in the cell.
    (document-insert document
                     (make-document-position-path #(0 0 0 0) 0)
                     (list (make-text-run "a")))
    (is (search "ax" (document-plain-text document)))
    ;; A line break inside the cell is rejected at the document boundary,
    ;; not later by the typesetter.
    (signals error
      (document-insert document
                       (make-document-position-path #(0 0 0 0) 1)
                       (list (make-line-break))))))

(test position-same-gap-p-folds-spelling
  "POSITION= is spelling equality; POSITION-SAME-GAP-P is gap equality."
  (let* ((document (make-text-document "ab"))
         (spelling (make-document-position 0 2))
         (canonical (document-position-canonical document spelling)))
    (is (not (position= spelling canonical)))
    (is (position-same-gap-p document spelling canonical))
    (is (position-same-gap-p document canonical spelling))
    (is (position-same-gap-p document canonical canonical))))

(test gap.canonical-folds-run-end
  "Run end and the next gap are one spelling; canonical is idempotent."
  (multiple-value-bind (document gaps spellings)
      (gap-test-shapes)
    (declare (ignore gaps))
    (is (plusp (length spellings)))
    (dolist (spelling spellings)
      (let ((canonical (document-position-canonical document spelling)))
        (is (document-position-valid-p document canonical))
        (is (position= canonical
                       (document-position-canonical document canonical)))
        (is (or (position= canonical spelling)
                (position< spelling canonical)))
        ;; 折叠后 offset 一定是 0（run 末尾不再是写法）。
        (is (zerop (document-position-offset canonical)))))
    ;; 非法位置显式报错。
    (signals document-boundary-error
      (document-position-canonical
       document (make-document-position (document-node-count document) 1)))))

(test gap.canonical-run-end-is-next-slot
  "The canonical spelling of (run, len) moves the last path component by one."
  (multiple-value-bind (document gaps spells)
      (gap-test-shapes)
    (declare (ignore gaps))
    (dolist (spelling spells)
      (let* ((canonical (document-position-canonical document spelling))
             (path (document-position-path spelling))
             (canonical-path (document-position-path canonical))
             (depth (length path)))
        (is (= (1+ (aref path (1- depth)))
               (aref canonical-path (1- depth))))
        (is (= depth (length canonical-path)))
        (is (zerop (document-position-offset canonical)))
        (is (document-position-valid-p document canonical))))))

;;; ---------------------------------------------------------------------------
;;; 2. 全序与 3. prev/next 互逆
;;; ---------------------------------------------------------------------------

(test gap.sort-is-total-order
  "position< is a strict order over the enumerated gaps."
  (multiple-value-bind (document gaps)
      (gap-test-shapes)
    (loop for (left right) on gaps
          while right
          do (is (position< left right))
             (is (not (position< right left))))))

(test gap.prev-next-are-inverse
  "Adjacent gaps: next(left) == right and prev(right) == left; ends are NIL."
  (multiple-value-bind (document gaps)
      (gap-test-shapes)
    (is (null (document-gap-prev document (first gaps))))
    (is (null (document-gap-next document (car (last gaps)))))
    (loop for (left right) on gaps
          while right
          do (let ((next (document-gap-next document left))
                   (prev (document-gap-prev document right)))
               (is (position= right next))
               (is (position= left prev))))))

(test gap.prev-next-accept-run-end-spelling
  "The alternate run-end spelling answers the same neighbours."
  (multiple-value-bind (document gaps spells)
      (gap-test-shapes)
    (declare (ignore gaps))
    (dolist (spelling spells)
      (let* ((canonical (document-position-canonical document spelling))
             (prev (document-gap-prev document spelling))
             (next (document-gap-next document spelling)))
        (let ((canonical-prev (document-gap-prev document canonical))
              (canonical-next (document-gap-next document canonical)))
          (is (eq (null prev) (null canonical-prev)))
          (is (eq (null next) (null canonical-next)))
          (when (and prev canonical-prev)
            (is (position= prev canonical-prev)))
          (when (and next canonical-next)
            (is (position= next canonical-next))))))))

;;; ---------------------------------------------------------------------------
;;; 4. 原子
;;; ---------------------------------------------------------------------------

(defun gap-content-atom (document gap)
  "The content atom a gap's path names, or NIL for structural points."
  (let* ((path (document-position-path gap))
         (offset (document-position-offset gap))
         (node (and (plusp (length path))
                    (document-node-at-path document path))))
    (cond
      ((and node (eq (node-kind node) :text)
            (< offset (length (node-text node))))
       (list :kind :text :path path :offset offset
             :character (char (node-text node) offset)))
      ((and node (eq (node-kind node) :inline-object))
       (list :kind :object :path path :object (node-object node)))
      ((and node (eq (node-kind node) :line-break))
       (list :kind :line-break :path path))
      (t nil))))

(defun gap-expected-left (document gap)
  "Walk previous gaps until a content atom; NIL at the start."
  (loop for previous = (document-gap-prev document gap)
          then (document-gap-prev document previous)
        while previous
        do (let ((atom (gap-content-atom document previous)))
             (when atom (return atom)))
        finally (return nil)))

(defun gap-expected-right (document gap)
  "The atom at GAP, else walk next gaps until a content atom; NIL at the end."
  (or (gap-content-atom document gap)
      (loop for following = (document-gap-next document gap)
              then (document-gap-next document following)
            while following
            do (let ((atom (gap-content-atom document following)))
                 (when atom (return atom)))
            finally (return nil))))

(test gap.atoms-sandwich-the-gap
  "cap-atoms agrees with walking prev/next to the nearest content atom."
  (multiple-value-bind (document gaps)
      (gap-test-shapes)
    (is (null (nth-value 0 (document-gap-atoms document (first gaps)))))
    (is (null (nth-value 1 (document-gap-atoms document (car (last gaps))))))
    (dolist (gap gaps)
      (multiple-value-bind (left right)
          (document-gap-atoms document gap)
        (is (equalp (gap-expected-left document gap) left))
        (is (equalp (gap-expected-right document gap) right))
        (when left
          (is (member (getf left :kind) '(:text :object :line-break))))
        (when right
          (is (member (getf right :kind) '(:text :object :line-break))))))))

(test gap.atoms-of-run-end-spelling
  "The alternate run-end spelling has the same atoms as its canonical form."
  (multiple-value-bind (document gaps spells)
      (gap-test-shapes)
    (declare (ignore gaps))
    (dolist (spelling spells)
      (let ((canonical (document-position-canonical document spelling)))
        (multiple-value-bind (left right)
            (document-gap-atoms document spelling)
          (multiple-value-bind (canonical-left canonical-right)
              (document-gap-atoms document canonical)
            (is (equalp left canonical-left))
            (is (equalp right canonical-right))))))))

;;; ---------------------------------------------------------------------------
;;; 5. 容器
;;; ---------------------------------------------------------------------------

(test gap.container-kind-and-slot
  "Inside a text run the container is its parent and the slot is the run;
between nodes it is the surrounding container."
  (multiple-value-bind (document gaps)
      (gap-test-shapes)
    (dolist (gap gaps)
      (multiple-value-bind (kind children slot)
          (document-gap-container document gap)
        (is (member kind '(:inside-run :between)))
        (is (listp children))
        (is (<= 0 slot (length children)))
        (when (eq kind :inside-run)
          (is (plusp (document-position-offset gap)))
          (is (eq (node-kind (nth slot children)) :text))))))
  ;; 空块：它的尾隙落在块的孩子表里，槽位 0。
  (let* ((document (make-simple-document
                    :nodes (list (make-block :quote '()))))
         (tail (make-document-position-path #(0 0) 0)))
    (multiple-value-bind (kind children slot)
        (document-gap-container document tail)
      (is (eq kind :between))
      (is (null children))
      (is (zerop slot)))))

;;; ---------------------------------------------------------------------------
;;; 形状边界：空文档 / 只有空块
;;; ---------------------------------------------------------------------------

(test gap.empty-document
  "An empty document has exactly one gap (the root tail); prev/next are NIL."
  (let* ((document (make-simple-document :nodes '()))
         (gap (document-end-position document)))
    (is (document-position-valid-p document gap))
    (is (null (document-gap-prev document gap)))
    (is (null (document-gap-next document gap)))
    (is (null (document-position-valid-p
               document (make-document-position-path #(1) 0))))))

(test gap.document-with-only-empty-block
  "Empty block: its tail is a gap; prev from it is the block position."
  (let* ((document (make-simple-document
                    :nodes (list (make-block :quote '()))))
         (block-pos (make-document-position-path #(0) 0))
         (tail (make-document-position-path #(0 0) 0)))
    (is (document-position-valid-p document block-pos))
    (is (document-position-valid-p document tail))
    (is (position< block-pos tail))
    ;; 空块没有内容：它的尾隙是唯一的 caret 缝隙；向右到文档末尾缝隙。
    (is (null (document-gap-prev document tail)))
    (is (position= (document-end-position document)
                   (document-gap-next document tail)))
    ;; 从块自己的位置（选区/命令可用，不是 caret 缝隙）向右进入尾隙。
    (is (position= tail (document-gap-next document block-pos)))))
