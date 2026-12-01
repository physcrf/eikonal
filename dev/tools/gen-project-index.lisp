;;; gen-project-index.lisp --- write or check documentation/project-index.sexp.
;;;
;;; The generator loads EIKONAL.PROJECT (the same code the live queries use) and
;;; asks it for a fresh snapshot; it never parses .asd files with a regex.  The
;;; committed snapshot is for readers without a Lisp image; the process cache
;;; under _eikonal-fasl/ is separate and gitignored.
;;;
;;;   make index                   -> --write
;;;   make docs / make release-check -> --check
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(cl:in-package #:cl-user)

(asdf:load-system "eikonal.project")

(let* ((arguments (uiop:command-line-arguments))
       (write-p (member "--write" arguments :test #'string=))
       (check-p (or (member "--check" arguments :test #'string=)
                    (not write-p)))
       (path "documentation/project-index.sexp"))
  (cond
    (write-p
     (multiple-value-bind (target data)
         (eikonal.project:project-snapshot-write path)
       (format t "@@@ 项目索引：~d 个系统、~d 个文件 -> ~a~%"
               (length (getf data :systems))
               (length (getf data :files))
               (namestring target))))
    (check-p
     (multiple-value-bind (ok changes data)
         (eikonal.project:project-snapshot-check path)
       (if ok
           (format t "@@@ 项目索引：~d 个系统、~d 个文件，与 ~a 一致~%"
                   (length (getf data :systems))
                   (length (getf data :files))
                   path)
           (progn
             (format t "@@@ 项目索引漂移（先跑 make index）：~%~{  ~a~%~}"
                     changes)
             (uiop:quit 1)))))))
