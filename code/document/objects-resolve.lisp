;;; inline resolver、对象 details/link-target/plain-text。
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
hyperlink 包，具体类由 eikonal.hyperlink 特化。")
  (:method ((object t)) nil))

(defgeneric document-object-plain-text (object)
  (:documentation
   "The textual projection of a document OBJECT (no characters for most objects).
Extensions specialise it: a link contributes its label, a foreign object its
placeholder label.  NODE-PLAIN-TEXT uses it for inline-object nodes.")
  (:method ((object t))
    (declare (ignore object))
    ""))

(defgeneric document-object-display-text (object)
  (:documentation
   "How OBJECT is shown to a reader: the display projection.

`DOCUMENT-OBJECT-PLAIN-TEXT' is content text (what the document *is*); a formula
contributes no characters, while its display text is `$…$`/`\\[…\\]` (or the
placeholder label).  Search highlights whole objects; export/TOC headings use
this instead of the content projection.  Default: same as plain text (links,
rich text and placeholders show their content).
")
  (:method ((object t))
    (document-object-plain-text object)))

(defmethod document-object-plain-text ((object placeholder-object))
  "The plain-text projection of a placeholder is the source form (EF1 §3.4)."
  (or (placeholder-object-source object)
      (format nil "[placeholder: ~a]" (placeholder-object-name object))))

(defmethod document-object-details ((object placeholder-object)
                                   &key &allow-other-keys)
  "What --describe / clicks get for a placeholder: kind, condition and form."
  (list :placeholder-kind (placeholder-object-kind object)
        :placeholder-provider (placeholder-provider object)
        :placeholder-source (placeholder-object-source object)
        :placeholder-condition (and (placeholder-object-condition object)
                                    (princ-to-string
                                     (placeholder-object-condition object)))
        :placeholder-form (placeholder-object-form object)))

(defmethod node-plain-text ((node inline-object))
  "An inline object's content text (CM3 T5): usually empty.

A formula/image contributes no characters to the document's content text; its
readable `$…$`/alt projection lives in `DOCUMENT-OBJECT-DISPLAY-TEXT`.
"
  (document-object-plain-text (node-object node)))
