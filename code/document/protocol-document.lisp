;;; DOCUMENT 协议：节点序列的只读面与默认写方法。
;;; 节点与位置见 PROTOCOL*.LISP。
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; The document protocol
;;; ---------------------------------------------------------------------------

(defclass document ()
  ((%edit-epoch :initform 0)
   (%object-edit-epoch :initform 0)
   ;; 顶层块/行内对象结构变了几次。纯文本 run / 换行节点的编辑不动它。
   ;; 派生编号（标题/公式号）依赖的就是这层结构；排版缓存靠它判断能否复用。
   (%structure-epoch :initform 0)
   ;; 行内对象节点（EQ）-> 该对象的原地编辑计数。按节点而不是下标存：上方插入
   ;; 节点后下标会移，节点身份不会。
   (%object-edit-revisions :initform (make-hash-table :test #'eq :weakness :key)))
  (:documentation
   "Base class for a sequence that owns its nodes and can be edited through the
protocol.  TEXT-BUFFER is one of these; a read-only projection may answer only
the read half without being a DOCUMENT."))

(defgeneric document-pathname (document)
  (:documentation
   "DOCUMENT 背后的文件/目录路径；没有路径（builder 页面、没落过盘的缓冲区）答 NIL。")
  (:method ((document t)) nil))

(defgeneric document-display-title (document)
  (:documentation
   "A read-only title a reader/editor may show above DOCUMENT, or NIL.

   This is a presentation hint, not document content: it does not create nodes,
   cannot be edited through the document surface, and formats are free to derive
   it from their own metadata.  The default answers NIL.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-display-subtitle (document)
  (:documentation
   "A read-only subtitle shown with the document display title, or NIL.

   Like DOCUMENT-DISPLAY-TITLE this is a projection hint; it creates no nodes and
   is not part of the document's content tree.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-display-endnotes (document)
  (:documentation
   "A derived read-only endnote area for DOCUMENT, as a fresh document, or NIL.

   The result is a display projection (for example the generic continuous view's
   endnotes), not author content: it is never saved, inserted into DOCUMENT,
   edited, numbered in DOCUMENT's counters or exposed by DOCUMENT's positions.
   Providers return NIL when they have no such area.  The consumer typesets the
   returned document as a separate read-only projection.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-prepare-display (document)
  (:documentation
   "Refresh derived display caches on DOCUMENT before layout/export.

   Providers may set runtime-only display values (for example footnote numbers)
   on objects.  This must not change the document tree, revision, annotations or
   modified state; the default does nothing.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-parse (source mode)
  (:documentation "Parse SOURCE according to MODE, answering a document.")
  (:method ((source string) (mode t))
    (declare (ignore source))
    (error "No document codec for mode ~s." mode)))

(defgeneric document-serialize (document mode)
  (:documentation "Serialize DOCUMENT according to MODE, answering source text."))

(defgeneric document-node-count (document)
  (:documentation "How many nodes DOCUMENT has."))

(defgeneric document-node-at (document index)
  (:documentation "The node at INDEX, or an error when INDEX is out of range."))

(defgeneric document-nodes (document &key start end)
  (:documentation
   "The nodes of DOCUMENT from START (inclusive) to END (exclusive), as a list.
Both bounds are node indices; the whole sequence when both are NIL.")
  (:method ((document t) &key start end)
    (let ((count (document-node-count document)))
      (loop for index from (or start 0) below (or end count)
            collect (document-node-at document index)))))

(defgeneric document-node-at-path (document path)
  (:documentation
   "The node PATH addresses (a child-index chain), or NIL when PATH runs off the
tree.  `#(2)` names the same node as `(DOCUMENT-NODE-AT DOCUMENT 2)`, while
`#(2 0 1 0)` walks block -> row -> cell -> text-run.  An invalid path (index out
of range, or going deeper through a leaf) answers NIL instead of signalling:
callers usually ask whether a path still exists, e.g. after deletions.")
  (:method ((document t) path)
    (let ((node nil)
          (length (length path)))
      (dotimes (depth length node)
        (let ((index (aref path depth)))
          (setf node
                (if (zerop depth)
                    (and (< index (document-node-count document))
                         (document-node-at document index))
                    (let ((children (and node (node-children node))))
                      (and children
                           (< index (length children))
                           (nth index children)))))
          (unless node (return nil)))))))

(defun document-position-node (document position)
  "The node addressed by POSITION, or NIL for a container-tail gap.

A position is a gap, not a node: DOCUMENT-POSITION-NODE is the node the path
names when the last component addresses a child.  A tail gap (last component
equals the child count) has no such node; DOCUMENT-POSITION-OWNER names its
container instead."
  (document-node-at-path document (document-position-path position)))

(defun document-position-owner (document position)
  "Deepest node whose content contains POSITION, or NIL at document end.

Unlike DOCUMENT-POSITION-NODE, a container-tail gap is owned by that container:
the gap after its last child is still inside the container's content.  A
top-level end position has no owner.  Callers that need \"which node am I in\"
use this one helper instead of repeating butlast/last-child checks."
  (let ((path (document-position-path position)))
    (loop for depth downfrom (length path) above 0
          for node = (document-node-at-path document (subseq path 0 depth))
          when node return node
          finally (return nil))))

(defun document-position-from-path (document path &optional (offset 0))
  "The path position at PATH relative to DOCUMENT.

Signals DOCUMENT-BOUNDARY-ERROR when the path or the offset is out of range.
The **last** component may equal the child count at that level: that is the gap
after the last child (`DOCUMENT-END-POSITION` names the root one), and it only
accepts offset 0.  The rule is the single gap validator, so this constructor and
`DOCUMENT-POSITION-VALID-P' cannot drift apart (CM3 T1)."
  (let ((position (make-document-position-path path offset)))
    (unless (document-position-valid-p document position)
      (error 'document-boundary-error :document document :position position))
    position))

(defun document-rendered-text (document)
  "The whole document as a reader sees it (CM3 T5).

Same walk as `DOCUMENT-PLAIN-TEXT' but inline objects contribute their display
text; use it for search/labels, not for content laws or character counts."
  (with-output-to-string (out)
    (dotimes (index (document-node-count document))
      (write-string (node-rendered-text (document-node-at document index)) out))))

(defgeneric document-character-count (document)
  (:documentation
   "How many characters DOCUMENT's plain-text projection has.  Inline objects
project to nothing, so they add no characters.")
  (:method ((document t))
    (length (document-plain-text document))))

(defgeneric document-plain-text (document)
  (:documentation "The plain-text projection of the whole document.")
  (:method ((document t))
    (with-output-to-string (stream)
      (dolist (node (document-nodes document))
        (write-string (node-plain-text node) stream)))))

(defun document-end-position (document)
  "The gap after the last node of DOCUMENT."
  (make-document-position (document-node-count document) 0))

(defgeneric document-projection (document)
  (:documentation
   "DOCUMENT's content provenance: NIL for a source document, :BUILDER when the
document is a read-only projection of another store (a chat session's message
list, a builder page).  This is a classification, not a second content store:
the projection still derives every node from its source on demand.")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-revision (document)
  (:documentation
   "A counter that changes whenever DOCUMENT's content changes.  A cache that
remembers the revision it saw can tell whether it is stale.  Buffers answer
with their own revision counter, which ordinary edits advance too.")
  (:method ((document t))
    (declare (ignore document))
    0))

(defgeneric document-edit-epoch (document)
  (:documentation
   "A monotonic counter that every recorded edit advances **immediately**, even
before that edit's transaction commits (DOCUMENT-REVISION only moves at commit).
A cache that must see uncommitted content - a pane repainting inside the command
that is editing it - keys on this.")
  (:method ((document t))
    (declare (ignore document))
    0))

(defgeneric note-document-edit-epoch (document)
  (:documentation
   "Advance DOCUMENT's edit epoch.  Called by the edit recorder
(DOCUMENT-NOTE-EDIT) and by in-place object edits; not part of the public
editing protocol.")
  (:method ((document t))
    document))

(defmethod document-edit-epoch ((document document))
  (slot-value document '%edit-epoch))

(defmethod note-document-edit-epoch ((document document))
  (incf (slot-value document '%edit-epoch)))

(defgeneric document-structure-epoch (document)
  (:documentation
   "A monotonic counter that advances when a top-level BLOCK or INLINE-OBJECT node
is inserted, deleted or replaced.  Text-run and line-break edits leave it
unchanged.  Caches derived from heading/equation structure (numbering) key on
it; a pure text edit does not invalidate them.")
  (:method ((document t))
    (declare (ignore document))
    0))

(defgeneric note-document-structure-edit (document)
  (:documentation
   "Advance DOCUMENT's structure epoch.  Called by the node edit primitives when
the splice changes a block or inline object; not part of the public editing
protocol.")
  (:method ((document t))
    document))

(defmethod document-structure-epoch ((document document))
  (slot-value document '%structure-epoch))

(defmethod note-document-structure-edit ((document document))
  (incf (slot-value document '%structure-epoch)))


(defgeneric document-insert (document position nodes)
  (:documentation
   "Insert NODES at POSITION, which must be a node boundary, and answer the
position after the inserted nodes.")
  (:method ((document t) position nodes)
    (declare (ignore position nodes))
    (error 'document-immutable-error :document document :operation 'document-insert)))

(defgeneric document-delete (document range)
  (:documentation
   "Delete the nodes in RANGE, whose endpoints must be node boundaries, and
answer the position where they were.")
  (:method ((document t) range)
    (declare (ignore range))
    (error 'document-immutable-error :document document :operation 'document-delete)))

(defgeneric document-swap-node (document index node &key remap-annotations)
  (:documentation
   "把 DOCUMENT 顶层第 INDEX 个节点换成 NODE，**不** 走范围删除/插入。

与 `DOCUMENT-REPLACE` 的区别是注解：替换一个节点时路径/位置通常不变，注解原样
保留，不会被删除范围连带丢掉。块内编辑重建整块时用它保住块里的
`:PRESENTATION` 注解；如果这次替换改变了块内文字长度，传 REMAP-ANNOTATIONS
（一个 position 映射函数）让注解 offset 跟着走。
")
  (:method ((document t) index node &key remap-annotations)
    (declare (ignore index node remap-annotations))
    (error 'document-immutable-error :document document
                                     :operation 'document-swap-node)))

(defgeneric document-replace (document range nodes)
  (:documentation
   "Replace the nodes in RANGE with NODES, whose endpoints must be node
boundaries, and answer the position after the inserted nodes.")
  (:method ((document t) range nodes)
    (declare (ignore range nodes))
    (error 'document-immutable-error :document document :operation 'document-replace)))

(defgeneric document-annotations (document)
  (:documentation
   "The annotations of DOCUMENT, newest first, so that a later annotation wins
over an earlier one that covers the same position.")
  (:method ((document t))
    (declare (ignore document))
    '()))

(defgeneric document-add-annotation (document annotation)
  (:documentation "Add ANNOTATION to DOCUMENT, newest first, and answer DOCUMENT.")
  (:method ((document t) annotation)
    (declare (ignore annotation))
    (error 'document-immutable-error :document document :operation 'document-add-annotation)))

(defgeneric document-clear-annotations (document)
  (:documentation "Remove every annotation of DOCUMENT and answer it.")
  (:method ((document t))
    (error 'document-immutable-error :document document :operation 'document-clear-annotations)))

(defgeneric document-add-change-listener (document function)
  (:documentation
   "Call FUNCTION with DOCUMENT after every change.  Listeners are advisory:
they run after the nodes are in place and the revision has moved.")
  (:method ((document t) function)
    (declare (ignore function))
    (error 'document-immutable-error :document document
                                     :operation 'document-add-change-listener)))

(defgeneric document-remove-change-listener (document function)
  (:documentation "Stop calling FUNCTION for DOCUMENT.")
  (:method ((document t) function)
    (declare (ignore function))
    (error 'document-immutable-error :document document
                                     :operation 'document-remove-change-listener)))

;;; DOCUMENT-FRAGMENT lives in FRAGMENT.LISP: its default method is written in
;;; terms of the helpers there.
(defgeneric document-fragment (document &optional range)
  (:documentation
   "A snapshot fragment of DOCUMENT: the nodes in RANGE (the whole sequence
when RANGE is NIL), the annotations clipped to it, and their plain-text
projection."))
