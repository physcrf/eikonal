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
;;; Foreign objects: a page element whose constructor could not be read
;;; ---------------------------------------------------------------------------
;;;
;;; A `.eikon` page is executable Lisp.  When the package a form names is not
;;; loaded, READ fails before EVAL ever runs; LOAD-DOCUMENT-FROM-STREAM keeps the
;;; form's original source text and puts a FOREIGN-OBJECT in its place, so the
;;; page still opens and saving writes the form back byte for byte (see
;;; documentation/archive/2026-11-archive-docs.tar.gz).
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

(defparameter *builtin-document-object-kind-documentation*
  '((:plain-text . "纯文本 run：一段没有结构的字符，样式/注解另存。")
    (:rich-text . "富文本 run：带内联样式（粗体/斜体等）的一段字符。")
    (:foreign . "外来对象：别的包提供类与渲染，document 只保存它的 source。"))
  "内置 object kind 的说明；扩展用 REGISTER-DOCUMENT-OBJECT-KIND 的 :DOCUMENTATION。")

(defvar *document-object-kind-documentation* (make-hash-table :test #'eq)
  "Kind -> 说明字符串，由 REGISTER-DOCUMENT-OBJECT-KIND 写入。")

(defvar *document-object-kind-capabilities* (make-hash-table :test #'eq)
  "Kind -> document capability keyword, for kinds that are not the generic
:INLINE.OBJECT.  A plugin whose objects need a narrower mode capability
(:INLINE.LINK, :INLINE.IMAGE, ...) registers it together with the kind; the core
no longer hard-codes :LINK / :IMAGE in DOCUMENT-NODE-CAPABILITY.")

(defun register-document-object-kind (kind &optional package &key capability documentation)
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
    (declare (ignore document node))
    document))

(defmethod document-object-node-revision ((document document) node)
  (gethash node (slot-value document '%object-edit-revisions) 0))

(defmethod note-document-object-node-edit ((document document) node)
  (incf (gethash node (slot-value document '%object-edit-revisions) 0)))
