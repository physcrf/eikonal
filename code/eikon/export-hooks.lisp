;;; Registering provider-owned block exporters (DE1.4/EX1).
;;;
;;; A provider owns its block kind and its export syntax.  Core keeps only a
;;; registry keyed by (backend . block-kind) and lets the export backend call
;;; the registered function; it never names a provider or a custom kind.

(cl:in-package #:eikonal.eikon)

(defvar *eikon-block-exporters* (make-hash-table :test #'equal)
  "Map (backend . block-kind) to a provider-registered export function.")

(defun %eikon-block-export-key (backend kind)
  (flet ((tag (value)
           (if (keywordp value)
               value
               (intern (string-upcase (string value)) :keyword))))
    (cons (tag backend) (tag kind))))

(defun %eikon-block-export-callable (function)
  (cond
    ((functionp function) function)
    ((and (symbolp function) (fboundp function))
     (symbol-function function))
    (t (error "Block exporter is not callable: ~s" function))))

(defun register-eikon-block-exporter (backend kind function)
  "Register FUNCTION as the exporter for KIND in BACKEND.

The LaTeX backend currently calls the function as
\(FUNCTION OUT NODE BOOK-P); it should write its output to OUT and may use
EIKON-LATEX-BLOCKS for child nodes.  BACKEND and KIND may be keywords or
symbols; they are normalized to keywords."
  (let ((callable (%eikon-block-export-callable function)))
    (setf (gethash (%eikon-block-export-key backend kind)
                   *eikon-block-exporters*)
          callable)
    callable))

(defun unregister-eikon-block-exporter (backend kind)
  "Remove BACKEND/KIND's exporter; return true when one was registered."
  (let ((key (%eikon-block-export-key backend kind)))
    (prog1 (not (null (gethash key *eikon-block-exporters*)))
      (remhash key *eikon-block-exporters*))))

(defun find-eikon-block-exporter (backend kind)
  "The registered exporter function for BACKEND/KIND, or NIL."
  (gethash (%eikon-block-export-key backend kind)
           *eikon-block-exporters*))
