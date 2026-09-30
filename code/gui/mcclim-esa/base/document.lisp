;;; 把 Lisp 对象序列插入缓冲区：字符串是文本、:line 换行，其余对象由扩展通过
;;; insert-document-object 的方法决定怎么落地。
(cl:in-package #:eikonal.clim.base)

;;; A document is a sequence of Lisp objects.
;;;
;;; There is no format in between: a string is text, `:line` breaks a line, and
;;; anything else is for an extension to place -- a formula, a run of rich text,
;;; an image.  The extensions define methods on INSERT-DOCUMENT-OBJECT, so a
;;; document mixes whatever is loaded:
;;;
;;;   (insert-document buffer
;;;     (list "Euler: " (math (= (+ (^ e (list i pi)) 1) 0)) :line
;;;           (make-rich-text " in bold" :text-style (make-text-style :serif :bold 14))))
;;;
;;; These three spellings are the ones the `.eik` file format uses as well (see
;;; EIKONAL.BASE's FILE-IO.LISP): strings and `:line` are self-evaluating, so a
;;; document is both the sequence of objects a buffer is filled from and a
;;; runnable form that yields a page.
;;;
;;; Inserting is deliberately one-way: what lands in the buffer is what the
;;; editor edits (characters and items), and the objects that produced it are
;;; the caller's business.

(defgeneric insert-document-object (buffer cursor object)
  (:documentation
   "Put OBJECT into BUFFER at CURSOR.  Extensions add methods for their own
objects; the framework knows text and line breaks.")
  (:method (buffer cursor object)
    (declare (ignore buffer cursor))
    (error "Nothing knows how to insert ~s into a buffer." object))
  (:method (buffer cursor (object string))
    (declare (ignore buffer))
    (loop for character across object
          do (eikonal.cluffer:insert-item cursor character))
    :text)
  (:method (buffer cursor (object (eql :line)))
    "A line break.  `:line` is self-evaluating, which is why an .eik file can
carry it as a form of its own."
    (declare (ignore buffer))
    (eikonal.cluffer:split-line cursor)
    :line)
  (:method (buffer cursor (object cons))
    ;; A cons is a group: a nested sequence of objects.  (The older `(:line)`
    ;; spelling still works -- it is a group of one -- but `:line` is the one to
    ;; write, and the one .eik files contain.)
    (insert-document buffer object :cursor cursor)
    :group))

(defun insert-document (buffer objects &key cursor)
  "Put OBJECTS into BUFFER, in order.  Returns the number of lines added and the
number of objects that were not text."
  (let ((cursor (or cursor (eikonal.text.editing:point buffer)))
        (lines 0)
        (objects-count 0))
    (dolist (object objects)
      (let ((what (insert-document-object buffer cursor object)))
        (case what
          (:line (incf lines))
          (:text)
          (:group)
          (otherwise (incf objects-count)))))   ; an extension placed something
    (values lines objects-count)))
