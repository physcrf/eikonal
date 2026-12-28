;;; Tree-level range staging for explicit INLINE-OBJECT coordinates.
;;;
;;; The document layer owns the object protocol and the endpoint staging; tree
;;; code calls it before deciding same-block vs cross-container.  The one
;;; tree-specific step is normalizing a start that landed on a following block
;;; node back to that block's content, where the existing same-container plan
;;; can own it (IO1 §4).
(cl:in-package #:eikonal.base)

(defun %path-prefix-p (prefix path)
  (and (<= (length prefix) (length path))
       (equalp prefix (subseq path 0 (length prefix)))))

(defun %tree-normalize-block-start (document range)
  "If RANGE starts on a block and ends inside it, start at the block's content."
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range))
         (start-path (doc:document-position-path start))
         (end-path (doc:document-position-path end))
         (node (doc:document-node-at-path document start-path)))
    (if (and node
             (eq (doc:node-kind node) :block)
             (> (length end-path) (length start-path))
             (%path-prefix-p start-path end-path))
        (let ((inner (doc:document-gap-next document start)))
          (if inner
              (doc:make-document-range inner end)
              range))
        range)))

(defun %tree-resolve-internal-range (document range)
  "Stage internal endpoints and normalize the resulting range for the tree plan.

No internal endpoint means the range is returned untouched.  Everything else is
+delegated to EIKONAL.DOCUMENT:DOCUMENT-RESOLVE-INTERNAL-RANGE so direct document
+edits and tree plans share one slicing/staging rule."
  (let* ((start (doc:document-range-start range))
         (end (doc:document-range-end range)))
    (if (or (doc:document-position-internal start)
            (doc:document-position-internal end))
        (%tree-normalize-block-start
         document
         (doc:document-resolve-internal-range document range))
        range)))
