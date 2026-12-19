;;; Provider-registered block prefixes (DE1.4).
;;;
;;; A block kind can contribute a generated first-line prefix without defining a
;;; TYPESET-BLOCK-PREFIX method on the shared EIKONAL.DOCUMENT:BLOCK class.  Two
;;; providers doing that would replace each other's :around method; the registry
;;; lets each kind keep its own prefix.

(cl:in-package #:eikonal.eikon)

(defvar *eikon-block-prefix-providers* (make-hash-table :test #'eq)
  "Map a provider block kind to a function (node context) returning a prefix.")

(defun %eikon-block-prefix-kind (kind)
  (if (keywordp kind)
      kind
      (intern (string-upcase (string kind)) :keyword)))

(defun register-eikon-block-prefix (kind function)
  "Register FUNCTION as KIND's generated block-prefix provider.

FUNCTION is called as (node context) and should return a string, a list of
inline nodes, or NIL.  The core block-prefix method handles core kinds first and
only asks the registry for kinds it does not otherwise handle."
  (check-type function function)
  (setf (gethash (%eikon-block-prefix-kind kind)
                 *eikon-block-prefix-providers*)
        function)
  function)

(defun unregister-eikon-block-prefix (kind)
  "Remove KIND's provider prefix; return true when one existed."
  (let ((key (%eikon-block-prefix-kind kind)))
    (prog1 (not (null (gethash key *eikon-block-prefix-providers*)))
      (remhash key *eikon-block-prefix-providers*))))

(defun find-eikon-block-prefix (kind)
  "KIND's registered block-prefix function, or NIL."
  (gethash (%eikon-block-prefix-kind kind) *eikon-block-prefix-providers*))
