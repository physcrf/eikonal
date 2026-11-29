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
