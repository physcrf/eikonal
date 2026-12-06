;;; check-code-colors.lisp --- T2 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-code-colors.lisp
;;;
;;; A chat code card must keep at least three token inks: keyword (defun...),
;;; comment (;...), string ("...").  The colorizer splits text runs; the plain
;;; text, offsets and paths stay the same.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.markdown") :silent t))
(handler-bind ((warning #'muffle-warning))
  (eikonal.theme:load-theme :eikonal-light))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defun collect-code-inks (node inks)
  (when (eq (eikonal.document:node-block-kind node) :code)
    (labels ((walk (child)
               (if (eq (eikonal.document:node-kind child) :text)
                   (let ((ink (getf (eikonal.document:node-attributes child) :ink)))
                     (when ink (pushnew ink inks :test #'equal)))
                   (dolist (grand (ignore-errors
                                    (eikonal.document:node-children child)))
                     (walk grand)))))
      (dolist (child (eikonal.document:node-children node))
        (walk child))))
  inks)

(let* ((session (eikonal.chat:make-chat-session))
       (text (format nil "```lisp~%(defun demo (x) ; comment~%  ~a (+ x 1))~%```" "\"str\"")))
  (eikonal.chat:chat-append-message session :assistant text)
  (let* ((document (eikonal.chat:chat-session-document session :flat t))
         (inks '()))
    (dotimes (i (eikonal.document:document-node-count document))
      (setf inks (collect-code-inks
                  (eikonal.document:document-node-at document i) inks)))
    (check "code card has at least 3 token inks"
           (>= (length inks) 3)
           (format nil "~d inks: ~s" (length inks) inks))
    (check "keyword ink present"
           (member (eikonal.theme:face-ink :lisp-keyword :foreground nil)
                   inks :test #'equal))
    (check "comment ink present"
           (member (eikonal.theme:face-ink :lisp-comment :foreground nil)
                   inks :test #'equal))
    (check "string ink present"
           (member (eikonal.theme:face-ink :lisp-string :foreground nil)
                   inks :test #'equal))))

(finish "CODE-COLORS")
