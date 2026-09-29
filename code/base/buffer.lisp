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
  ((%saved-document :initform nil :accessor buffer-saved-document)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Generic function FILL-BUFFER-FROM-STREAM.
;;;
;;; This function takes a cursor, and inserts the contents of the
;;; character stream STREAM at the position of the cursor.

(defgeneric fill-buffer-from-stream (cursor stream))
