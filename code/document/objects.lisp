;;; 2026-11-02 LF1：本文件保留 RICH-TEXT/FOREIGN 对象与对象 kind 词汇表；
;;; inline resolver、details 与 link 辅助见 OBJECTS-RESOLVE.LISP。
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
;;; Placeholder objects: read failed or a page operation cannot run
;;; ---------------------------------------------------------------------------
;;;
;;; A `.eikon` page is executable Lisp.  When the package a form names is not
;;; loaded, READ fails before EVAL ever runs; the page reader creates a
;;; PLACEHOLDER-OBJECT holding the original form and continues, so the page
;;; still opens.  The same class records a runtime failure or an operator the
;;; whitelist refuses to run (EF1 §3.4).
;;;
;;; FOREIGN-OBJECT is the retired v0 name for the missing-package case.  It is
;;; kept as a subclass so old links/tests still typep, but new code creates and
;;; checks PLACEHOLDER-OBJECT.

(defclass placeholder-object ()
  ((name :initarg :name :initform nil :reader placeholder-object-name
         :documentation "原始构造名/符号，例如 \"eikonal.link:make-link\"。")
   (source :initarg :source :initform nil :reader placeholder-object-source
           :documentation "原始区间文本，保存时逐字写回（EF1 允许 prin1 规范化空白）。")
   (arguments :initarg :arguments :initform nil :reader placeholder-object-arguments
              :documentation "调用时各参数的原文（字符串表）；值位置为 NIL。")
   (form :initarg :form :initform nil :reader placeholder-object-form
         :documentation "读/求值失败时的原始形式（Lisp 对象）。")
   (condition :initarg :condition :initform nil :reader placeholder-object-condition
              :documentation "导致占位的条件：package-error / undefined-function / error。")
   (kind :initarg :kind :initform :unsupported :reader placeholder-object-kind
         :documentation ":PROVIDER-MISSING / :UNKNOWN-OPERATOR / :OPERATOR-NOT-ALLOWED /
:UNBOUND-VARIABLE / :RUNTIME-ERROR / :UNSUPPORTED。")
   (display :initarg :display :initform :glyph :accessor placeholder-object-display
            :documentation ":GLYPH（行内 ?）/ :SOURCE（源码）/ :BLOCK（源码块）。")
   (provider :initarg :provider :initform nil :reader placeholder-provider
             :documentation "缺的/未声明的 provider 包名（小写），用于写 requires。"))
  (:documentation
   "A page element that could not be read or run: the original form kept as
data.  It is a document object first (so a page can hold it inline), and a
record of the failure second.  SOURCE is what saving writes back."))

(defclass foreign-object (placeholder-object)
  ()
  (:documentation
   "Retired name for a missing-package placeholder; kept as a subclass so
existing callers still typep.  New code uses PLACEHOLDER-OBJECT."))

(defun make-placeholder (&key form source condition kind display provider name arguments)
  "A PLACEHOLDER-OBJECT for FORM, SAVING SOURCE verbatim.

KIND is one of the EF1 §3.4 keywords; DISPLAY defaults to :GLYPH for an inline
subexpression.  PROVIDER is the package name the write side adds to requires."
  (make-instance 'placeholder-object
                 :form form
                 :source source
                 :condition condition
                 :kind (or kind :unsupported)
                 :display (or display :glyph)
                 :provider (and provider (string-downcase (string provider)))
                 :name (cond ((null name) nil)
                             ((symbolp name)
                              (with-standard-io-syntax
                                (let ((*package* (find-package '#:keyword)))
                                  (prin1-to-string name))))
                             (t name))
                 :arguments arguments))

(defun make-foreign-object (name source &key arguments)
  "A FOREIGN-OBJECT named NAME (a symbol designator) holding SOURCE verbatim.

Kept for callers that still create the old class; the page reader now creates
PLACEHOLDER-OBJECT through EIKONAL.PLACEHOLDER:MAKE-PLACEHOLDER."
  (make-instance 'foreign-object
                 :name (if (symbolp name)
                           (with-standard-io-syntax
                             (let ((*package* (find-package '#:keyword)))
                               (prin1-to-string name)))
                           name)
                 :source source
                 :arguments arguments
                 :kind :provider-missing
                 :display :glyph))

;;; ---------------------------------------------------------------------------

(defparameter *builtin-document-object-kinds*
  '(:plain-text :rich-text :foreign :placeholder)
  "The object kinds the document model itself names.  Extensions add concrete
classes through DOCUMENT-OBJECT-KIND and name their kind here with
REGISTER-DOCUMENT-OBJECT-KIND (:LINK belongs to eikonal.hyperlink, for example).")

(defvar *registered-document-object-kinds* '()
  "Kind -> package name, for kinds a package registered at load time.
An alist so the same kind registered twice replaces rather than duplicates.")

(defparameter *builtin-document-object-kind-documentation*
  '((:plain-text . "纯文本 run：一段没有结构的字符，样式/注解另存。")
    (:rich-text . "富文本 run：带内联样式（粗体/斜体等）的一段字符。")
    (:foreign . "旧名：缺包对象；新代码用 :placeholder。")
    (:placeholder . "占位对象：读/求值失败时保留 source，页面照常打开。"))
  "内置 object kind 的说明；扩展用 REGISTER-DOCUMENT-OBJECT-KIND 的 :DOCUMENTATION。")

(defvar *document-object-kind-documentation* (make-hash-table :test #'eq)
  "Kind -> 说明字符串，由 REGISTER-DOCUMENT-OBJECT-KIND 写入。")

(defvar *document-object-kind-capabilities* (make-hash-table :test #'eq)
  "Kind -> document capability keyword, for kinds that are not the generic
:INLINE.OBJECT.  A plugin whose objects need a narrower mode capability
(:INLINE.LINK, :INLINE.IMAGE, ...) registers it together with the kind; the core
no longer hard-codes :LINK / :IMAGE in DOCUMENT-NODE-CAPABILITY.")

(defun register-document-object-kind (kind &key package capability documentation)
  "Register KIND (a keyword) as a document object kind owned by PACKAGE.

Packages call this when they are loaded, so the core does not have to know their
kind keyword ahead of time.  Registration is data: the class still answers
DOCUMENT-OBJECT-KIND itself.  CAPABILITY, when given, is the mode capability a
node of this kind needs (default is the generic :INLINE.OBJECT); the core keeps
only that mapping, not the plugin's kind keywords.  DOCUMENTATION is a one-line
description for C-h / self-description.  Returns KIND.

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
  (when documentation
    (setf (gethash kind *document-object-kind-documentation*) documentation))
  kind)

(defun unregister-document-object-kind (kind)
  "Forget a kind registered with REGISTER-DOCUMENT-OBJECT-KIND; true when it was
registered.  Built-in kinds cannot be unregistered."
  (let ((entry (assoc kind *registered-document-object-kinds* :test #'eq)))
    (when entry
      (setf *registered-document-object-kinds*
            (remove entry *registered-document-object-kinds* :test #'eq))
      (remhash kind *document-object-kind-capabilities*)
      (remhash kind *document-object-kind-documentation*)
      t)))

(defun document-object-kind-documentation (kind)
  "KIND 的说明字符串（内置或登记时给的），没有就 NIL。"
  (or (cdr (assoc kind *builtin-document-object-kind-documentation* :test #'eq))
      (gethash kind *document-object-kind-documentation*)))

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
  '(:bold :italic :code :strikethrough :text-style :ink :background-ink
    :script)
  "Text-run attributes that make it rich text rather than plain text.")

(defmethod document-object-kind ((object text-run))
  "A run with visual attributes is rich text; bare characters are plain text."
  (if (some (lambda (key) (getf (node-attributes object) key))
            *rich-text-attributes*)
      :rich-text
      :plain-text))

(defmethod document-object-kind ((object rich-text-object))
  :rich-text)

(defmethod document-object-kind ((object placeholder-object))
  (if (typep object 'foreign-object) :foreign :placeholder))

(defmethod document-object-kind ((node inline-object))
  (document-object-kind (node-object node)))

;;; ---------------------------------------------------------------------------
;;; Cross-reference and UI hooks on provider-owned objects
;;;
;;; The document model does not know the formula/image classes.  A provider
;;; subsystem registers the data the document-level index and commands need:
;;; a label (a serialization handle), a reference kind (which style counter and
;;; index entry it belongs to), a caption, and the interactive edit action.
;;; The defaults leave an object out of the cross-reference index and make the
;;; edit command report "no action".
;;; ---------------------------------------------------------------------------

(defgeneric document-object-label (object)
  (:documentation
   "The cross-reference label OBJECT declares, or NIL.

Provider-owned inline objects answer this; block labels live in the node's
:LABEL attribute and are handled by the document layer.")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric (setf document-object-label) (value object)
  (:documentation
   "Set OBJECT's label to VALUE.  Only objects that take part in
cross-referencing have a method; the accessor is used when a label is
materialized for an unlabeled target.")
  (:method (value (object t))
    (declare (ignore value))
    (error "~s does not support a cross-reference label." (type-of object))))

(defgeneric document-object-reference-kind (object)
  (:documentation
   "The cross-reference entry kind of OBJECT (:EQUATION, :FIGURE, ...), or NIL.

This is the document-level protocol for numbering and indexing; it keeps the
concrete formula/image classes out of the document model.")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric document-object-caption (object)
  (:documentation "The caption text for OBJECT, or NIL.")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric edit-document-object (object)
  (:documentation
   "Run the interactive edit action for OBJECT when one exists; return true
when an action ran.  Provider subsystems implement this for their objects; the
document layer's edit command only calls it.")
  (:method ((object t))
    (declare (ignore object))
    nil))


;;; ---------------------------------------------------------------------------
;;; In-place object edits
;;; ---------------------------------------------------------------------------

(defgeneric document-object-edit-epoch (document)
  (:documentation
   "A monotonic counter advanced by in-place object edits (NOTE-DOCUMENT-OBJECT-EDIT).

TYPESET-DOCUMENT keys the paragraph cache on it for paragraphs that contain an
inline object: the node object is EQ across such an edit, so the node list alone
cannot tell the cache that the object's box changed.  Text-only paragraphs keep
reusing their cached lines.")
  (:method ((document t))
    (declare (ignore document))
    0))

(defgeneric note-document-object-edit-epoch (document)
  (:documentation
   "Advance the in-place object-edit counter; not part of the public protocol.")
  (:method ((document t))
    document))

(defmethod document-object-edit-epoch ((document document))
  (slot-value document '%object-edit-epoch))

(defmethod note-document-object-edit-epoch ((document document))
  (incf (slot-value document '%object-edit-epoch)))

(defgeneric document-object-node-revision (document node)
  (:documentation
   "The in-place edit counter of NODE in DOCUMENT (0 when never edited).

Paragraph keys use it to invalidate only the paragraph that contains the object
whose box changed, unlike the document-wide object-edit epoch used when a caller
cannot name the node.")
  (:method ((document t) node)
    (declare (ignore document node))
    0))

(defgeneric note-document-object-node-edit (document node)
  (:documentation
   "Advance NODE's in-place edit counter; not part of the public protocol.")
  (:method ((document t) node)
    (declare (ignore node))
    document))

(defmethod document-object-node-revision ((document document) node)
  (gethash node (slot-value document '%object-edit-revisions) 0))

(defmethod note-document-object-node-edit ((document document) node)
  (incf (gethash node (slot-value document '%object-edit-revisions) 0)))

(defun document-change-fingerprint (document)
  "Document-level change counters as one contract (ME1.4).

The single source of truth for caches that invalidate per document:

* :edit      - every recorded edit and every in-place object edit;
* :object    - object edits whose caller could not name a node (fallback);
* :structure - a top-level BLOCK/INLINE-OBJECT node was inserted/deleted/replaced.

Consumers project the fields they need instead of reading slots in different
orders: layout/paint keys use the whole plist, numbering uses :structure, and a
paragraph with inline objects uses DOCUMENT-OBJECT-EDIT-FINGERPRINT."
  (list :edit (document-edit-epoch document)
        :object (document-object-edit-epoch document)
        :structure (document-structure-epoch document)))

(defun document-object-edit-fingerprint (document nodes)
  "Object-edit key for NODES: global fallback epoch plus each node's revision.

This is the paragraph-cache projection of DOCUMENT-CHANGE-FINGERPRINT.  A
caller that named its inline node advances only that node's revision, so a
paragraph containing another, untouched object keeps a hit; unkeyed edits
advance :object and fall back to invalidating all object paragraphs."
  (list (getf (document-change-fingerprint document) :object)
        (loop for node in nodes
              collect (cons node (document-object-node-revision document node)))))
