;;; Annotation endpoint rules must be the same whether inserting text into a plain
;;; run (merged in place) or into an attributed run (split into nodes).
(in-package #:eikonal.document.tests)

(in-suite :document)

(defun %annotation-flat-span (document)
  "Flat character offsets of the first annotation; documents here are one top-level
text run (possibly split into several runs)."
  (flet ((flat (position)
           (let ((path (document-position-path position)))
             (assert (= 1 (length path)))
             (+ (loop for index below (aref path 0)
                      sum (let ((node (document-node-at document index)))
                            (if (eq (node-kind node) :text)
                                (length (node-text node))
                                0)))
                (document-position-offset position)))))
    (let ((annotation (first (document-annotations document))))
      (list (flat (annotation-start annotation))
            (flat (annotation-end annotation))))))

(defun %annotated-run (attributes)
  (let ((document (make-simple-document
                   :nodes (list (make-text-run
                                 "abcdef" :attributes attributes)))))
    (document-add-annotation
     document
     (make-annotation (make-document-position 0 1)
                      (make-document-position 0 4)
                      (list :probe t)))
    document))

(test annotation-insert-at-start-split-run
  "Attributed run (split path): text inserted at the span start stays outside."
  (let ((document (%annotated-run (list :bold t))))
    (document-insert document (make-document-position 0 1)
                     (list (make-text-run "X")))
    (is (equal '(2 5) (%annotation-flat-span document)))))

(test annotation-insert-at-end-split-run
  "Attributed run (split path): text inserted at the span end stays outside."
  (let ((document (%annotated-run (list :bold t))))
    (document-insert document (make-document-position 0 4)
                     (list (make-text-run "X")))
    (is (equal '(1 4) (%annotation-flat-span document)))))

(test annotation-insert-inside-split-run
  "Attributed run (split path): text inserted inside the span is covered."
  (let ((document (%annotated-run (list :bold t))))
    (document-insert document (make-document-position 0 2)
                     (list (make-text-run "X")))
    (is (equal '(1 5) (%annotation-flat-span document)))))
