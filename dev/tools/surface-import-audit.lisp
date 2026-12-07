;;;; surface-import-audit.lisp --- list symbols a file needs imported into the
;;;; surface package (GP1.1 support tooling).
;;;;
;;;; Loads eikonal.editor.api, reads FILE with *PACKAGE* bound to
;;;; eikonal.editor.surface, and for every symbol the file mentions computes
;;;; whether the surface package has a binding for it.  For each unbound symbol
;;;; the tool looks in the other loaded packages and prints where a binding
;;;; exists, i.e. the import the file needs.
;;;;
;;;;   sbcl --non-interactive --disable-debugger --load dev/tools/surface-import-audit.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "bootstrap.lisp"
                       (merge-pathnames "dev/" (uiop:getcwd))))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *target-package* :eikonal.editor.surface)

(defun read-file-symbols (path)
  "Every symbol mentioned in PATH, read in the target package."
  (let ((symbols '()))
    (with-open-file (in path :external-format :utf-8)
      (let ((*package* (find-package *target-package*))
            (*read-eval* nil))
        (loop for form = (read in nil :eof)
              until (eq form :eof)
              do (labels ((walk (x)
                            (cond ((symbolp x)
                                   (unless (or (eq x t) (eq x nil)
                                               (eq (symbol-package x) (find-package :keyword))
                                               (eq (symbol-package x) (find-package :common-lisp)))
                                     (pushnew x symbols)))
                                  ((consp x) (walk (car x)) (walk (cdr x))))))
                   (walk form)))))
    symbols))

(defun target-binding-p (symbol)
  (or (fboundp symbol) (boundp symbol)))

(defun audit (path)
  (let* ((surface (find-package *target-package*))
         (symbols (read-file-symbols path))
         (missing '()))
    (dolist (symbol symbols)
      (when (and (eq (symbol-package symbol) surface)
                 (not (target-binding-p symbol))
                 (not (member symbol '(cl:setf))))
        (push symbol missing)))
    (setf missing (sort missing #'string< :key #'symbol-name))
    (let ((groups (make-hash-table :test #'equal)))
      (dolist (symbol missing)
        (let* ((homes (loop for package in (list-all-packages)
                            for found = (find-symbol (symbol-name symbol) package)
                            when (and found
                                      (eq (symbol-package found) package)
                                      (or (fboundp found) (boundp found)))
                              collect (cons package found)))
               ;; Prefer the first real package that is not a keyword-ish hack;
               ;; a local variable shows up with no FUNCTION/VAR home at all.
               (home (find-if (lambda (entry)
                                (member (package-name (car entry))
                                        '("EIKONAL.EDITOR.BASE"
                                          "EIKONAL.TYPESETTING"
                                          "EIKONAL.TYPESETTING.CLIM"
                                          "EIKONAL.CLIM"
                                          "EIKONAL.ESCLADOS.PANE")
                                        :test #'string=))
                              homes)))
          (when home
            (push symbol (gethash (package-name (car home)) groups)))))
      (format t "~&FILE ~a~%CANDIDATES ~d~%" path
              (loop for v being the hash-values of groups sum (length v)))
      (maphash (lambda (package symbols)
                 (format t "~&(~a~%~{  #:~a~%~})~%"
                         package (sort (mapcar #'symbol-name symbols) #'string<)))
               groups))))

(let* ((args (uiop:command-line-arguments))
       (relative (or (second args) "document-surface-layout.lisp"))
       (package (or (third args) "eikonal.editor.surface")))
  (setf *target-package* (intern (string-upcase package) :keyword))
  (audit (merge-pathnames (merge-pathnames relative "code/gui/clim-esa/")
                          (uiop:getcwd))))
