;;; The kind table: document kinds -> CLIM presentation-type symbols.
;;;
;;; We keep this here rather than in the editor glue so a package can register a
;;; new node kind without loading the GUI: only the symbol is stored.  The CLIM
;;; presentation type itself is defined by whoever loads the GUI
;;; (EIKONAL.EDITOR.BASE for the six defaults).
(cl:in-package #:eikonal.presentation)

(defstruct (presentation-kind (:constructor %make-presentation-kind)
                              (:conc-name presentation-kind-row-)
                              (:predicate nil))
  "One row of the kind table.

KIND is the keyword EIKONAL.PRESENTATION:NODE-PRESENTATION-KIND answers; TYPE is
the CLIM presentation-type symbol the editor records, and SUPERTYPE is the outer
kind a pending accept can also match (HEADING and TABLE-CELL are BLOCKs)."
  (kind nil :type symbol :read-only t)
  (type nil :type symbol :read-only t)
  (supertype nil :type (or null symbol) :read-only t)
  ;; 对象内部 kind（公式子式/算子）：document 路径只到 inline-object，具体子式靠
  ;; handle 的 :INTERNAL-PATH 参数。ACCEPT 的点击路径要按对象盒找，而不是按
  ;; document 路径前缀找。
  (object-internal nil :read-only t)
  (documentation nil :read-only t))

(defvar *presentation-kinds* (make-hash-table :test #'eq)
  "KIND keyword -> PRESENTATION-KIND.  Never cleared at runtime; packages add rows.")

(defun presentation-kind-p (kind)
  "True when KIND is a registered kind keyword."
  (and (symbolp kind) (not (null (gethash kind *presentation-kinds*)))))

(defun presentation-kind (kind)
  "The PRESENTATION-KIND row for KIND, or NIL."
  (and (symbolp kind) (gethash kind *presentation-kinds*)))

(defun presentation-kind-type (kind)
  "The CLIM presentation-type symbol KIND records as, or NIL."
  (let ((row (presentation-kind kind)))
    (and row (presentation-kind-row-type row))))

(defun presentation-kind-supertype (kind)
  "The immediately outer kind, or NIL for DOCUMENT-NODE."
  (let ((row (presentation-kind kind)))
    (and row (presentation-kind-row-supertype row))))

(defun presentation-kind-subtype-p (kind supertype)
  "True when every node of KIND is also a SUPERtype.

This is the accept-side hierarchy; it is deliberately independent of CLIM's
own PRESENTATION-SUBTYPEP so a headless audit can test it."
  (loop for current = kind then (presentation-kind-supertype current)
        while current
        thereis (eq current supertype)))

(defun presentation-kind-name (kind)
  "A lower-case human label for KIND (the name EIKONAL.PRESENTATION.TYPES has)."
  (let ((type (presentation-kind-type kind)))
    (string-downcase (if type (symbol-name type) (symbol-name kind)))))

(defun register-presentation-kind (kind type &key supertype object-internal documentation)
  "Register KIND -> TYPE (a presentation-type symbol), replacing an old row.

SUPERTYPE is another kind this one is a subtype of; it must already be
registered unless it is DOCUMENT-NODE.  Packages call this when they add a node
kind (a future FORMULA kind, say) and define the CLIM type themselves.  Return
the previous row, if any."
  (check-type kind symbol)
  (check-type type symbol)
  (when (and supertype (not (eq supertype :document-node))
             (not (presentation-kind-p supertype)))
    (error "登记 presentation kind ~s 时，父 kind ~s 还没登记。" kind supertype))
  (let ((old (gethash kind *presentation-kinds*)))
    (when (eq kind :document-node)
      (setf supertype nil))
    (setf (gethash kind *presentation-kinds*)
          (%make-presentation-kind :kind kind :type type
                                   :supertype supertype
                                   :object-internal object-internal
                                   :documentation documentation))
    old))

(defun unregister-presentation-kind (kind)
  "Remove KIND from the table; return true when a row was removed.

The default six kinds are load-time registrations, not a lock: a test or a
reload may remove one.  Callers that remove a kind with children are on their
own -- the hierarchy is small and intentionally not a graph."
  (let ((present (nth-value 1 (gethash kind *presentation-kinds*))))
    (remhash kind *presentation-kinds*)
    present))

(defun presentation-kind-object-internal-p (kind)
  "KIND 是对象内部子式（公式子式/算子）吗？"
  (let ((row (presentation-kind kind)))
    (and row (presentation-kind-row-object-internal row) t)))

(defun presentation-type-for-kind (kind)
  "The presentation-type symbol KIND records as, or NIL when unregistered."
  (presentation-kind-type kind))

(defun presentation-kind-for-type (type)
  "The kind named by TYPE, or NIL.

TYPE may be a CLIM presentation-type symbol, a keyword, or CL:BLOCK the way
DEFINE-USER-COMMAND writes `(block 'block ...)`.  Matching is by symbol name,
case-insensitively: the type symbol lives in the presentation-type package, in
EIKONAL.EDITOR.BASE, or is CL:BLOCK; all three spell BLOCK."
  (when (symbolp type)
    (let ((name (string-upcase (symbol-name type))))
      (loop for kind being the hash-keys of *presentation-kinds*
              using (hash-value row)
            when (string= name (symbol-name (presentation-kind-row-type row)))
              return kind))))
