;;;; identity.lisp --- 文档对象的会话身份与对象图查询（XR1 X1）。
;;;;
;;;; 引用的运行时真相是对象 identity（+ 文档图）；label 只是保存/加载时的句柄。
;;;; 默认身份放在弱 EQ 表里按需分配：任意文档对象零改动可指，对象被 GC 后 id
;;;; 永远解析不到（悬空语义正确），id 递增且永不复用。
;;;;
;;;; 需要「替换实例但仍是同一逻辑物」的类覆盖 DOCUMENT-OBJECT-IDENTITY：公式用
;;;; FORMULA-IDENTITY（跨 replace 复制），见 eikonal.math/formula.lisp。
(cl:in-package #:eikonal.document)

(defvar *document-object-identity-counter* 0
  "Monotonic source of session object ids.  Ids are not serialized and are never
reused: a dangling reference must not start pointing at a new object.")

(defvar *document-object-identities*
  (make-hash-table :test #'eq :weakness :key :synchronized t)
  "Weak EQ table OBJECT -> session id.

SBCL-only, like the rest of the project; :synchronized t is a safety net.  The
document model is single-threaded, so allocation stays a plain INCF.")

(defun next-document-object-identity ()
  (incf *document-object-identity-counter*))

(defgeneric document-object-identity (object)
  (:documentation
   "The session identity of OBJECT, allocating one on first use.

Identity is deliberately not serialized.  A class that must keep its identity
across instance replacement (a formula edit replaces the document node) answers
with a logical id instead of the default weak-table id.")
  (:method ((object t))
    (when object
      (or (gethash object *document-object-identities*)
          (setf (gethash object *document-object-identities*)
                (next-document-object-identity))))))

(defun document-object-identity-p (identity)
  "True when IDENTITY is a session object id."
  (and (integerp identity) (plusp identity)))

;;; ---------------------------------------------------------------------------
;;; Document graph queries
;;; ---------------------------------------------------------------------------

(defun %map-document-objects (document function)
  "Call FUNCTION on every referenceable object/node in DOCUMENT, in order.

FUNCTION receives (OBJECT NODE PATH).  Blocks are themselves targets (v1 uses
their :LABEL attribute); inline objects are targets through their wrapped
object.  Text and line breaks are not objects.  PATH is a vector of node
indices, the same shape DOCUMENT-NODE-AT-PATH and document positions use."
  (labels ((walk (nodes path)
             (loop for index from 0
                   for node across (coerce nodes 'vector)
                   for child-path = (concatenate 'vector path (vector index))
                   do (case (node-kind node)
                        (:block
                         (funcall function node node child-path)
                         (walk (node-children node) child-path))
                        (:inline-object
                         (funcall function (node-object node) node child-path))))))
    (walk (document-nodes document) #()))
  document)

(defgeneric document-objects (document &key type test)
  (:documentation
   "All referenceable objects/nodes of DOCUMENT, in document order.

TYPE, when given, keeps only objects of that type; TEST is an extra predicate.
Blocks are included as nodes, inline objects as the object they wrap.")
  (:method ((document document) &key type test)
    (let ((result '()))
      (%map-document-objects
       document
       (lambda (object node path)
         (declare (ignore node path))
         (when (and (or (null type) (typep object type))
                    (or (null test) (funcall test object)))
           (push object result))))
      (nreverse result))))

(defgeneric document-object-path (document object)
  (:documentation
   "The document path of OBJECT, or NIL when it is not in DOCUMENT.

A path is a vector of node indices: #(2) is the third top-level node, #(2 0) the
first child of a block at top level 2.  For an inline object the path addresses
its INLINE-OBJECT node; for a block it addresses the block itself.  NIL means
\"not present\", never \"the root\" (a document has no root object).")
  (:method ((document document) (object t))
    (let ((found nil))
      (%map-document-objects
       document
       (lambda (candidate node path)
         (declare (ignore node))
         (when (and (null found) (eq candidate object))
           (setf found path))))
      found)))

(defun document-object-present-p (document object)
  "True when OBJECT is still in DOCUMENT's node tree."
  (not (null (document-object-path document object))))

(defun document-object-by-identity (document identity)
  "The object of DOCUMENT whose session identity is IDENTITY, or NIL."
  (when (document-object-identity-p identity)
    (find-if (lambda (object)
               (eql (document-object-identity object) identity))
             (document-objects document))))

(defun document-object-path-by-identity (document identity)
  "The path of the object whose identity is IDENTITY, or NIL."
  (let ((object (document-object-by-identity document identity)))
    (and object (document-object-path document object))))
