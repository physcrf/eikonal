;;; definition.lisp --- in-image definition snapshots for the SE1.6 fast loop.

(in-package #:eikonal.selfmod)

(defstruct (definition-snapshot
             (:constructor %make-definition-snapshot
                 (&key name bound-p function setf-bound-p setf-function
                       generic-p methods taken-at))
             (:copier nil))
  "Saved definition state for one symbol.  FUNCTION is the actual function or
generic-function object; METHODS are the generic's method objects at snapshot
time.  This is an in-memory rollback point, not a serialized file."
  name
  bound-p
  function
  setf-bound-p
  setf-function
  generic-p
  methods
  taken-at)

(defun selfmod-definition-snapshot-p (object)
  (definition-snapshot-p object))

(defun selfmod-definition-snapshot-name (snapshot)
  (definition-snapshot-name snapshot))

(defun selfmod-definition-coverage (kind)
  "What SELFMOD-SNAPSHOT-DEFINITION covers for one top-level form KIND.

The snapshot restores `fdefinition', the `(setf name)' function and a
generic function's method objects.  That covers :DEFUN/:DEFGENERIC/:DEFMETHOD
at the definition level (not a semantic rollback of callers already compiled
or inlined); :DEFMACRO is partial because compiled callers keep the old
expansion; every other top-level operator (variables, classes, conditions,
packages, commands, modes, registries, ...) is :NONE.  Repair/rollback output
must use this distinction instead of calling a source restore a full restore."
  (case (and kind
             (intern (string-upcase (string kind)) :keyword))
    ((:defun :defgeneric :defmethod) :function)
    (:defmacro :partial)
    (t :none)))

(defun %definition-symbol (designator package)
  (cond
    ((symbolp designator) designator)
    ((stringp designator)
     (let* ((raw (string-upcase designator))
            (colon (position #\: raw :from-end t)))
       (if colon
           (let* ((package-name (subseq raw 0 colon))
                  (symbol-name (subseq raw (1+ colon)))
                  (found-package (find-package package-name)))
             (unless found-package
               (error "SELFMOD_SNAPSHOT: 没有这个包 ~a" package-name))
             (or (find-symbol symbol-name found-package)
                 (error "SELFMOD_SNAPSHOT: 包里没有符号 ~a:~a"
                        package-name symbol-name)))
           (let ((found-package (or (and (stringp package) (find-package package))
                                    *package*)))
             (multiple-value-bind (symbol status)
                 (find-symbol raw found-package)
               (if (and symbol (member status '(:external :internal)))
                   symbol
                   (error "SELFMOD_SNAPSHOT: ~a 里没有符号 ~a"
                          (package-name found-package) raw)))))))
    (t (error "SELFMOD_SNAPSHOT: 无效的符号指称 ~s" designator))))

(defun selfmod-snapshot-definition (designator &optional (package nil))
  "Capture the definition of SYMBOL (function, macro, generic + methods, setf)."
  (let* ((symbol (%definition-symbol designator package))
         (function (and (fboundp symbol) (symbol-function symbol)))
         (setf-name (list 'setf symbol))
         (setf-function (and (fboundp setf-name) (symbol-function setf-name)))
         (generic-p (and function (typep function 'generic-function)))
         (methods (and generic-p
                       ;; swallow-ok: optional method snapshot; a generic whose
                       ;; method list cannot be read is still captured as a function
                       ;; swallow-ok: definition introspection is best-effort; failure yields no snapshot or method list
                       (ignore-errors
                         (copy-list (sb-mop:generic-function-methods function))))))
    (%make-definition-snapshot
     :name symbol
     :bound-p (and (fboundp symbol) t)
     :function function
     :setf-bound-p (and (fboundp setf-name) t)
     :setf-function setf-function
     :generic-p generic-p
     :methods methods
     :taken-at (get-universal-time))))

(defun %restore-generic-methods (function saved-methods)
  (when (typep function 'generic-function)
    (let ((current (copy-list (sb-mop:generic-function-methods function))))
      (dolist (method current)
        (unless (member method saved-methods :test #'eq)
          (remove-method function method)))
      (dolist (method saved-methods)
        (unless (member method
                        (sb-mop:generic-function-methods function)
                        :test #'eq)
          (add-method function method))))))

(defun selfmod-restore-definition (snapshot)
  "Restore the definition state captured by SELFMOD-SNAPSHOT-DEFINITION.

Generic methods are removed/added by identity so a defmethod added after the
snapshot is reverted too.  Returns SNAPSHOT."
  (unless (definition-snapshot-p snapshot)
    (error "SELFMOD_SNAPSHOT: ~s 不是 definition-snapshot" snapshot))
  (let* ((name (definition-snapshot-name snapshot))
         (setf-name (list 'setf name)))
    (cond
      ((definition-snapshot-bound-p snapshot)
       (let ((saved (definition-snapshot-function snapshot)))
         (unless (eq (and (fboundp name) (symbol-function name)) saved)
           (setf (fdefinition name) saved)))
       (when (definition-snapshot-generic-p snapshot)
         (%restore-generic-methods (symbol-function name)
                                   (definition-snapshot-methods snapshot))))
      ((fboundp name)
       (fmakunbound name)))
    (cond
      ((definition-snapshot-setf-bound-p snapshot)
       (setf (fdefinition setf-name)
             (definition-snapshot-setf-function snapshot)))
      ((fboundp setf-name)
       (fmakunbound setf-name)))
    snapshot))
