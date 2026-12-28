;;;; Pure internal-coordinate slicing for formulas.
;;;;
;;;; A document selection can end inside a formula (an INLINE-OBJECT).  The
;;;; document layer delegates what remains to EIKONAL.DOCUMENT:INLINE-OBJECT-SLICE;
;;;; this file owns the formula side of that protocol.  It only reads the formula
;;;; tree and the two internal coordinates: no current view, formula edit state or
;;;; document is consulted.  Open sides retain the surrounding formula structure
;;;; (fixed slots become EMPTY, variadic sequence cells are removed); a closed
;;;; range extracts the selected content as a fresh formula.
(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; Boundary decoding / validation
;;; ---------------------------------------------------------------------------

(defun %formula-slice-fail (formula start end reason)
  (error 'eikonal.document:inline-object-slice-unsupported
         :object formula :start start :end end :reason reason))

(defun %formula-slice-boundary< (first-path first-offset
                                 second-path second-offset)
  "Document-order comparison for two formula boundaries.

NIL describes the formula root, which sorts before every child path."
  (cond
    ((equal first-path second-path)
     (< first-offset second-offset))
    (t (formula-path-less-p first-path second-path))))

(defun %formula-slice-boundary= (first-path first-offset
                                  second-path second-offset)
  (and (equal first-path second-path)
       (= first-offset second-offset)))

(defun %formula-content-path-p (path leaves)
  "True when PATH names a content leaf or one of its ancestor cells."
  (some (lambda (leaf)
          (or (equal path leaf)
              (and (< (length path) (length leaf))
                   (equal path (subseq leaf 0 (length path))))))
        leaves))

(defun %formula-slice-boundary (formula node internal leaves)
  "Decode INTERNAL and return (values PATH OFFSET GIVEN-P LEAF-P)."
  (if (null internal)
      (values nil 0 nil nil)
      (multiple-value-bind (raw-path offset)
          (handler-case (formula-internal-decode internal)
            (error ()
              (%formula-slice-fail
               formula internal nil
               "internal 坐标不是 FORMULA-INTERNAL-COORDINATE")))
        (unless (formula-path-valid-p node raw-path)
          (%formula-slice-fail
           formula internal nil
           "internal 坐标的 path 不在公式里"))
        (let ((path (%formula-text-cell-path-in-node node raw-path)))
          (unless (%formula-content-path-p path leaves)
            (%formula-slice-fail
             formula internal nil
             "internal 坐标不在可编辑内容上"))
          (let* ((leaf-p (not (null (member path leaves :test #'equal))))
                 (value (formula-path-value node path))
                 (text (and leaf-p
                            (nth-value 0 (formula-text-leaf-value value)))))
            (cond
              ((and leaf-p (stringp text))
               (unless (<= 0 offset (length text))
                 (%formula-slice-fail
                  formula internal nil
                  "字符 offset 超出 text leaf")))
              ((or (not leaf-p) (not text))
               (unless (zerop offset)
                 (%formula-slice-fail
                  formula internal nil
                  "非字符坐标的 offset 必须为 0"))))
            (values path offset t leaf-p))))))

;;; ---------------------------------------------------------------------------
;;; Leaf selection and plain text
;;; ---------------------------------------------------------------------------

(defun %formula-slice-leaves (node leaves
                               start-path start-offset start-p
                               end-path end-offset end-p)
  "Selected content leaves, each as (PATH VALUE WHOLE-P).

Leaves are ordered by FORMULA-CONTENT-LEAF-PATHS.  A boundary inside one text
leaf trims that leaf; an EMPTY/other structural leaf is selected as a whole
cell when the half-open interval crosses its path."
  (let (selected)
    (dolist (path leaves (nreverse selected))
      (let* ((value (formula-path-value node path))
             (text (nth-value 0 (formula-text-leaf-value value)))
             (length (if (stringp text) (length text) 0)))
        (if (and (stringp text) (plusp length))
            (when (and (or (not start-p)
                           (%formula-slice-boundary<
                            start-path start-offset path length))
                       (or (not end-p)
                           (%formula-slice-boundary<
                            path 0 end-path end-offset)))
              (let* ((from (if (and start-p (equal start-path path))
                               (max 0 (min start-offset length))
                               0))
                     (to (if (and end-p (equal end-path path))
                             (max 0 (min end-offset length))
                             length)))
                (when (< from to)
                  (let ((whole-p (and (zerop from) (= to length))))
                    (push (list path
                                (if whole-p
                                    value
                                    (formula-rebuild-text-leaf
                                     value (subseq text from to)))
                                whole-p)
                          selected)))))
            ;; No character leaf: the cell occupies a point.  Keep it when the
            ;; half-open interval starts at or before it and ends after it.
            (when (and (or (not start-p)
                           (not (%formula-slice-boundary<
                                 path 0 start-path start-offset)))
                       (or (not end-p)
                           (%formula-slice-boundary<
                            path 0 end-path end-offset)))
              (push (list path value t) selected)))))))

(defun %formula-slice-text (node leaves
                            start-path start-offset start-p
                            end-path end-offset end-p)
  "Plain text when the interval lies inside one text leaf, else NIL."
  (flet ((text-at (path)
           (let ((value (formula-path-value node path)))
             (nth-value 0 (formula-text-leaf-value value)))))
    (cond
      ((and start-p end-p (equal start-path end-path)
            (member start-path leaves :test #'equal))
       (let ((text (text-at start-path)))
         (when (stringp text)
           (let ((from (max 0 (min start-offset (length text))))
                 (to (max 0 (min end-offset (length text)))))
             (subseq text (min from to) (max from to))))))
      ((and (not start-p) end-p
            leaves (equal end-path (first leaves)))
       (let ((text (text-at end-path)))
         (when (stringp text)
           (subseq text 0 (max 0 (min end-offset (length text)))))))
      ((and start-p (not end-p)
            leaves (equal start-path (first (last leaves))))
       (let ((text (text-at start-path)))
         (when (stringp text)
           (subseq text (max 0 (min start-offset (length text)))))))
      ((and (not start-p) (not end-p)
            (= 1 (length leaves)))
       (let ((text (text-at (first leaves))))
         (when (stringp text) text)))
      (t nil))))

;;; ---------------------------------------------------------------------------
;;; Deleting ranges while retaining the surrounding formula structure
;;; ---------------------------------------------------------------------------

(defun %formula-slice-sibling-paths (node path after-p)
  "Content-cell sibling paths after/before PATH at every ancestor level."
  (let (result)
    (loop for depth below (length path)
          for ancestor-path = (subseq path 0 depth)
          for child-index = (nth depth path)
          for ancestor = (formula-path-value node ancestor-path)
          do (dolist (index (formula-content-argument-indices ancestor))
               (when (if after-p
                         (> index child-index)
                         (< index child-index))
                 (push (append ancestor-path (list index)) result))))
    (nreverse result)))

(defun %formula-slice-apply-deletion-plan (node plan)
  (if (null plan)
      node
      (let ((marker (empty))
            (blank (empty)))
        (dolist (action plan)
          (setf node (formula-path-replace
                      node (car action)
                      (if (eq (cdr action) :remove) marker blank))))
        (%formula-delete-marker-cleanup node marker blank))))

(defun %formula-slice-make-formula (formula node)
  "A fresh formula value with FORMULA's presentation metadata.

The logical identity is intentionally new: a slice is a new value, not an
alias of the edited object.  Label and explicit equation number are retained
so a retained formula keeps its place in numbering/reference resolution."
  (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
    (make-math-formula node
                       :scale (formula-scale formula)
                       :ink (formula-ink formula)
                       :label (formula-label formula)
                       :number (formula-number formula)
                       :style (or (formula-style formula) :display)
                       :mnsymbol-p (formula-mnsymbol-p formula)
                       :mnsymbol-p-explicit
                       (formula-mnsymbol-p-explicit-p formula))))

(defun %formula-slice-copy-formula (formula node)
  "A kill-ring copy of NODE: fresh identity, no document-only label/number."
  (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
    (make-math-formula node
                       :scale (formula-scale formula)
                       :ink (formula-ink formula)
                       :style (or (formula-style formula) :display)
                       :mnsymbol-p (formula-mnsymbol-p formula)
                       :mnsymbol-p-explicit
                       (formula-mnsymbol-p-explicit-p formula))))

(defun %formula-slice-retain-open (formula node leaves
                                    start-path start-offset
                                    end-path end-offset
                                    prefix-p)
  "Retain [begin, end) or [start, end-of-formula) in the original structure."
  (let* ((target-path (if prefix-p end-path start-path))
         (target-offset (if prefix-p end-offset start-offset))
         (target-leaf-p (not (null (member target-path leaves :test #'equal))))
         (target-value (formula-path-value node target-path))
         (target-text (and target-leaf-p
                           (nth-value 0 (formula-text-leaf-value target-value))))
         (target-length (if (stringp target-text) (length target-text) 0))
         (delete-paths (%formula-slice-sibling-paths
                        node target-path prefix-p))
         (replacement nil))
    ;; A compound target is included by a suffix boundary and excluded by a
    ;; prefix boundary.  The root cannot be deleted as a child.
    (if (not target-leaf-p)
        (when (and prefix-p target-path)
          (push target-path delete-paths))
        (if prefix-p
            (cond
              ((zerop target-offset)
               (when target-path (push target-path delete-paths)))
              ((= target-offset target-length)
               ;; The leaf is wholly before the boundary; only later siblings go.
               nil)
              (t
               (setf replacement
                     (formula-rebuild-text-leaf
                      target-value (subseq target-text 0 target-offset)))))
            (cond
              ((zerop target-offset) nil)
              ((= target-offset target-length)
               (when target-path (push target-path delete-paths)))
              (t
               (setf replacement
                     (formula-rebuild-text-leaf
                      target-value (subseq target-text target-offset)))))))
    (let* ((plan (%formula-deletion-plan-for-node
                  node (remove-duplicates delete-paths :test #'equal))))
      (when replacement
        (setf node (formula-path-replace node target-path replacement)))
      (setf node (%formula-slice-apply-deletion-plan node plan))
      (%formula-slice-make-formula formula node))))

;;; ---------------------------------------------------------------------------
;;; Closed-range extraction
;;; ---------------------------------------------------------------------------

(defun %formula-prefix-count (path table)
  (loop for index from 0 to (length path)
        do (incf (gethash (subseq path 0 index) table 0))))

(defun %formula-slice-group-selection (node leaves selected)
  "Rebuild selected leaves into the largest wholly-selected formula subtrees.

SELECTED is (PATH VALUE WHOLE-P) pairs.  A node whose complete content-leaf set
is selected without trimming stays one object; a partially selected container
is flattened to its selected child pieces."
  (let ((values (make-hash-table :test #'equal))
        (total (make-hash-table :test #'equal))
        (selected-count (make-hash-table :test #'equal))
        (partial-count (make-hash-table :test #'equal)))
    (dolist (leaf leaves)
      (%formula-prefix-count leaf total))
    (dolist (entry selected)
      (let ((path (first entry))
            (value (second entry))
            (whole-p (third entry)))
        (setf (gethash path values) value)
        (%formula-prefix-count path selected-count)
        (unless whole-p
          (%formula-prefix-count path partial-count))))
    (labels ((walk (current path)
               (if (nth-value 1 (gethash path values))
                   (list (gethash path values))
                   (let ((count (gethash path total 0)))
                     (cond
                       ((zerop count) '())
                       ((and (= count (gethash path selected-count 0))
                             (zerop (gethash path partial-count 0)))
                        (list current))
                       (t
                        (loop for index in
                                (formula-content-argument-indices current)
                             for child-path = (append path (list index))
                             when (plusp (gethash child-path total 0))
                               append
                               (walk (formula-child current index)
                                      child-path))))))))
      (let ((pieces (walk node nil)))
        (cond ((null pieces) nil)
              ((null (rest pieces)) (first pieces))
              (t (apply #'seq pieces)))))))

;;; ---------------------------------------------------------------------------
;;; Public protocol + copy adapter
;;; ---------------------------------------------------------------------------

(defmethod eikonal.document:inline-object-slice
    ((object formula) start-internal end-internal)
  (let* ((node (formula-node object))
         (leaves (formula-content-leaf-paths node)))
    (multiple-value-bind (start-path start-offset start-p)
        (%formula-slice-boundary object node start-internal leaves)
      (multiple-value-bind (end-path end-offset end-p)
          (%formula-slice-boundary object node end-internal leaves)
        (when (and start-p end-p
                   (%formula-slice-boundary<
                    end-path end-offset start-path start-offset))
          (%formula-slice-fail
           object start-internal end-internal
           "start 在 end 之后"))
        (let* ((selected
                 (%formula-slice-leaves node leaves
                                        start-path start-offset start-p
                                        end-path end-offset end-p))
               (text
                 (%formula-slice-text node leaves
                                      start-path start-offset start-p
                                      end-path end-offset end-p)))
          (cond
            ((and (not start-p) (not end-p))
             ;; The whole object is a slice too; the caller still gets a fresh
             ;; value rather than the document's object.
             (values (list (%formula-slice-make-formula object node)) text))
            ((null selected)
             (values nil text))
            ((or (and start-p (not end-p))
                 (and (not start-p) end-p))
             (let ((formula (%formula-slice-retain-open
                             object node leaves
                             start-path start-offset
                             end-path end-offset
                             (not start-p))))
               (values (list formula) text)))
            (t
             (let ((value (%formula-slice-group-selection
                           node leaves selected)))
               (if (null value)
                   (values nil text)
                   (values (list (%formula-slice-make-formula
                                  object value))
                           text))))))))))

(defun formula-copy-value-for-internal (object start end)
  "The kill-ring value for INTERNAL coordinates START..END on OBJECT.

This is the copy adapter over INLINE-OBJECT-SLICE.  TEXT wins when the slice is
a character range; a structural slice returns one fresh formula object; an
empty valid slice returns an empty string; unsupported coordinates keep the
historical NIL/whole-node fallback."
  (handler-case
      (multiple-value-bind (objects text)
          (eikonal.document:inline-object-slice object start end)
        (cond
          ((stringp text) text)
          ((null objects) "")
          ((null (rest objects))
           (%formula-slice-copy-formula object
                                        (formula-node (first objects))))
          (t nil)))
    (eikonal.document:inline-object-slice-unsupported () nil)))

(defmethod api:inline-object-copy-object ((object formula)
                                           &optional internal-start internal-end)
  "A copy value for OBJECT's selection, or NIL.

Without internal coordinates it uses the current view's structural selection.
With them, document selection clipping follows EIKONAL.DOCUMENT:INLINE-OBJECT-SLICE;
the public return contract stays STRING / one fresh object / NIL."
  (if (or internal-start internal-end)
      (formula-copy-value-for-internal object internal-start internal-end)
      (formula-selection-copy-value (current-formula-edit-state) object)))
