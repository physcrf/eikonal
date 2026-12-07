;;; SIMPLE-DOCUMENT: a concrete document that owns a vector of nodes.
;;;
;;; It is both the protocol's reference implementation and the storage class
;;; the editor actually uses: TEXT-DOCUMENT (and therefore TEXT-BUFFER) and the
;;; tree documents are subclasses.  A caller that only wants a sequence in
;;; memory (a help page, a chat transcript, a fragment assembled elsewhere) can
;;; build one directly.
;;;
;;; Node insertion and deletion accept any gap the protocol allows, including
;;; one inside a text run: the run is sliced into prefix/suffix and the
;;; annotations are remapped with the run-aware rule (see
;;; SIMPLE-DOCUMENT-EDIT.LISP).  Empty text runs are dropped when a document
;;; is built: a run with no characters has no gap inside it, and every position
;;; has to be a gap.
(cl:in-package #:eikonal.document)

(defclass simple-document (document)
  ((%nodes :initarg :nodes :initform #() :accessor %simple-nodes)
   (%annotations :initarg :annotations :initform '() :accessor document-annotations)
   (%revision :initform 0 :accessor document-revision)
   (%listeners :initform '() :accessor %listeners)
   ;; Committed transactions, newest first (see UNDO.LISP).
   (%undo-stack :initform '() :accessor %simple-undo-stack)
   (%redo-stack :initform '() :accessor %simple-redo-stack))
  (:documentation
   "A document held directly in memory: a vector of nodes plus annotations and
change listeners."))

(defmethod print-object ((document simple-document) stream)
  (print-unreadable-object (document stream :type t)
    (format stream "~d node~:p, ~d annotation~:p"
            (length (%simple-nodes document))
            (length (document-annotations document)))))

(defun normalize-document-nodes (nodes)
  "Drop empty text runs from NODES; every remaining node is a real element of
the sequence, so a position with offset 0 always has an interior to point into.
NODES may be any sequence; the answer is a list."
  (remove-if (lambda (node)
               (and (typep node 'text-run)
                    (zerop (length (node-text node)))))
             (coerce nodes 'list)))

(defmethod initialize-instance :after ((document simple-document) &key &allow-other-keys)
  "Enforce the node invariant for every constructed document, including
subclasses such as TREE-DOCUMENT and the `.eikon` document that build themselves
with MAKE-INSTANCE.  A document is never allowed to hold an empty text run: it
would be a node with no gap inside it."
  (setf (%simple-nodes document)
        (coerce (normalize-document-nodes (%simple-nodes document)) 'vector)))

(defun make-simple-document (&key nodes annotations)
  "A SIMPLE-DOCUMENT over NODES, with ANNOTATIONS (newest first).  Empty text
runs are dropped by the constructor invariant."
  (make-instance 'simple-document
                 :nodes nodes
                 :annotations (coerce annotations 'list)))

;;; ---------------------------------------------------------------------------
;;; Content snapshots (transaction rollback / failed undo)
;;;
;;; Neither the node vector nor the annotation/decorations list is mutated in
;;; place: every edit installs a fresh object.  A snapshot is therefore two
;;; references, and restoring it is O(1).  This is what makes rollback
;;; independent of the edit log: an error between the splice and
;;; DOCUMENT-NOTE-EDIT still leaves a restorable snapshot.
;;; ---------------------------------------------------------------------------

(defmethod document-content-snapshot ((document simple-document))
  (cons (%simple-nodes document) (document-change-state document)))

(defmethod restore-document-content ((document simple-document) snapshot)
  (setf (%simple-nodes document) (car snapshot))
  (setf (document-change-state document) (cdr snapshot))
  document)

(defun document-from-elements (elements)
  "A SIMPLE-DOCUMENT built from `.eikon` page elements: strings are text runs,
:LINE is a line break and everything else is an inline object."
  (make-simple-document :nodes (mapcar #'make-node-from-element elements)))

(defun make-text-document (text)
  "A SIMPLE-DOCUMENT holding TEXT: one text run per non-empty line, with a line
break node between lines.  TEXT with a trailing newline ends with a line break;
the empty line after it contributes no node, because an empty run has no
interior and positions address gaps."
  (let ((nodes '())
        (start 0)
        (text-length (length text)))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (let ((line (subseq text start (or newline text-length))))
          (when (plusp (length line))
            (push (make-text-run line) nodes)))
        (if newline
            (progn
              (push (make-line-break) nodes)
              (setf start (1+ newline)))
            (return))))
    (make-simple-document :nodes (nreverse nodes))))

;;; ---------------------------------------------------------------------------
;;; Reading
;;; ---------------------------------------------------------------------------

(defmethod document-node-count ((document simple-document))
  (length (%simple-nodes document)))

(defmethod document-node-at ((document simple-document) index)
  (unless (<= 0 index (1- (length (%simple-nodes document))))
    (error 'document-boundary-error :document document
                                    :position (make-document-position index 0)))
  (aref (%simple-nodes document) index))

(defmethod document-nodes ((document simple-document) &key start end)
  (coerce (subseq (%simple-nodes document) (or start 0) (or end (length (%simple-nodes document))))
          'list))

(defmethod document-plain-text ((document simple-document))
  (with-output-to-string (stream)
    (loop for node across (%simple-nodes document)
          do (write-string (node-plain-text node) stream))))

(defmethod document-character-count ((document simple-document))
  (loop for node across (%simple-nodes document)
        sum (length (node-plain-text node))))

;;; ---------------------------------------------------------------------------
;;; Annotations
;;; ---------------------------------------------------------------------------

(defun %position-in-document-bounds-p (document position)
  "True when POSITION addresses a gap of DOCUMENT.

Only root positions are checked here.  A nested path addresses a block interior;
its index/offset are relative to that interior, not to the top-level node, so
applying the root rule would reject every block annotation (2026-11-29).  Path
construction is responsible for the nested case.

OFFSET may equal the text run's length to keep existing annotations (whose end
is naturally \"after the last character of the run\") working; node edits still
fold that spelling onto the next node in %EDIT-POSITION.  A non-text node only
accepts offset 0, and the end gap (index = node count) only accepts offset 0."
  (let ((path (document-position-path position)))
    (if (> (length path) 1)
        t
        (let ((index (document-position-index position))
              (offset (document-position-offset position))
              (count (document-node-count document)))
          (and (integerp index) (integerp offset)
               (<= 0 index count) (<= 0 offset)
               (if (= index count)
                   (zerop offset)
                   (let ((node (document-node-at document index)))
                     (if (typep node 'text-run)
                         (<= offset (length (node-text node)))
                         (zerop offset)))))))))

(defun check-annotation-span (document annotation)
  "Signal a boundary error unless ANNOTATION covers content of DOCUMENT.

Zero-length spans are rejected: an annotation is a half-open [START, END)
interval, and a span whose endpoints coincide would have no meaning (and would
turn into a reversed interval when an edit maps its endpoints differently).
Both endpoints must also be inside DOCUMENT (2026-11-29 LR2.5): before this,
an annotation at (99, 5)..(120, 0) was accepted and only failed later during
layout, far away from the call that produced it."
  (let ((start (annotation-start annotation))
        (end (annotation-end annotation)))
    (unless (and start end (position< start end))
      (error 'document-boundary-error :document document :position start))
    ;; D3：与 DOCUMENT-INSERT / DOCUMENT-FRAGMENT 同一决定——document 原语只接受
    ;; 根级位置；块内编辑由会话层克隆祖先链完成，注解不跨进块内。
    (unless (and (= 1 (length (document-position-path start)))
                 (= 1 (length (document-position-path end))))
      (error 'document-boundary-error :document document :position start))
    (unless (%position-in-document-bounds-p document start)
      (error 'document-boundary-error :document document :position start))
    (unless (%position-in-document-bounds-p document end)
      (error 'document-boundary-error :document document :position end))))

(defmethod document-add-annotation ((document simple-document) annotation)
  "Add ANNOTATION to DOCUMENT, newest first.  The write is one transaction (one
revision bump, one listener call, one undo step) even when the caller did not
open one, like the node edits.  A zero-length span is a boundary error."
  (check-annotation-span document annotation)
  (with-document-edit (document)
    (push annotation (document-annotations document))
    document))

(defmethod document-clear-annotations ((document simple-document))
  "Remove every annotation of DOCUMENT as one transaction.  Clearing an already
empty annotation list is a no-op: it records no revision and no undo step."
  (with-document-edit (document)
    (setf (document-annotations document) '())
    document))

;;; ---------------------------------------------------------------------------
;;; Change listeners
;;; ---------------------------------------------------------------------------

(defmethod document-add-change-listener ((document simple-document) function)
  (pushnew function (%listeners document) :test #'eq)
  document)

(defmethod document-remove-change-listener ((document simple-document) function)
  (setf (%listeners document) (remove function (%listeners document) :test #'eq))
  document)

;;; ---------------------------------------------------------------------------
;;; Editing
;;; ---------------------------------------------------------------------------

(defun check-node-boundary (document position)
  "Signal a boundary error unless POSITION is a whole-node boundary of DOCUMENT,
then answer its node index."
  (let ((index (document-position-index position))
        (offset (document-position-offset position)))
    (unless (and (<= 0 index (length (%simple-nodes document)))
                 (zerop offset))
      (error 'document-boundary-error :document document :position position))
    index))

(defgeneric document-annotations-projection-p (document)
  (:documentation
   "True when DOCUMENT-ANNOTATIONS is computed from another store.

TEXT-BUFFER computes annotations from decorations; its %ANNOTATIONS slot is not
the truth.  MAP-DOCUMENT-ANNOTATIONS must not write that slot for such a
document (the decorations are mapped by the buffer's own edit path instead).")
  (:method ((document t))
    nil))

(defun map-document-annotations (document function)
  "Rebuild DOCUMENT's annotation list through FUNCTION, dropping the NILs.
The list keeps its newest-first order.

**直接读写 %ANNOTATIONS 槽**，不走 DOCUMENT-ANNOTATIONS 访问器：访问器在子类上可以是
投影（TEXT-BUFFER 的 decorations → annotations），而这里是在一次节点替换的中间调用的，
投影依赖的节点/行索引此刻可能已经过期。投影语义只属于读侧。

投影文档（DOCUMENT-ANNOTATIONS-PROJECTION-P）不写这个槽：它的 decorations 由自己的
编辑路径平移，写了只会留下一个没人读的旧列表。"
  (unless (document-annotations-projection-p document)
    (setf (slot-value document '%annotations)
          (loop for annotation in (slot-value document '%annotations)
                for mapped = (funcall function annotation)
                when mapped
                  collect mapped))))

;;; ---------------------------------------------------------------------------
;;; The edit primitives
;;;
;;; These do the vector splice and the annotation arithmetic, and nothing else:
;;; no revision bump, no listener call, no history.  The public methods below
;;; wrap them in a transaction and record an edit; UNDO.LISP applies them with
;;; the direction reversed.
;;; ---------------------------------------------------------------------------

(declaim (inline %splice-node-vector)
         (ftype (function (vector fixnum fixnum vector) vector)
                %splice-node-vector))
(defun %splice-node-vector (old start end nodes)
  "A fresh vector: OLD[0..START) + NODES + OLD[END..).

Allocates once and copies three ranges; the old code built two SUBSEQs and then
CONCATENATEd them, which allocated the same bytes twice.  The result is a new
vector, so content snapshots (transaction rollback) still see the old one."
  (let* ((old-count (length old))
         (node-count (length nodes))
         (new-count (+ (- old-count (- end start)) node-count))
         (new (make-array new-count)))
    (replace new old :start1 0 :end1 start :start2 0 :end2 start)
    (replace new nodes :start1 start :end1 (+ start node-count))
    (replace new old :start1 (+ start node-count) :end1 new-count
             :start2 end :end2 old-count)
    new))

(defun %simple-insert-at (document index nodes)
  "Insert the vector NODES before node INDEX.  Answers nothing useful; the
caller (or the undo layer) knows what it inserted."
  (let ((old (%simple-nodes document)))
    (setf (%simple-nodes document)
          (%splice-node-vector old index index nodes))
    (map-document-annotations
     document
     (lambda (annotation)
       (map-annotation-after-insertion annotation
                                       (make-document-position index 0)
                                       (length nodes))))
    index))

(defun %simple-delete-at (document start end)
  "Delete nodes START .. END (end exclusive) and answer them as a vector."
  (let* ((old (%simple-nodes document))
         (removed (subseq old start end)))
    (setf (%simple-nodes document)
          (%splice-node-vector old start end #()))
    (map-document-annotations
     document
     (lambda (annotation)
       (map-annotation-after-deletion
        annotation
        (make-document-range (make-document-position start 0)
                             (make-document-position end 0)))))
    removed))

(defmethod document-swap-node ((document simple-document) index node
                                 &key remap-annotations)
  "Replace the top-level node at INDEX, keeping annotations untouched.

The edit is recorded as a :REPLACE so undo restores the old node; annotations
are not mapped (their positions are usually still valid because the path does
not change), which is exactly why this exists for block rebuilds.
"
  (let ((old (aref (%simple-nodes document) index)))
    (with-document-edit (document)
      (%simple-splice-at document index (1+ index) (vector node))
      (document-note-edit
       document
       (make-document-edit :kind :replace
                           :start index :end (1+ index)
                           :nodes (list node)
                           :removed (list old)))
      (when remap-annotations
        (document-remap-annotations document remap-annotations)))
    (make-document-position index 0)))

(defun sync-document-nodes (document nodes)
  "Make DOCUMENT hold NODES, replacing only the non-EQ head/tail difference.

Used by projections that rebuild a node list each frame (chat): unchanged nodes are
reused objects, so the common EQ prefix stays in place and the layout paragraph cache
can be reused.  Returns DOCUMENT."
  (flet ((sync ()
           (let* ((old (document-nodes document))
                  (old-count (length old))
                  (prefix 0))
             (loop for a in old
                   for b in nodes
                   while (eq a b)
                   do (incf prefix))
             (let ((suffix (nthcdr prefix nodes)))
               (when (or (< prefix old-count) suffix)
                 (when (< prefix old-count)
                   (document-delete
                    document
                    (make-document-range
                     (make-document-position prefix 0)
                     (make-document-position old-count 0))))
                 (when suffix
                   (document-insert document
                                    (make-document-position prefix 0)
                                    suffix)))))))
    ;; **A projection may coexist with a user-buffer transaction**: the chat panel
    ;; repaints while the command transaction is open on the input buffer; this
    ;; code edits the chat projection document in its own transaction, commits
    ;; it, so the cross-document nesting check never fires. Otherwise Enter
    ;; would refresh first and error out (2026-11-01: text stuck, screen blank).
    (if (and *document-transaction*
             (not (eq (document-transaction-document *document-transaction*)
                      document)))
        (call-with-document-transaction-suspended #'sync document)
        (sync)))
  ;; Synthetic projection sync, not a user edit: keep it off the undo stack.
  (setf (%simple-undo-stack document) '()
        (%simple-redo-stack document) '())
  document)
