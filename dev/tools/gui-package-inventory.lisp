;;;; gui-package-inventory.lisp --- GP1.0: who calls whom inside eikonal.editor.base.
;;;;
;;;;   sbcl --non-interactive --load dev/tools/gui-package-inventory.lisp
;;;;   sbcl --non-interactive --load dev/tools/gui-package-inventory.lisp -- --write
;;;;
;;;; Reads every .lisp under code/gui/clim-esa, collects the top-level definitions
;;;; each file makes and the symbols each file references, and reports the
;;;; cross-module edges for the three target packages (surface / chat /
;;;; platform) plus the chrome remainder.  It is an inventory, not a gate: the
;;;; numbers justify the split and the import list document, and a change can say
;;;; whether the coupling grew.
(cl:in-package #:cl-user)

;; Packages must exist before READ sees qualified symbols in the GUI files.
(load (merge-pathnames "dev/bootstrap.lisp" (uiop:getcwd)))
;; The files name every GUI package; load the editor so READ can resolve them.
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defparameter *root* (merge-pathnames "code/gui/clim-esa/" (uiop:getcwd)))

(defun module-of (path)
  "Classify a file by its name/path.  Deliberately coarse: the point is the edge
list, not a perfect taxonomy."
  (let* ((name (string-downcase (pathname-name path)))
         (dir (mapcar (lambda (component) (string-downcase (string component)))
                      (rest (pathname-directory path)))))
    (cond
      ((some (lambda (part) (search "chat" part)) dir) :chat)
      ((or (search "document-surface" name)
           (search "surface" name)
           (search "hit-test" name)
           (search "paint" name)
           (search "motion" name)
           (search "redisplay" name)
           (search "cursor" name)) :surface)
      ((or (search "eval" name)
           (search "platform" name)
           (search "editor-edit" name)
           (search "agent" name)
           (search "socket" name)
           (search "slime" name)
           (search "devtools" name)) :platform)
      (t :chrome))))

(defun definition-name (form)
  "The symbol a top-level definition introduces, or NIL."
  (when (consp form)
    (case (first form)
      ((defun defmacro defgeneric defclass defvar defparameter defconstant
        define-condition define-mode define-hook)
       (let ((name (second form)))
         (and (symbolp name) name)))
      ((define-command define-internal-command)
       (let ((name (second form)))
         (cond ((symbolp name) name)
               ((and (consp name) (symbolp (first name))) (first name)))))
      (t nil))))

(defun collect-symbols (form)
  "Every symbol in FORM, including nested lists and vectors."
  (let ((symbols '()))
    (labels ((walk (node)
               (cond
                 ((symbolp node) (push node symbols))
                 ((consp node) (walk (car node)) (walk (cdr node)))
                 ((vectorp node) (loop for item across node do (walk item))))))
      (walk form))
    symbols))

(defun read-file-forms (path)
  "Read PATH with its own IN-PACKAGE, so package-local nicknames (base:, doc: …)
resolve the way they do when compiling the file."
  (with-open-file (in path :direction :input :if-does-not-exist nil)
    (when in
      (let ((forms '())
            (*read-eval* nil))
        (let ((first (read in nil :eof)))
          (when (eq first :eof) (return-from read-file-forms '()))
          (if (and (consp first)
                   (string-equal (symbol-name (first first)) "IN-PACKAGE"))
              (let ((package (find-package (second first))))
                (when package (setf *package* package)))
              (push first forms)))
        (loop for form = (read in nil :eof)
              until (eq form :eof)
              do (push form forms))
        (nreverse forms)))))

(defun files ()
  (let ((result '()))
    (labels ((walk (directory)
               (dolist (file (uiop:directory-files directory))
                 (when (string= (pathname-type file) "lisp")
                   (push file result)))
               (dolist (sub (uiop:subdirectories directory))
                 (walk sub))))
      (walk *root*))
    (sort result #'string< :key #'namestring)))

(defun inventory ()
  (let ((defined (make-hash-table :test #'eq))
        (file-symbols (make-hash-table :test #'equal)))
    (dolist (path (files))
      (let ((symbols '()))
        (dolist (form (read-file-forms path))
          (let ((name (definition-name form)))
            (when name
              (setf (gethash name defined) (module-of path))))
          (setf symbols (append (collect-symbols form) symbols)))
        (setf (gethash (namestring path) file-symbols)
              (list (module-of path) symbols))))
    (let ((edges (make-hash-table :test #'equal))
          (cycles '()))
      (maphash
       (lambda (file value)
         (destructuring-bind (module symbols) value
           (dolist (symbol symbols)
             (let ((owner (gethash symbol defined)))
               (when (and owner (not (eq owner module)))
                 (let ((key (list module owner)))
                   (pushnew symbol (gethash key edges) :test #'eq)))))))
       file-symbols)
      ;; A cross-module pair in both directions is a cycle.
      (maphash (lambda (key symbols)
                 (declare (ignore symbols))
                 (destructuring-bind (from to) key
                   (when (gethash (list to from) edges)
                     (pushnew (sort (list from to) #'string< :key #'symbol-name)
                              cycles :test #'equal))))
               edges)
      (let ((rows '()))
        (maphash (lambda (key symbols)
                   (push (list :from (first key) :to (second key)
                               :count (length symbols)
                               :symbols (sort (copy-list symbols)
                                              #'string< :key #'symbol-name))
                         rows))
                 edges)
        (values (sort rows #'string< :key (lambda (row) (format nil "~a-~a"
                                                                (getf row :from)
                                                                (getf row :to))))
                cycles
                (length (files)))))))

(let ((arguments (uiop:command-line-arguments)))
  (multiple-value-bind (rows cycles file-count) (inventory)
    (format t "~&GUI-INVENTORY files=~d edges=~d cycles=~d~%" file-count (length rows)
            (length cycles))
    (dolist (row rows)
      (format t "~&  ~a -> ~a: ~d symbols~%" (getf row :from) (getf row :to)
              (getf row :count)))
    (dolist (cycle cycles)
      (format t "~&  CYCLE ~a <-> ~a~%" (first cycle) (second cycle)))
    (when (member "--write" arguments :test #'string=)
      (with-open-file (out (merge-pathnames "documentation/gui-package-inventory.sexp"
                                            (uiop:getcwd))
                           :direction :output :if-exists :supersede
                           :external-format :utf-8)
        (let ((*print-pretty* t) (*print-case* :downcase) (*print-readably* nil))
          (write (list :files file-count :edges rows :cycles cycles) :stream out)
          (terpri out)))
      (format t "~&wrote documentation/gui-package-inventory.sexp~%"))))
