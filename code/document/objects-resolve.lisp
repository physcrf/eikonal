;;; inline resolver、对象 details/link-target/plain-text 与 MAKE-LINK。
;;; 内置对象与 kind 词汇表见 OBJECTS.LISP。
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; Inline resolvers (the core side of the extension protocol)
;;; ---------------------------------------------------------------------------
;;;
;;; A package turns Markdown/image/formula payloads into its own objects by
;;; registering a function here; the core and markdown never name the package.
;;; The context carries the per-call environment (the anchor directory a
;;; relative image path resolves against, and room for a source/mode a consumer
;;; may need).  Registration is data only and is undone at package teardown.

(defstruct (inline-resolver-context
             (:constructor make-inline-resolver-context
                 (&key base-directory source mode)))
  (base-directory nil)
  (source nil)
  (mode nil))

(defvar *inline-resolvers* (make-hash-table :test #'eq)
  "Kind keyword -> resolver function (PAYLOAD CONTEXT).")

(defun register-inline-resolver (kind function)
  "Register FUNCTION for inline KIND (:math, :image, :link, ...); answers KIND.
A later registration for the same kind replaces the earlier one."
  (check-type kind keyword)
  (check-type function function)
  (setf (gethash kind *inline-resolvers*) function)
  kind)

(defun unregister-inline-resolver (kind)
  "Forget KIND's resolver; true when one was registered."
  (remhash kind *inline-resolvers*))

(defun inline-resolver (kind)
  "The function registered for inline KIND, or NIL."
  (gethash kind *inline-resolvers*))

(defun call-inline-resolver (kind payload context)
  "Call KIND's resolver on PAYLOAD with CONTEXT; NIL when none is registered."
  (let ((resolver (gethash kind *inline-resolvers*)))
    (and resolver (funcall resolver payload context))))

;;; ---------------------------------------------------------------------------
;;; Object details for the platform/query layer
;;; ---------------------------------------------------------------------------

(defgeneric document-object-details (object &key &allow-other-keys)
  (:documentation
   "Plugin-specific details for OBJECT, for platform node summaries.
The core answers NIL; a package specialises this for its own object class.")
  (:method ((object t) &key &allow-other-keys)
    (declare (ignore object))
    nil))

;;; ---------------------------------------------------------------------------
;;; Plain text of an inline object
;;; ---------------------------------------------------------------------------
;;;
;;; The document protocol's NODE-PLAIN-TEXT answers "" for an inline object; an
;;; extension that has a readable projection (a link's label, a missing form's
;;; placeholder label) specialises this instead, so the core never has to know
;;; the concrete classes.

(defgeneric document-object-link-target (object)
  (:documentation
   "OBJECT 作为链接时的可打开目标（URL/字符串）；不是链接就给 NIL。核心不知道
link 包，具体类由 eikonal.link 特化。")
  (:method ((object t)) nil))

(defgeneric document-object-plain-text (object)
  (:documentation
   "The textual projection of a document OBJECT (no characters for most objects).
Extensions specialise it: a link contributes its label, a foreign object its
placeholder label.  NODE-PLAIN-TEXT uses it for inline-object nodes.")
  (:method ((object t))
    (declare (ignore object))
    ""))

(defmethod document-object-plain-text ((object foreign-object))
  (format nil "[missing: ~a]" (foreign-object-name object)))

(defmethod node-plain-text ((node inline-object))
  "An inline object's own textual projection; empty unless it has one."
  (document-object-plain-text (node-object node)))

;;; ---------------------------------------------------------------------------
;;; Compatibility entry for the old built-in link constructor
;;; ---------------------------------------------------------------------------
;;;
;;; LINK-OBJECT moved to eikonal.link.  Old `.eik` pages and old callers still say
;;; (eikonal.document:make-link ...), so the name stays here and forwards to the
;;; package when it is loaded.  Without it the callers get a sentence instead of
;;; an undefined-function error.
;;;
;;; Reading a page does not rely on this: LOAD-DOCUMENT-FROM-STREAM recognises the
;;; migrated constructor name and turns the form into a :FOREIGN object before
;;; EVAL, so the original text is preserved.  This entry is for live callers.

(defun make-link (label url &key title)
  "Compatibility entry for the link constructor that now lives in eikonal.link.

With the link package loaded this forwards to EIKONAL.LINK:MAKE-LINK.  Without it
it signals an error telling the caller to load the package; reading an old `.eik`
page does not call this (the page keeps the form as a :FOREIGN object instead)."
  (let* ((package (find-package "EIKONAL.LINK"))
         (symbol (and package (find-symbol "MAKE-LINK" package))))
    (unless (and symbol (fboundp symbol))
      (error "链接对象现在由 eikonal.link 提供：请先加载 link 包（旧 .eik 里的 ~
              (eikonal.document:make-link ...) 形式会原样保留为缺包占位对象）。"))
    (funcall symbol label url :title title)))
