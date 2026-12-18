;;; Provider-registered default cross-reference kinds (DE1.4/EX1).
;;;
;;; Built-in kinds still get their format/scope from the style's
;;; :CROSS-REFERENCES.  A provider may register a default spec for its own block
;;; kind so it can be numbered/referenced without every style having to list it;
;;; a style spec with the same kind still takes precedence.

(cl:in-package #:eikonal.eikon)

(defvar *eikon-cross-reference-kind-defaults* (make-hash-table :test #'eq)
  "Map a provider block kind to its default :CROSS-REFERENCES plist.")

(defun %eikon-cross-reference-kind (kind)
  (if (keywordp kind)
      kind
      (intern (string-upcase (string kind)) :keyword)))

(defun register-eikon-cross-reference-kind (kind &key format caption-format
                                                       (scope :document)
                                                       chapter-level
                                                       counter)
  "Register a default cross-reference spec for provider block KIND.

FORMAT/CAPTION-FORMAT/SCOPE/CHAPTER-LEVEL have the same meaning as in a style
:CROSS-REFERENCES entry.  COUNTER, when given, is a shared counter key: kinds
using the same counter increment one sequence but keep their own formats.
Returns the normalized spec list (KIND . plist)."
  (let* ((kind (%eikon-cross-reference-kind kind))
         (plist (list :format format :caption-format caption-format
                      :scope scope :chapter-level chapter-level
                      :counter (and counter
                                    (%eikon-cross-reference-kind counter)))))
    (setf (gethash kind *eikon-cross-reference-kind-defaults*) plist)
    (cons kind plist)))

(defun unregister-eikon-cross-reference-kind (kind)
  "Remove KIND's default cross-reference spec; return true when one existed."
  (let ((key (%eikon-cross-reference-kind kind)))
    (prog1 (not (null (gethash key
                               *eikon-cross-reference-kind-defaults*)))
      (remhash key *eikon-cross-reference-kind-defaults*))))

(defun find-eikon-cross-reference-kind (kind)
  "The default cross-reference plist for KIND, or NIL."
  (gethash (%eikon-cross-reference-kind kind)
           *eikon-cross-reference-kind-defaults*))

(defun eikon-effective-cross-reference-spec (style kind)
  "STYLE's spec for KIND, falling back to a provider-registered default."
  (or (and style (assoc kind (eikon-style-cross-references style)))
      (let ((plist (find-eikon-cross-reference-kind kind)))
        (and plist (cons kind plist)))))

(defun eikon-effective-cross-reference-specs (style)
  "STYLE's cross-reference specs plus provider defaults for missing kinds."
  (let* ((style-specs (and style (eikon-style-cross-references style)))
         (defaults (sort
                    (loop for kind being the hash-keys of
                          *eikon-cross-reference-kind-defaults*
                          collect (cons kind
                                        (gethash
                                         kind
                                         *eikon-cross-reference-kind-defaults*)))
                    #'string< :key (lambda (entry) (symbol-name (car entry))))))
    (append style-specs
            (remove-if (lambda (entry)
                         (assoc (car entry) style-specs :test #'eq))
                       defaults))))
