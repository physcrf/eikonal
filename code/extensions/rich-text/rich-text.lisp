;;;; rich-text.lisp — 富文本是 Lisp 对象
(cl:in-package #:eikonal.rich.text)

(defclass rich-text ()
  ((%text :initarg :text :reader rich-text-text
          :documentation "The characters, as one string.")
   (%attributes :initarg :attributes :initform '() :reader rich-text-attributes
                :documentation "A property list: :text-style, :ink,
:background-ink, and anything else an extension wants to carry."))
  (:documentation
   "A run of text with attributes, as an object.  The buffer representation of
one is the characters plus a decoration over them; this is the object a document
is written with and the object a command points at."))

(defmethod print-object ((object rich-text) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s~@[ ~s~]"
            (rich-text-text object) (rich-text-attributes object))))

(defun make-rich-text (text &rest attributes)
  "TEXT with ATTRIBUTES.  The attributes are whatever the view understands
(:text-style, :ink, :background-ink) and whatever else the caller wants carried
along; they go into the decoration unchanged."
  (check-type text string)
  (make-instance 'rich-text :text text :attributes attributes))

;;; ---------------------------------------------------------------------------
;;; Into a buffer
;;; ---------------------------------------------------------------------------

(defmethod clim-base:insert-document-object (buffer cursor (object rich-text))
  "The characters into the buffer, a decoration over exactly them.  The
decoration carries the attributes plus the object itself under :PRESENTATION,
which is what makes the run a presentation on screen."
  (let ((line (eikonal.cluffer:line-number cursor))
        (start (eikonal.cluffer:cursor-position cursor))
        (text (rich-text-text object)))
    (loop for character across text
          do (eikonal.cluffer:insert-item cursor character))
    (let ((end (eikonal.cluffer:cursor-position cursor)))
      (when (> end start)
        (base:add-decoration buffer line start line end
                             (list* :presentation object
                                    (rich-text-attributes object)))))
    :object))

(defun insert-rich-text (buffer text &rest attributes)
  "Put one run of rich text at the start of BUFFER."
  (clim-base:insert-document buffer
                             (list (apply #'make-rich-text text attributes))
                             :cursor (eikonal.text.editing:point buffer)))

;;; ---------------------------------------------------------------------------
;;; A run in an .eik file: MAKE-LOAD-FORM
;;; ---------------------------------------------------------------------------
;;;
;;; The text and the attributes, each attribute value through the value codec so
;;; that a :TEXT-STYLE or an :INK (a CLIM object, not plain data) is written as
;;; the form that builds it back -- McCLIM has MAKE-LOAD-FORM methods for both
;;; already -- while keywords and strings are written as they are.  Reading one
;;; back makes the run again; the decoration over it is put there by
;;; INSERT-DOCUMENT-OBJECT as always.

(defmethod make-load-form ((object rich-text) &optional environment)
  (declare (ignore environment))
  `(make-rich-text ,(rich-text-text object)
                   ,@(loop for (key value) on (rich-text-attributes object) by #'cddr
                           ;; The keys go through the same codec as the values:
                           ;; a keyword is self-evaluating, a plain symbol is not.
                           collect (base:document-value-form key)
                           collect (base:document-value-form value))))

;;; ---------------------------------------------------------------------------
;;; Presenting one
;;; ---------------------------------------------------------------------------

;;; The presentation type is RICH-TEXT-RUN, not RICH-TEXT: a presentation type
;;; and a class of the same name collide in CLIM (the math extension's formula
;;; and MATH-FORMULA do not).
;; EVAL-WHEN so that the type is registered while this file is
;; *compiled*: a presentation method specialises on it, and the
;; compiler otherwise warns that it cannot find the type.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (eikonal.clim:define-presentation-type rich-text-run ()
  :inherit-from t))

(defmethod clim-base:inline-object-presentation-type ((object rich-text))
  'rich-text-run)

(eikonal.clim:define-presentation-method eikonal.clim:present
    ((object rich-text) (type rich-text-run) stream view &key)
  "PRESENT a run of rich text: the text, in its attributes, at the stream's
cursor, and step over it.  VIEW is unused; DECLARE is not allowed here."
  (let ((style (getf (rich-text-attributes object) :text-style))
        (ink (getf (rich-text-attributes object) :ink)))
    (eikonal.clim:with-drawing-options (stream
                                :text-style (or style (eikonal.clim:medium-text-style stream))
                                :ink (or ink eikonal.clim:+black+))
      (write-string (rich-text-text object) stream))))

;;; A run can also sit in a line as an inline object of its own: then it is one
;;; item, measured and drawn by these methods.

(defmethod clim-base:inline-object-p ((object rich-text)) t)

(defmethod clim-base:inline-object-metrics ((object rich-text) stream)
  (let ((style (or (getf (rich-text-attributes object) :text-style)
                   (eikonal.clim:medium-text-style stream))))
    ;; The width is the width of the whole run, not one character: TEXT-STYLE-WIDTH
    ;; is the style's canonical character width (an "M"), so measuring a run laid
    ;; out as an inline item with it made every run one character wide however long
    ;; it was drawn - the run overlapped what followed it and hit testing was off.
    (values (eikonal.clim:stream-string-width stream (rich-text-text object)
                                              :text-style style)
            (eikonal.clim:text-style-ascent style stream)
            (eikonal.clim:text-style-descent style stream))))

(defmethod clim-base:draw-inline-object ((object rich-text) stream x y ascent)
  (declare (ignore ascent))
  (let ((style (getf (rich-text-attributes object) :text-style))
        (ink (getf (rich-text-attributes object) :ink)))
    (eikonal.clim:with-drawing-options (stream
                                :text-style (or style (eikonal.clim:medium-text-style stream))
                                :ink (or ink eikonal.clim:+black+))
      (eikonal.clim:draw-text* stream (rich-text-text object) x y))))

;;; 见 MATH-OBJECTS.LISP 末尾：直接加载也能登记，EIKONAL.EXTENSIONS 里的那份声明
;;; 负责让未加载的系统可枚举。
(base:define-extension "rich-text"
    :description "富文本对象：缓冲区之外的属性表与行内对象"
    :systems ("eikonal.rich.text"))
