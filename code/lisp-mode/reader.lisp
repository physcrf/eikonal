;;; READER.LISP --- form bounds and IN-PACKAGE scanning for LISP-MODE.
(cl:in-package #:eikonal.lisp-mode)

(defparameter +space-chars+ '(#\Space #\Tab #\Newline #\Return #\Page))

(defun %skip-space (text start)
  (position-if-not (lambda (character)
                     (member character +space-chars+ :test #'char=))
                   text :start start))

(defun %read-form-at (text start eof)
  "Read one top-level form at START; answer (VALUES FORM END).

遇到 EOF 或 reader error 时返回 EOF 哨兵（第二值是 START）——扫描器只回答「读到哪儿」，
不能让「缓冲区里正有一个没写完的 form」这种日常状态把 font-lock / 包名跟踪打断。
求值那条路（%READ-BUFFER-FORMS）仍照旧把错误包成带位置的 EVAL-READ-ERROR。
"
  (handler-case
      (read-from-string text nil eof :start start)
    (error () (values eof start))))

(defun %read-form-at-exact (text start eof)
  "Read one top-level form at START; answer (VALUES FORM END) with END exactly
after the form.

READ-FROM-STRING uses READ, which consumes the whitespace after a form.  The
source index must not: a replacement's END has to stop after the closing
character, or the newline/indentation following the form would be swallowed.
READ-PRESERVING-WHITESPACE keeps trivia outside the span.  A reader error still
answers EOF and START."
  (handler-case
      (with-input-from-string (in text :start start)
        (let ((form (read-preserving-whitespace in nil eof)))
          ;; SBCL's string stream reports FILE-POSITION relative to :START.
          (values form (+ start (file-position in)))))
    (error () (values eof start))))

(defun buffer-form-spans (text)
  "Top-level (START . END) spans of TEXT, stopping at the first unreadable form.

Reading stops there instead of signalling: an editor routinely holds a
half-written form, and the cache only needs the forms that did read.  The answer
is in source order."
  (let ((position 0)
        (length (length text))
        (spans '())
        (eof (list :eof))
        (*read-eval* nil))
    (loop
      (let ((start (%skip-space text position)))
        (when (or (null start) (>= start length))
          (return (nreverse spans)))
        (multiple-value-bind (form end)
            (%read-form-at text start eof)
          (when (eq form eof)
            (return (nreverse spans)))
          (push (cons start end) spans)
          (setf position end))))))

(defun read-buffer-form (text point)
  "Answer (VALUES START END) of the top-level form that contains POINT.

POINT is a character offset into TEXT.  Forms are read with *READ-EVAL* NIL;
the answer is the source span, not the form."
  (let ((position 0)
        (length (length text))
        (last nil)
        (eof (list :eof))
        (*read-eval* nil))
    (loop
      (let ((start (%skip-space text position)))
        (when (or (null start) (>= start length))
          (return (if last (values (car last) (cdr last)) (values 0 0))))
        (multiple-value-bind (form end)
            (%read-form-at text start eof)
          (when (eq form eof)
            (return (if last (values (car last) (cdr last)) (values 0 0))))
          (when (<= point end)
            (return (values start end)))
          (setf last (cons start end)
                position end))))))

;;; ---------------------------------------------------------------------------
;;; Source index (SF1): top-level forms with names, kinds and spans
;;; ---------------------------------------------------------------------------
;;;
;;; The editor's decoration path uses BUFFER-FORM-SPANS, whose spans start at the
;;; first non-whitespace character: a comment before a form is therefore counted
;;; into that form.  SF1 needs the other attribution rule, so the index skips
;;; comments too and answers spans that start at the first real character.  The
;;; old functions keep their behaviour (editing commands decorate by it).

(defparameter +source-definition-operators+
  '("defun" "defmacro" "defgeneric" "defmethod" "defclass" "defstruct"
    "define-condition" "define-application-frame" "define-internal-command"
    "define-presentation-type" "define-presentation-method" "define-symbol-macro"
    "defparameter" "defvar" "defconstant" "defsetf" "defpackage"
    "define-eikonal-mode" "define-mode")
  "Top-level operators whose second element names something worth reporting.

The list is shared with the editor's compile diagnostics (SCAN-SOURCE-DEFINITIONS),
so an outline and a compiler report agree on what counts as a definition.")

(defun definition-operator-p (name)
  "True when NAME (a string designator) is a top-level definition operator."
  (and name
       (member (string-downcase (string name))
               +source-definition-operators+ :test #'string=)
       t))

(defun definition-name (form)
  "The name in FORM, or NIL; handles DEFSTRUCT's (NAME OPTIONS...) shape."
  (let ((raw (and (consp form) (second form))))
    (cond
      ((null raw) nil)
      ((symbolp raw) (symbol-name raw))
      ((and (consp raw) (symbolp (first raw))) (symbol-name (first raw)))
      (t nil))))

(defun %skip-block-comment (text start)
  "Skip a nested #| ... |# comment whose body starts at START.
Answers the position after the closing |# (or the end of TEXT when the comment
is unterminated).  The opening #| itself is not part of the scan."
  (let ((length (length text))
        (position start)
        (depth 1))
    (loop while (and (< position length) (plusp depth))
          do (cond
               ((and (< (1+ position) length)
                     (char= (char text position) #\|)
                     (char= (char text (1+ position)) #\#))
                (decf depth)
                (incf position 2))
               ((and (< (1+ position) length)
                     (char= (char text position) #\#)
                     (char= (char text (1+ position)) #\|))
                (incf depth)
                (incf position 2))
               (t
                (incf position))))
    position))

(defun %skip-trivia (text start)
  "The first character at or after START that is neither whitespace nor comment.
Whitespace, `;` line comments and nested `#| ... |#` block comments are skipped;
`#;` is left for the reader's read-suppress, as the source index must preserve
the reader's own treatment of it."
  (let ((length (length text))
        (position (max 0 (or start 0))))
    (loop
      (when (>= position length)
        (return length))
      (let ((character (char text position)))
        (cond
          ((member character +space-chars+ :test #'char=)
           (incf position))
          ((char= character #\;)
           (setf position (or (position #\Newline text :start position) length)))
          ((and (char= character #\#)
                (< (1+ position) length)
                (char= (char text (1+ position)) #\|))
           (setf position (%skip-block-comment text (+ position 2))))
          (t
           (return position)))))))

(defun %source-line-at (text offset)
  "1-based line of character OFFSET in TEXT."
  (1+ (count #\Newline text :end (min (max offset 0) (length text)))))

(defun source-form-index (text &key package)
  "Index the top-level forms of TEXT.

Answers a plist:
  (:package \"<package left by the file>\"
   :unreadable-at NIL|OFFSET
   :forms ((:index 0 :name \"FOO\" :kind :defun :package \"...\"
            :start 120 :end 340 :start-line 7 :end-line 19) ...))

START/END are character offsets into TEXT (0-based, END exclusive) and start at
the first non-trivia character, so a comment immediately before a form stays
outside the span.  Comments inside the form belong to it and a whole-form
replacement drops them.  Reading uses *READ-EVAL* NIL and never evaluates
anything; an unreadable form stops the scan and is reported as :UNREADABLE-AT.
PACKAGE seeds the reader (default CL-USER); IN-PACKAGE forms move it as usual."
  (let* ((*read-eval* nil)
         (*package* (or (find-package package) (find-package :cl-user) *package*))
         (length (length text))
         (position 0)
         (eof (list :eof))
         (forms '())
         (index 0)
         (unreadable-at nil))
    (loop
      (let ((start (%skip-trivia text position)))
        (when (>= start length)
          (return))
        (let ((form-package (package-name *package*)))
          (multiple-value-bind (form end)
              (%read-form-at-exact text start eof)
            (when (eq form eof)
              (setf unreadable-at start)
              (return))
            (let* ((operator (and (consp form)
                                  (symbolp (first form))
                                  (string-downcase (symbol-name (first form)))))
                   (kind (and operator (intern (string-upcase operator) :keyword)))
                   (name (when operator
                           (cond
                             ((string= operator "in-package")
                              (let ((raw (second form)))
                                (and raw (string raw))))
                             ((definition-operator-p operator)
                              (definition-name form))
                             (t nil)))))
              (when (and operator (string= operator "in-package"))
                (let ((found (and (second form) (find-package (second form)))))
                  (when found
                    (setf *package* found))))
              (push (list :index index
                          :name name
                          :kind kind
                          :package form-package
                          :start start
                          :end end
                          :start-line (%source-line-at text start)
                          :end-line (%source-line-at text end))
                    forms)
              (incf index)
              (setf position end))))))
    (list :package (package-name *package*)
          :unreadable-at unreadable-at
          :forms (nreverse forms))))

(defun buffer-package-from-text (text)
  "The package named by the last top-level IN-PACKAGE before the end of TEXT."
  (let ((position 0)
        (length (length text))
        (package (find-package :cl-user))
        (eof (list :eof))
        (*read-eval* nil))
    (loop
      (let ((start (%skip-space text position)))
        (when (or (null start) (>= start length))
          (return package))
        (multiple-value-bind (form end)
            (%read-form-at text start eof)
          (when (eq form eof)
            (return package))
          (when (and (consp form)
                     (eq (first form) 'in-package)
                     (second form))
            (let ((found (find-package (second form))))
              (when found (setf package found))))
          (setf position end))))))
