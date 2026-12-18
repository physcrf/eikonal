;;; Registering provider-owned generated block kinds (DE1.4/EX1).
;;;
;;; Built-in generated blocks (TOC, title-page, lists, label index,
;;; bibliography) remain core-owned.  A provider can register its own generated
;;; block kind and generator; the document update/save paths use the same
;;; distinction as the built-ins without naming the provider.

(cl:in-package #:eikonal.eikon)

(defparameter +eikon-builtin-generated-block-kinds+
  '(:toc :title-page :list-of-figures :list-of-tables :label-index
    :bibliography)
  "Generated block kinds owned by the eikonal core.")

(defvar *eikon-generated-block-generators* (make-hash-table :test #'eq)
  "Map generated block kind to a provider generator (DOCUMENT BLOCK -> children).")

(defun %eikon-generated-block-kind (kind)
  (if (keywordp kind)
      kind
      (intern (string-upcase (string kind)) :keyword)))

(defun %eikon-generated-block-callable (function)
  (cond
    ((functionp function) function)
    ((and (symbolp function) (fboundp function))
     (symbol-function function))
    (t (error "Generated block generator is not callable: ~s" function))))

(defun register-eikon-generated-block (kind generator)
  "Register GENERATOR for generated block KIND.

GENERATOR is called as (GENERATOR DOCUMENT BLOCK) and returns the generated
children; KIND may be a keyword or symbol.  Registration only affects block
kinds not already handled by the built-in generated-block cases."
  (let ((callable (%eikon-generated-block-callable generator)))
    (setf (gethash (%eikon-generated-block-kind kind)
                   *eikon-generated-block-generators*)
          callable)
    callable))

(defun unregister-eikon-generated-block (kind)
  "Remove KIND's generated-block generator; return true when one existed."
  (let ((key (%eikon-generated-block-kind kind)))
    (prog1 (not (null (gethash key *eikon-generated-block-generators*)))
      (remhash key *eikon-generated-block-generators*))))

(defun find-eikon-generated-block (kind)
  "The provider generator for generated block KIND, or NIL."
  (gethash (%eikon-generated-block-kind kind)
           *eikon-generated-block-generators*))

(defun eikon-generated-block-kind-p (kind)
  "True when KIND is a built-in or provider-registered generated block kind."
  (let ((kind (%eikon-generated-block-kind kind)))
    (or (member kind +eikon-builtin-generated-block-kinds+ :test #'eq)
        (not (null (find-eikon-generated-block kind))))))
