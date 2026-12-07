;;; 缓冲区（BUFFER）协议：持有要编辑/显示的内容与元数据（只读、改动标记、文件格式）。
;;; 具体缓冲区（TEXT-BUFFER）的内容就是 document 节点树。
;;; FILL-BUFFER-FROM-STREAM 把字符流的内容插入到光标位置。
(cl:in-package #:eikonal.buffer)

;;; A BUFFER is an object that holds data to be operated on and
;;; displayed.  This class carries the metadata every buffer has; a
;;; concrete subclass (TEXT-BUFFER) owns its content as a document.

(defclass buffer ()
  ;; The document form (see FILE-IO.LISP's BUFFER-MODIFIED-P) of the text as of
  ;; the last time it was read from or written to a file.  NIL when this buffer
  ;; has never been to disk, which counts as modified.  A document form rather
  ;; than a string because an .eikon buffer holds objects a string cannot tell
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
   ;; Source package for modes that evaluate their own text (eikonal.lisp-mode).
   ;; NIL means CL-USER; BUFFER-PACKAGE (MODE-EVAL.LISP) defaults it.
   (%buffer-package :initform nil :accessor %buffer-package)
   (%filepath :initform nil :accessor buffer-filepath)
   (%file-write-time :initform nil :accessor buffer-file-write-time)
   (%file-saved-p :initform nil :accessor buffer-file-saved-p)
   ;; Bumped when a controlled writer (the chat transcript mirror) replaces the
   ;; whole contents; analyzers compare it to know their cache is stale.
   (%change-generation :initform 0 :accessor buffer-change-generation)
   ;; A read-only buffer still records and shows text; typing/delete commands are
   ;; refused at the session-edit gate.  undo/redo and direct document writes from
   ;; extensions bypass that gate (known gap, status.md §3.1): the flag is a UI
   ;; contract, not something the storage can enforce against its own writer.
   (%read-only-p :initform nil :accessor buffer-read-only-p)
   ;; Display hint: the buffer holds a long, uniformly laid-out transcript.  The
   ;; view may skip measuring every line up front and only measure what it draws
   ;; (see the lazy path in CHAT-TRANSCRIPT-RENDER.LISP).
   (%lazy-layout-p :initform nil :accessor buffer-lazy-layout-p)
   ;; 扩展的每缓冲区状态（模式解析缓存、codec 快照等）；键由扩展自己约定。
   (%properties :initform '() :accessor buffer-properties)))

(defun buffer-package-slot (buffer)
  "The raw package slot of BUFFER; MODE-EVAL's BUFFER-PACKAGE generic defaults it."
  (%buffer-package buffer))

(defun (setf buffer-package-slot) (value buffer)
  (setf (%buffer-package buffer) value))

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

;;; ---------------------------------------------------------------------------
;;; ER2.2: buffer conditions a caller can dispatch on
;;; ---------------------------------------------------------------------------

(define-condition buffer-read-only-error (eikonal.conditions:eikonal.error)
  ((buffer :initarg :buffer :reader buffer-read-only-error-buffer)
   (operation :initarg :operation :initform nil
              :reader buffer-read-only-error-operation))
  (:report
   (lambda (condition stream)
     (format stream "缓冲区是只读的：~a（操作 ~a）"
             (buffer-read-only-error-buffer condition)
             (buffer-read-only-error-operation condition))))
  (:documentation
   "A write to a read-only buffer.  The operation field names what was attempted;
a command layer may offer `continue' (skip this object) from it."))

(define-condition buffer-stale-error (eikonal.conditions:eikonal.error)
  ((buffer :initarg :buffer :reader buffer-stale-error-buffer)
   (file :initarg :file :initform nil :reader buffer-stale-error-file)
   (disk-time :initarg :disk-time :initform nil
              :reader buffer-stale-error-disk-time))
  (:report
   (lambda (condition stream)
     (format stream "磁盘上的 ~a 比缓冲区新（磁盘时间 ~a）。"
             (or (buffer-stale-error-file condition) "文件")
             (or (buffer-stale-error-disk-time condition) "?"))))
  (:documentation
   "The file changed on disk since this buffer read or saved it.  A command layer
offers `save-anyway' (overwrite) and `reload-from-disk' (discard and re-read)."))

(define-condition save-conflict (eikonal.conditions:eikonal.error)
  ((path :initarg :path :reader save-conflict-path)
   (buffer :initarg :buffer :initform nil :reader save-conflict-buffer)
   (disk-time :initarg :disk-time :initform nil :reader save-conflict-disk-time))
  (:report
   (lambda (condition stream)
     (format stream "保存冲突：~a 在保存前被外部修改（磁盘时间 ~a）。"
             (save-conflict-path condition)
             (or (save-conflict-disk-time condition) "?"))))
  (:documentation
   "A save found the destination modified after this buffer last wrote it.
SAVE-ANYWAY writes anyway; RELOAD-FROM-DISK returns the reload directive to the
command layer."))

(defun check-buffer-writable (buffer)
  "Signal an error unless BUFFER is writable or the caller holds the override."
  (when (and (buffer-read-only-p buffer) (not *allow-read-only-edit*))
    (error 'buffer-read-only-error :buffer buffer
                                  :operation 'check-buffer-writable))
  buffer)

(defmethod edit:perform ((target buffer) (operation t) &rest arguments)
  "document 存储的 buffer：perform 落到它的 site（text-buffer 的 point/mark）。"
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
