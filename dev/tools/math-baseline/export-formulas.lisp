;;; Export main_v1.tex formula fixtures through eikonal's SVG renderer.
;;;
;;;   MF2_IDS=eq-0062,inl-0045 sbcl --non-interactive \
;;;     --load dev/tools/math-baseline/export-formulas.lisp
;;;
;;; With MF2_IDS unset, every formula in output/formulas.sexp is attempted.
;;; The generated SVGs are the same DRAW-TEX-BOX path used by the panel and
;;; kept separate from the reference PDFs under output/baseline/.
(cl:in-package #:cl-user)

(defparameter *here* (uiop:pathname-directory-pathname *load-truename*))
(defparameter *eikonal* (uiop:pathname-parent-directory-pathname
                         (uiop:pathname-parent-directory-pathname
                          (uiop:pathname-parent-directory-pathname *here*))))
(defparameter *workspace* (uiop:pathname-parent-directory-pathname *eikonal*))
(defparameter *out* (merge-pathnames "output/" *here*))
(defparameter *size* 26)
;; A single display formula can be wider than A4's text block.  The page is
;; only a canvas for the formula; compare.py crops the ink, so the surrounding
;; white space is irrelevant.  The top margin is deliberately much larger than
;; the side/bottom margins: a display formula's line box can put its top above
;; the nominal content top.  1000x842 with this padding holds the widest/tallest
;; current main_v1 formula (852x364pt) without touching a page edge.
(defparameter *page-size* '(1000 842))
(defparameter *margins* '(200 20 20 20))

(load (merge-pathnames "dev/bootstrap.lisp" *eikonal*))
(asdf:load-asd (merge-pathnames "eikonal/code/export/eikonal.export.asd" *workspace*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.export")
  (ql:quickload "eikonal.math" :silent t))
(ensure-directories-exist *out*)

(defun read-forms (path)
  (when (probe-file path)
    (with-open-file (in path)
      (read in))))

(defun split-ids (string)
  (when (and string (plusp (length string)))
    (mapcar (lambda (id) (string-trim '(#\Space #\Tab) id))
            (uiop:split-string string :separator ","))))

(defun selected-entries (entries)
  "Use MF2_IDS to pick a subset, or return every entry when it is unset.

REFERENCES are always appended by SELECTED-ENTRIES."
  (let* ((requested (split-ids (uiop:getenv "MF2_IDS")))
         (selected (if requested
                       (remove-if-not (lambda (entry)
                                        (member (first entry) requested
                                                :test #'string=))
                                      entries)
                       entries))
         (references (read-forms (merge-pathnames "references.sexp" *out*)))
         (seen (make-hash-table :test #'equal))
         (result '()))
    (dolist (entry (append selected references) (nreverse result))
      (unless (gethash (first entry) seen)
        (setf (gethash (first entry) seen) t)
        (push entry result)))))

(defun export-formula (name formula style)
  ;; The reference comparison is Computer Modern by design; the product UI
  ;; (and ordinary SVG export) uses the host text face for \text.
  (let ((eikonal.math::*text-host-font-p* nil))
    (let* ((style-object (eikonal.clim:make-text-style :sans-serif :roman *size*))
           (document (eikonal.eikon:make-eikon-document
                      :nodes (list (eikonal.document:make-block
                                    :paragraph
                                    (list (eikonal.document:make-inline-object
                                           (eikonal.math:make-math-formula
                                            (eikonal.math:latex-string->node formula)
                                            :style style)))))))
           (device (eikonal.clim.raster-image:make-raster-device :width 32 :height 32))
           (stream (eikonal.clim:medium-sheet (eikonal.clim:device-medium device)))
           (pages (eikonal.export::document-pages
                   document
                   :page-size *page-size*
                   :margins *margins*
                   :stream stream
                   :style-context (eikonal.export::export-style-context
                                   stream :base-font-size *size*)))
           (path (merge-pathnames (format nil "eikonal/~a.svg" name) *out*)))
      (unwind-protect
           (progn
             (eikonal.export:render-page-svg (first pages) path
                                             :base-text-style style-object
                                             :text-as-paths t)
             (format t "~&OK ~a -> ~a~%" name path))
        (ignore-errors (eikonal.clim:device-end device))))))

(when (uiop:getenv "MF2_DRAW_TRACE")
  (setf eikonal.math::*draw-trace* t))

(let* ((entries (read-forms (merge-pathnames "formulas.sexp" *out*)))
       (selected (selected-entries entries))
       (ok 0)
       (failed 0))
  (handler-bind ((warning #'muffle-warning))
    (dolist (entry selected)
      (destructuring-bind (name style formula) entry
        (handler-case
            (progn
              (export-formula name formula style)
              (incf ok))
          (error (condition)
            (incf failed)
            (format t "~&FAILED ~a: ~a~%" name condition))))))
  (format t "~&@@@ MATH-BASELINE-EXPORT ok=~d failed=~d~%" ok failed)
  (uiop:quit (if (zerop failed) 0 1)))
