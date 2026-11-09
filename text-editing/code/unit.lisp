;;;; unit.lisp --- Text units used in the text.editing system.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:in-package #:eikonal.text.editing)

;;; Unit definitions

;;; TODO same code in (at least) eclector, text.document-schema
(defclass unit () ()) ; abstract
(defmethod print-object ((object unit) stream)
  (let ((name (class-name (class-of object))))
    (multiple-value-bind (variable-name defined?) (macroexpand name)
      (cond ((and defined? (boundp variable-name))
             (format stream "~S" name))
            ((not *print-readably*)
             (print-unreadable-object (object stream :type t :identity t)))
            (t
             (error 'print-not-readable :object object))))))

(#-sbcl defvar #+sbcl sb-ext:defglobal **units** '())

(defun all-units ()
  **units**)

(defmacro define-unit (name (&rest super-unit-names) (&rest slot-specifiers)
                       &rest options)
  (let* ((super-units   (or super-unit-names '(unit)))
         (variable-name (alexandria:symbolicate '#:* name '#:*)))
    `(progn
       (defclass ,name ,super-units ,slot-specifiers
         ,@options)

       (#-sbcl defvar #+sbcl sb-ext:defglobal ,variable-name nil)
       (when (null ,variable-name)
         (setf ,variable-name (make-instance ',name)))
       (assert (typep ,variable-name 'unit))

       (define-symbol-macro ,name ,variable-name)

       (pushnew ,variable-name **units**)
       ',name)))

;;; Region

(defclass region-unit (unit) ()) ; abstract

(define-unit region (region-unit) ()
  (:documentation
   "The sequence of characters between point and mark.

It does not matter whether point or mark is closer to the beginning of
the buffer."))

(defclass region-or (region-unit)
  ((%fallback :initarg :fallback
              :reader  fallback))
  (:default-initargs
   :fallback (a:required-argument :fallback)))

;;; Buffer structure

(define-unit item () ()
  (:documentation
   "A single item, usually a character, in a buffer."))

(define-unit region-or-item (region-or)
  ()
  (:default-initargs
   :fallback *item*)
  (:documentation
   "The sequence of characters between point and mark or a single item.

Like the `region' unit if the mark is set and active, otherwise like
the `item' unit."))

(defclass line-unit (unit) ()) ; abstract

(define-unit line (line-unit) ()
  (:documentation
   "A line within a buffer."))

(define-unit semi-line (line-unit) ()
  (:documentation
   "The sequence from the cursor to the beginning or end of the line."))

(define-unit line-boundary (line-unit) ()
  (:documentation
   "An empty sequence at the beginning or end of the line."))

(defclass buffer-unit (unit) ()) ; abstract

(define-unit buffer (buffer-unit) ()
  (:documentation
   "The whole buffer."))

(define-unit semi-buffer (buffer-unit) ()
  (:documentation
   "The sequence from the cursor to one end of the buffer."))

(define-unit buffer-boundary (buffer-unit) ()
  (:documentation
   "An empty sequence at the beginning or end of the buffer."))

;;; Prose units

(defclass prose-unit (unit) ()) ; abstract

(define-unit word (prose-unit) ()
  (:documentation
   "A sequence of items that does not contain whitespace or punctuation
characters.

The beginning and end of the buffer also delimit words."))

(define-unit sentence (prose-unit) ()
  (:documentation
   "A sequence of word and whitespace items that is delimited by punctuation.

The beginning and end of the buffer also delimit sentences."))

(define-unit paragraph (prose-unit) ()
  (:documentation
   "A sequence of items delimited by two newlines.

The beginning and end of the buffer also delimit paragraphs."))

(define-unit page (prose-unit) ())

;;; Applies to all units

;;; Region

;;; Item

;;; Line

;;; Prose units

;;; Word

;;; Sentence

;;; Paragraph

;;; Buffer

;;; Item transformers

(defmethod item-transformer ((transform t) (direction (eql :forward)))
  (let ((transform (a:ensure-function transform)))
    (lambda (cursor item)
      (cond ((char= item #\Newline) ; TODO make a predicate
             ;; No buffer change but transformer may change state.
             (funcall transform item)
             (move-item-forward cursor))
            (t
             (delete-item-forward cursor)
             (insert-item cursor (funcall transform item)))))))

(defmethod item-transformer ((transform t) (direction (eql :backward)))
  (let ((transform (a:ensure-function transform)))
    (lambda (cursor item)
      (cond ((char= item #\Newline)
             ;; No buffer change but transformer may change state.
             (funcall transform item))
            (t
             (delete-item-backward cursor)
             (insert-item cursor (funcall transform item))))
      (move-item-backward cursor))))
