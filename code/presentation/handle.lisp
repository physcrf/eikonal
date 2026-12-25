;;; Presentation handles: (document path revision kind).
;;;
;;; A handle is the bridge between a document node and an output record.  It is
;;; not a record and not a node: it names a path, remembers which edit epoch it
;;; was made in, and can be resolved back to the node only while that epoch is
;;; still current.  Records live in the output history and die with the frame;
;;; handles can be stored for exactly one interaction.
(cl:in-package #:eikonal.presentation)

(defstruct (presentation-handle (:constructor %make-presentation-handle))
  "A resolvable reference to one document node.

DOCUMENT is the document object, PATH is its child-index chain (a non-empty
simple-vector), REVISION is DOCUMENT-PRESENTATION-REVISION at creation time,
and KIND is the node's NODE-PRESENTATION-KIND.  PARAMETERS is a plain-data
description from NODE-PRESENTATION-PARAMETERS."
  (document nil :read-only t)
  (path #() :type simple-vector :read-only t)
  (revision 0 :type integer :read-only t)
  (kind nil :type symbol :read-only t)
  (parameters nil :read-only t))

(defun document-presentation-revision (document)
  "The token a handle stores and compares.

This is DOCUMENT-EDIT-EPOCH, not DOCUMENT-REVISION: the epoch advances the
moment an edit is recorded (before the command's transaction commits), so a
stale handle cannot survive the rest of the command that changed the document.
Undo and redo go through the same recorder and advance it again."
  (getf (eikonal.document:document-change-fingerprint document) :edit))

(defun make-presentation-handle (document path revision kind &key parameters)
  "Build a handle from the four identity parts.  PATH is copied.

Callers that want the kind fetched for them use PRESENTATION-HANDLE-AT-PATH."
  (check-type revision integer)
  (check-type kind symbol)
  (let* ((path (coerce (or path #()) 'simple-vector))
         (copy (copy-seq path)))
    (%make-presentation-handle :document document
                               :path copy
                               :revision revision
                               :kind kind
                               :parameters parameters)))

(defun presentation-handle-at-path (document path &key kind)
  "A handle for PATH's node, or NIL when the path or KIND does not match.

When KIND is NIL the node's own kind is used.  A non-NIL KIND must equal the
node's kind exactly; use PRESENTATION-KIND-SUBTYPE-P for accept matching."
  (let ((node (eikonal.document:document-node-at-path document path)))
    (when node
      (let ((actual (node-presentation-kind node)))
        (when (or (null kind) (eq kind actual))
          (make-presentation-handle
           document path
           (document-presentation-revision document)
           actual
           :parameters (node-presentation-parameters node)))))))

(defgeneric presentation-handle-kind-valid-p (handle node)
  (:documentation
   "HANDLE 的 KIND 是否匹配 NODE。

默认按 kind 层级判断：节点 kind 是 handle kind 的子类型就匹配（handle
`:block` 可以解析到 `:code-block` / `:heading` 节点——这正是 accept 的语义，
也是画 block presentation 时用通用 `:block` kind 的原因）。包（公式）仍可
特化，让 `formula-subexpression` handle 按 document path 解析到
inline-object 节点，具体子式路径放在 handle 参数里。")
  (:method ((handle presentation-handle) (node t))
    (or (eq (presentation-handle-kind handle)
            (node-presentation-kind node))
        (presentation-kind-subtype-p (node-presentation-kind node)
                                     (presentation-handle-kind handle)))))

(defun presentation-handle-resolve (handle)
  "The node HANDLE still names, or NIL when it is stale or malformed.

A handle is stale when the document has been edited or undone since it was
made, or when the path no longer holds a node of the same kind.  Text nodes in
particular may be replaced by an edit; never compare them by EQ instead of
using this function."
  (when (presentation-handle-p handle)
    (let ((document (presentation-handle-document handle))
          (path (presentation-handle-path handle))
          (kind (presentation-handle-kind handle)))
      (when (and document kind (plusp (length path)))
        (let ((node (eikonal.document:document-node-at-path document path)))
          (when (and node
                     (= (presentation-handle-revision handle)
                        (document-presentation-revision document))
                     (presentation-handle-kind-valid-p handle node))
            node))))))

(defun presentation-handle-valid-p (handle)
  "True when PRESENTATION-HANDLE-RESOLVE would answer a node."
  (not (null (presentation-handle-resolve handle))))
