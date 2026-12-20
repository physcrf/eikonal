;;;; Code-block syntax coloring used by any document projection (chat/search/etc).
;;;;
;;;; This is presentation metadata: it splits text runs but keeps the character
;;;; sequence, so positions/offsets/paths are unchanged.  Chat no longer owns a
;;;; second code-block renderer.
(cl:in-package #:eikonal.lisp-mode)

(defparameter +code-color-keywords+
  '("defun" "defmacro" "defgeneric" "defmethod" "defclass" "defstruct"
    "defvar" "defparameter" "defconstant" "defpackage" "in-package" "lambda"
    "let" "let*" "flet" "labels" "if" "when" "unless" "cond" "case" "loop"
    "do" "dolist" "dotimes" "progn" "prog1" "handler-case" "handler-bind"
    "restart-case" "multiple-value-bind" "destructuring-bind" "values"))

(defun %code-face-ink (face)
  ; swallow-ok: 代码高亮 face ink 回落；代码内容不受影响
  (ignore-errors (theme:face-ink face :foreground nil)))

(defun %code-word-char-p (character)
  (or (alphanumericp character)
      (member character '(#\- #\_ #\* #\+ #\/ #\< #\> #\= #\! #\?))))

(defun %code-run-nodes (text attributes)
  "Split TEXT into text-run nodes with :ink for comment/string/keyword tokens.

Only the run split changes; the concatenated text, offsets and paths are the
same.  A token that cannot get a theme ink stays in the default-color run."
  (let ((length (length text))
        (start 0)
        (category nil)
        (runs '()))
    (labels ((flush (end)
               (when (< start end)
                 (push (doc:make-text-run
                        (subseq text start end)
                        :attributes
                        (if category
                            (let ((ink (%code-face-ink category)))
                              (if ink
                                  (append (list :ink ink) attributes)
                                  attributes))
                            attributes))
                       runs))
               (setf start end)))
      (loop with position = 0
            while (< position length)
            do (let ((character (char text position)))
                 (cond
                   ((char= character #\;)
                    (flush position)
                    (setf category :lisp-comment)
                    (let ((end (or (position #\Newline text :start position)
                                   length)))
                      (flush end)
                      (setf position end
                            category nil)))
                   ((char= character #\")
                    (flush position)
                    (setf category :lisp-string)
                    (let ((cursor (1+ position)))
                      (loop while (< cursor length)
                            do (cond ((char= (char text cursor) #\\) (incf cursor 2))
                                     ((char= (char text cursor) #\") (incf cursor) (return))
                                     (t (incf cursor))))
                      (flush (min cursor length))
                      (setf position (min cursor length)
                            category nil)))
                   ((%code-word-char-p character)
                    (let ((cursor position))
                      (loop while (and (< cursor length)
                                       (%code-word-char-p (char text cursor)))
                            do (incf cursor))
                      (let ((word (string-downcase (subseq text position cursor))))
                        (flush position)
                        (setf category (and (member word +code-color-keywords+
                                                    :test #'string=)
                                            :lisp-keyword))
                        (flush cursor)
                        (setf position cursor
                              category nil))))
                   (t
                    (flush position)
                    (setf category nil)
                    (flush (1+ position))
                    (setf position (1+ position))))))
      (nreverse runs))))

(defun colorize-code-block-node (node)
  "Return NODE with :code text children split for font-lock inks."
  (if (eq (doc:node-block-kind node) :code)
      (doc:make-block
       :code
       (mapcan (lambda (child)
                 (if (eq (doc:node-kind child) :text)
                     (%code-run-nodes (doc:node-text child)
                                      (doc:node-attributes child))
                     (list child)))
               (doc:node-children node))
       :attributes (doc:node-attributes node))
      node))
