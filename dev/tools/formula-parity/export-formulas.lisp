;;; Export the formula set as standalone SVG files for the LaTeX parity check.
;;;
;;;   sbcl --non-interactive --load dev/tools/formula-parity/export-formulas.lisp
;;;
;;; Each formula is a display object in its own document, typeset at 26pt; the
;;; SVG is the same GUI/export path (DRAW-TEX-BOX), not a second renderer.
(cl:in-package #:cl-user)

(defparameter *here* (uiop:pathname-directory-pathname *load-truename*))
(defparameter *eikonal* (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          (uiop:pathname-parent-directory-pathname *here*))))
(defparameter *workspace* (uiop:pathname-parent-directory-pathname *eikonal*))
(defparameter *out* (merge-pathnames "output/eikonal/" *here*))
(defparameter *size* 26)

(load (merge-pathnames "dev/bootstrap.lisp" *eikonal*))
(asdf:load-asd (merge-pathnames "eikonal.eikon/eikonal.eikon.asd" *workspace*))
(asdf:load-asd (merge-pathnames "eikonal.eikon/eikonal.eikon.generic.asd" *workspace*))
(asdf:load-asd (merge-pathnames "eikonal/code/export/eikonal.export.asd" *workspace*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.export"))
(ensure-directories-exist *out*)

(defun export-formula (name formula)
  (let* ((style (eikonal.clim:make-text-style :sans-serif :roman *size*))
         (document (eikonal.eikon:make-eikon-document
                    :nodes (list (eikonal.document:make-block
                                  :paragraph
                                  (list (eikonal.document:make-inline-object
                                         (eikonal.math:make-math-formula
                                          formula :style :display :version 1)))))))
         (device (eikonal.clim.raster-image:make-raster-device :width 32 :height 32))
         (stream (eikonal.clim:medium-sheet (eikonal.clim:device-medium device)))
         (pages (eikonal.export::document-pages
                 document
                 :stream stream
                 :style-context (eikonal.export::export-style-context
                                 stream :base-font-size *size*)))
         (path (merge-pathnames (format nil "~a.svg" name) *out*)))
    (unwind-protect
         (progn
           (eikonal.export:render-page-svg (first pages) path
                                           :base-text-style style
                                           :text-as-paths t)
           (format t "~&~a -> ~a~%" name path))
      (ignore-errors (eikonal.clim:device-end device)))))

(defparameter *formulas*
  (list
   (list "x" (eikonal.math:var "x"))
   (list "x2" (eikonal.math:sup (eikonal.math:var "x") 2))
   (list "x_2" (eikonal.math:sub (eikonal.math:var "x") 2))
   (list "frac" (eikonal.math:frac 1 2))
   (list "sqrt" (eikonal.math:radical (eikonal.math:var "x")))
   (list "fracsqrt" (eikonal.math:frac (eikonal.math:radical (eikonal.math:var "x")) 2))
   (list "nested" (eikonal.math:sup (eikonal.math:var "x")
                                    (eikonal.math:sup (eikonal.math:var "y") 2)))
   (list "int" (eikonal.math:big :int 0 1))
   (list "sum" (eikonal.math:big :sum (eikonal.math:var "k") (eikonal.math:var "n")))
   (list "parenfrac" (eikonal.math:fence
                      :paren (eikonal.math:frac (eikonal.math:var "a")
                                                (eikonal.math:var "b"))))
   (list "hat" (eikonal.math:accent :hat (eikonal.math:var "x")))
   (list "prime" (eikonal.math:rprime (eikonal.math:var "f") "'"))
   (list "greek" (eikonal.math:seq (eikonal.math:var "α") #\+
                                   (eikonal.math:var "β") #\=
                                   (eikonal.math:var "γ")))
   (list "rel" (eikonal.math:seq (eikonal.math:var "a")
                                 (eikonal.math:var "leq")
                                 (eikonal.math:var "b")))
   (list "sin" (eikonal.math:application 'sin (eikonal.math:var "x")))
   (list "matrix" (eikonal.math:fence
                   :paren (eikonal.math:matrix
                           (eikonal.math:row 1 2)
                           (eikonal.math:row 3 4))))
   (list "intfrac" (eikonal.math:seq
                    (eikonal.math:big :int 0 1)
                    (eikonal.math:frac (eikonal.math:var "x") 2)
                    (eikonal.math:text "d")
                    (eikonal.math:var "x")))))

(handler-bind ((warning #'muffle-warning))
  (dolist (entry *formulas*)
    (handler-case (export-formula (first entry) (second entry))
      (error (condition)
        (format t "~&~a FAILED: ~a~%" (first entry) condition)))))
