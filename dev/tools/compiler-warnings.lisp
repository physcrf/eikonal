;;;; compiler-warnings.lisp --- manual compiler-warning ratchet.
;;;;
;;;; Why: RUN.LISP wraps QL:QUICKLOAD in HANDLER-BIND ((WARNING #'MUFFLE-WARNING)),
;;;; so the normal build says BUILD-OK without telling anyone that the compiler
;;;; saw an undefined function, a type conflict, or a duplicate definition.
;;;; This script forces a recompile of eikonal's own systems, records the
;;;; compile-time warnings from code/ (load-time redefinition noise from .fasl
;;;; files is ignored), and compares them to dev/compiler-warnings.sexp.
;;;;
;;;;   make warnings             ; compare against the baseline
;;;;   make warnings-update      ; rewrite the baseline (only after a reduction)
;;;;
;;;; Not part of make check: it recompiles the GUI and takes a few minutes.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root* *checkout*)
(defparameter *baseline*
  (merge-pathnames "dev/compiler-warnings.sexp" *root*))
(defparameter *update-p*
  (let ((value (uiop:getenv "EIKONAL_WARNINGS_UPDATE")))
    (and value (plusp (length value)) (not (string= value "0")))))
(defparameter *verbose-p*
  (let ((value (uiop:getenv "EIKONAL_WARNINGS_VERBOSE")))
    (and value (plusp (length value)) (not (string= value "0")))))

(defvar *total* 0)
(defvar *by-type* (make-hash-table :test #'equal))

(defun own-compile-source-p (namestring)
  "True for a compile-time warning from eikonal's own code/ tree.

Load-time warnings carry a .fasl path; the script and dev/checks / dev/probes are excluded
so the ratchet only tracks the product."
  (and namestring
       (search "/eikonal/code/" namestring)
       (not (search "/eikonal.clim/" namestring))
       (not (search "/eikonal.harness/" namestring))
       (string= "lisp" (pathname-type (pathname namestring)))))

(defun note-warning (condition)
  (let* ((path (or *compile-file-truename*
                   *compile-file-pathname*))
         (namestring (and path (namestring path)))
         (type (symbol-name (type-of condition))))
    (when (own-compile-source-p namestring)
      (incf *total*)
      (incf (gethash type *by-type* 0))
      (when *verbose-p*
        (format *error-output* "~&[~a] ~a~%  ~a~%"
                type namestring condition)))
    (muffle-warning condition)))

(format t "~&=== forcing eikonal systems (this takes a few minutes) ===~%")
(handler-bind ((warning #'note-warning))
  (dolist (system '("eikonal.document"
                    "eikonal.base"
                    "eikonal.typesetting"
                    "eikonal.typesetting.clim"
                    "eikonal.chat"
                    "eikonal.editor.base"
                    "eikonal.editor"))
    (format t "~&--- ~a ---~%" system)
    (asdf:load-system system :force t)))

(defun non-style-count ()
  (loop for type being the hash-keys of *by-type*
          using (hash-value count)
        unless (string= type "SIMPLE-STYLE-WARNING")
          sum count))

(defun read-baseline ()
  (when (probe-file *baseline*)
    (with-open-file (stream *baseline* :direction :input :external-format :utf-8)
      (let ((*read-eval* nil))
        (read stream)))))

(defun write-baseline ()
  (let* ((rows (loop for type being the hash-keys of *by-type*
                       using (hash-value count)
                     collect (cons type count)))
         (rows (sort rows #'string< :key #'car)))
    (with-open-file (stream *baseline*
                            :direction :output
                            :if-exists :supersede
                            :external-format :utf-8)
      (format stream ";;; 由 dev/tools/compiler-warnings.lisp 生成；手动跑 make warnings-update 重写。~%")
      (format stream "(:format 1 :recorded ~s :total ~d :non-style ~d~%"
              (format nil "~4,'0d-~2,'0d-~2,'0d"
                      (nth-value 5 (get-decoded-time))
                      (nth-value 4 (get-decoded-time))
                      (nth-value 3 (get-decoded-time)))
              *total* (non-style-count))
      (format stream " :by-type (")
      (loop for (type . count) in rows
            for first = t then nil
            do (format stream "~:[ ~;~]~s ~d" first type count))
      (format stream "))~%"))))

(let ((baseline (read-baseline)))
  (format t "~&=== source compile warnings: ~d (non-style ~d) ===~%"
          *total* (non-style-count))
  (loop for type being the hash-keys of *by-type*
          using (hash-value count)
        do (format t "~6d  ~a~%" count type))
  (cond
    ((null baseline)
     (format t "~&没有基线：运行 make warnings-update 生成。~%")
     (write-baseline)
     (format t "~&=== baseline written: ~a ===~%" *baseline*))
    (*update-p*
     (write-baseline)
     (format t "~&=== baseline updated: ~a ===~%" *baseline*))
    (t
     (let ((old-total (getf baseline :total 0))
           (old-non-style (getf baseline :non-style 0)))
       (format t "~&基线：total ~d，non-style ~d~%" old-total old-non-style)
       (cond
         ((or (> *total* old-total)
              (> (non-style-count) old-non-style))
          (format t "~&=== WARNINGS-REGRESSED: total ~d (baseline ~d)，non-style ~d (baseline ~d) ===~%"
                  *total* old-total (non-style-count) old-non-style)
          (uiop:quit 1))
         ((or (< *total* old-total)
              (< (non-style-count) old-non-style))
          (format t "~&改进：total ~d（基线 ~d）。确认后跑 make warnings-update 下调基线。~%"
                  *total* old-total)
          (uiop:quit 0))
         (t
          (format t "~&=== WARNINGS-OK ===~%")
          (uiop:quit 0)))))))
