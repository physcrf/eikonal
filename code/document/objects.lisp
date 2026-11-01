;;; The built-in document objects.
;;;
;;; A document is a sequence of nodes.  Character data is TEXT-RUN; anything
;;; that occupies one box is wrapped in INLINE-OBJECT.  The object kinds that
;;; the document model itself knows about are:
;;;
;;;   :PLAIN-TEXT     TEXT-RUN
;;;   :RICH-TEXT      a run with attributes (see the rich-text extension)
;;;   :FOREIGN        a form whose package was not loaded when the page was read
;;;
;;; Math, images and links provide their own classes and register their kinds
;;; through REGISTER-DOCUMENT-OBJECT-KIND.  DOCUMENT-OBJECT-KIND is the common
;;; vocabulary that lets code ask what a thing is without depending on those
;;; packages; the core only names what it can answer by itself.
(cl:in-package #:eikonal.document)

;;; The only core marker class: rich text is part of the editor core, while
;;; formulas/images/links are concrete classes owned by their packages.
(defclass rich-text-object () ())

;;; ---------------------------------------------------------------------------
;;; Foreign objects: a page element whose constructor could not be read
;;; ---------------------------------------------------------------------------
;;;
;;; A `.eik` page is executable Lisp.  When the package a form names is not
;;; loaded, READ fails before EVAL ever runs; LOAD-DOCUMENT-FROM-STREAM keeps the
;;; form's original source text and puts a FOREIGN-OBJECT in its place, so the
;;; page still opens and saving writes the form back byte for byte (see
;;; documentation/archive/missing-object-placeholder.md).
;;;
;;; The class holds *data only*: the constructor name for display, the original
;;; source, and the argument source texts.  It is not a subclass of any real
;;; object class -- once the package is loaded, only an explicit resolve turns
;;; it back into a link/image/formula object.

(defclass foreign-object ()
  ((name :initarg :name :initform nil :reader foreign-object-name
         :documentation "原始构造名/符号，例如 \"eikonal.link:make-link\"。")
   (source :initarg :source :initform nil :reader foreign-object-source
           :documentation "原始区间文本：保留空白、换行、注释与参数顺序。")
   (arguments :initarg :arguments :initform nil :reader foreign-object-arguments
              :documentation "调用时各参数的原文（字符串表）；值位置为 NIL。"))
  (:documentation
   "A page element whose constructor could not be read: the original form kept
as data.  NAME is for display only; SOURCE is what saving writes back."))

(defun make-foreign-object (name source &key arguments)
  "A FOREIGN-OBJECT named NAME (a symbol designator) holding SOURCE verbatim."
  (make-instance 'foreign-object
                 :name (if (symbolp name)
                           (with-standard-io-syntax
                             (let ((*package* (find-package '#:keyword)))
                               (prin1-to-string name)))
                           name)
                 :source source
                 :arguments arguments))

(defmethod print-object ((object foreign-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a (~d 个字符)"
            (foreign-object-name object)
            (length (foreign-object-source object)))))

;;; ---------------------------------------------------------------------------
;;; Object kind vocabulary
;;; ---------------------------------------------------------------------------

(defparameter *builtin-document-object-kinds*
  '(:plain-text :rich-text :foreign)
  "The object kinds the document model itself names.  Extensions add concrete
classes through DOCUMENT-OBJECT-KIND and name their kind here with
REGISTER-DOCUMENT-OBJECT-KIND (:LINK belongs to eikonal.link, for example).")

(defvar *registered-document-object-kinds* '()
  "Kind -> package name, for kinds a package registered at load time.
An alist so the same kind registered twice replaces rather than duplicates.")

(defvar *document-object-kind-capabilities* (make-hash-table :test #'eq)
  "Kind -> document capability keyword, for kinds that are not the generic
:INLINE.OBJECT.  A plugin whose objects need a narrower mode capability
(:INLINE.LINK, :INLINE.IMAGE, ...) registers it together with the kind; the core
no longer hard-codes :LINK / :IMAGE in DOCUMENT-NODE-CAPABILITY.")

(defun register-document-object-kind (kind &optional package &key capability)
  "Register KIND (a keyword) as a document object kind owned by PACKAGE.

Packages call this when they are loaded, so the core does not have to know their
kind keyword ahead of time.  Registration is data: the class still answers
DOCUMENT-OBJECT-KIND itself.  CAPABILITY, when given, is the mode capability a
node of this kind needs (default is the generic :INLINE.OBJECT); the core keeps
only that mapping, not the plugin's kind keywords.  Returns KIND.

This does not unload with the package's ASDF system (Lisp has no unload); it is
meant to be called once at load time.  UNREGISTER-DOCUMENT-OBJECT-KIND exists for
teardown and tests."
  (check-type kind keyword)
  (let ((entry (assoc kind *registered-document-object-kinds* :test #'eq)))
    (if entry
        (setf (cdr entry) package)
        (push (cons kind package) *registered-document-object-kinds*)))
  (if capability
      (setf (gethash kind *document-object-kind-capabilities*) capability)
      (remhash kind *document-object-kind-capabilities*))
  kind)

(defun unregister-document-object-kind (kind)
  "Forget a kind registered with REGISTER-DOCUMENT-OBJECT-KIND; true when it was
registered.  Built-in kinds cannot be unregistered."
  (let ((entry (assoc kind *registered-document-object-kinds* :test #'eq)))
    (when entry
      (setf *registered-document-object-kinds*
            (remove entry *registered-document-object-kinds* :test #'eq))
      (remhash kind *document-object-kind-capabilities*)
      t)))

(defun document-object-kind-capability (kind)
  "The mode capability registered for KIND, or NIL (callers fall back to
:INLINE.OBJECT)."
  (and kind (gethash kind *document-object-kind-capabilities*)))

(defun document-object-kind-registered-p (kind)
  "Is KIND one the core names or a package registered?"
  (or (builtin-document-object-kind-p kind)
      (not (null (assoc kind *registered-document-object-kinds* :test #'eq)))))

(defun document-object-kind-package (kind)
  "The package name KIND was registered by, or NIL for a built-in kind."
  (cdr (assoc kind *registered-document-object-kinds* :test #'eq)))

(defun builtin-document-object-kind-p (kind)
  "Is KIND one of the kinds the document model itself names?"
  (member kind *builtin-document-object-kinds* :test #'eq))

(defgeneric document-object-kind (object)
  (:documentation
   "The document object kind of OBJECT, or NIL when it is not a document object.

The core itself names only :PLAIN-TEXT / :RICH-TEXT / :FOREIGN (see
*BUILTIN-DOCUMENT-OBJECT-KINDS*).  Everything else — :MATH-FORMULA, :IMAGE,
:LINK, ... — is registered by the package that owns the class through
REGISTER-DOCUMENT-OBJECT-KIND, together with a method here.")
  (:method ((object t)) nil))

(defparameter *rich-text-attributes*
  '(:bold :italic :code :strikethrough :text-style :ink :background-ink)
  "Text-run attributes that make it rich text rather than plain text.")

(defmethod document-object-kind ((object text-run))
  "A run with visual attributes is rich text; bare characters are plain text."
  (if (some (lambda (key) (getf (node-attributes object) key))
            *rich-text-attributes*)
      :rich-text
      :plain-text))

(defmethod document-object-kind ((object rich-text-object))
  :rich-text)

(defmethod document-object-kind ((object foreign-object))
  :foreign)

(defmethod document-object-kind ((node inline-object))
  (document-object-kind (node-object node)))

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
