;;; 缓冲区（BUFFER）协议：子类通常内含一个外部库的缓冲区对象（如 Cluffer）。
;;; FILL-BUFFER-FROM-STREAM 把字符流的内容插入到光标位置。
(cl:in-package #:eikonal.base)

;;; A BUFFER is an object that holds data to be operated on and
;;; displayed.  An instance of this class typically contains a
;;; reference to another object, perhaps provided by an external
;;; library.
;;;
;;; A typical situation would be that a subclass of BUFFER contains a
;;; slot holding a reference to a Cluffer buffer object.

(defclass buffer ()
  ;; The document form (see FILE-IO.LISP's BUFFER-MODIFIED-P) of the text as of
  ;; the last time it was read from or written to a file.  NIL when this buffer
  ;; has never been to disk, which counts as modified.  A document form rather
  ;; than a string because an .eik buffer holds objects a string cannot tell
  ;; apart.
  ((%saved-document :initform nil :accessor buffer-saved-document)
   ;; The external representation this buffer was read from / last written to
   ;; (:TEXT or :DOCUMENT, or a format an extension registered).  The path still
   ;; decides on Save As; this records what the buffer actually contains so a
   ;; consumer can tell a plain-text buffer from an object-bearing one without
   ;; re-reading the path.
   (%file-format :initform nil :accessor buffer-file-format)
   ;; File metadata (was mixed in from esclados' buf:buffer-mixin through the
   ;; stealth-mixin MOP hack; now plain slots on every buffer).
   (%name :initform "*scratch*" :accessor buffer-name)
   (%filepath :initform nil :accessor buffer-filepath)
   (%file-write-time :initform nil :accessor buffer-file-write-time)
   (%file-saved-p :initform nil :accessor buffer-file-saved-p)
   ;; A read-only buffer still records and shows text; it refuses the editing
   ;; entry points (typing, delete commands, undo/redo).  Direct cluffer calls
   ;; from extensions bypass this by design: the flag is the UI contract, not a
   ;; capability the buffer can enforce against its own implementation.
   (%read-only-p :initform nil :accessor buffer-read-only-p)
   ;; Bumped when a controlled writer (the chat transcript mirror) replaces the
   ;; whole contents with direct cluffer edits, which do not go through the
   ;; per-line timestamps SCAVENGE normally watches.  An analyzer that sees a
   ;; generation different from its own throws its cache away and rebuilds.
   (%change-generation :initform 0 :accessor buffer-change-generation)
   ;; Every content edit (the four cluffer primitives wrapped by DOCUMENT-EDITS.LISP)
   ;; bumps this.  Unlike %CHANGE-GENERATION it moves on ordinary typing too, so a view
   ;; or cache can tell "did the text change?" without scanning lines.  The
   ;; document adapter reports it as DOCUMENT-REVISION.
   (%document-revision :initform 0 :accessor buffer-document-revision)
   ;; Document protocol change listeners (DOCUMENT-ADD-CHANGE-LISTENER): called
   ;; once per edit, or once per explicit WITH-DOCUMENT-TRANSACTION.
   (%document-listeners :initform '() :accessor buffer-document-listeners)
   ;; Committed document transactions, newest first.  Every command runs inside a
   ;; command transaction (see GUI's EXECUTE-FRAME-COMMAND), so this is what C-_
   ;; walks.  There is no second Cluffer history (target A, see
   ;; documentation/document-contract.md).  Consecutive typing merges into one entry.
   (%document-undo-stack :initform '() :accessor buffer-document-undo-stack)
   (%document-redo-stack :initform '() :accessor buffer-document-redo-stack)
   ;; True while the top document undo entry is still collecting consecutive typing
   ;; commands.
   (%document-undo-open-p :initform nil :accessor buffer-document-undo-open-p)
   ;; Display hint: the buffer holds a long, uniformly laid-out transcript.  The
   ;; view may skip measuring every line up front and only measure what it draws
   ;; (see UPDATE-VIEW in VIEW/FUNDAMENTAL/VIEW.LISP).
   (%lazy-layout-p :initform nil :accessor buffer-lazy-layout-p)
   ;; 扩展的每缓冲区状态（模式解析缓存、codec 快照等）；键由扩展自己约定。
   (%properties :initform '() :accessor buffer-properties)))

(defun buffer-local-value (buffer key &optional default)
  "BUFFER's value for extension KEY, or DEFAULT."
  (getf (buffer-properties buffer) key default))

(defun (setf buffer-local-value) (value buffer key)
  (setf (getf (buffer-properties buffer) key) value))

(defun note-whole-buffer-change (buffer)
  "Record that BUFFER's contents were replaced by a direct writer."
  (incf (buffer-change-generation buffer))
  buffer)

(defvar *allow-read-only-edit* nil
  "Dynamically true while a controlled writer (the chat transcript mirror) edits a
read-only buffer.")

(defun check-buffer-writable (buffer)
  "Signal an error unless BUFFER is writable or the caller holds the override."
  (when (and (buffer-read-only-p buffer) (not *allow-read-only-edit*))
    (error "缓冲区是只读的：~a" buffer))
  buffer)

(defmethod edit:perform ((target buffer) (operation t) &rest arguments)
  "document 存储的 buffer：perform 落到它的 site（text-buffer 的 point/mark）。
Cluffer 的 standard-buffer 有更具体的 c:buffer 方法，不走这里。"
  (apply #'edit:perform (edit:site target) operation arguments))

(defmethod edit:perform :around ((target buffer) (operation t) &rest arguments)
  "Refuse mutating operations on a read-only buffer, but allow `copy'."
  (unless (or (eq operation 'edit:copy)
              *allow-read-only-edit*)
    (check-buffer-writable target))
  (apply #'call-next-method target operation arguments))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Generic function FILL-BUFFER-FROM-STREAM.
;;;
;;; This function takes a cursor, and inserts the contents of the
;;; character stream STREAM at the position of the cursor.

(defgeneric fill-buffer-from-stream (cursor stream))
