;;; DI1 regressions: the strict invariant checker shares the path-aware position
;;; validator and must accept node kinds introduced by extension packages.
(in-package #:eikonal.document.tests)

(in-suite :document)

(defclass extension-kind-node (node) ())

(defmethod node-kind ((node extension-kind-node))
  (declare (ignore node))
  :extension-test)

(test invariant-checker-accepts-nested-annotations
  "Block-internal annotation endpoints are gaps at any depth; the strict checker must agree."
  (let* ((document (nested-edit-document))
         (annotation (make-annotation (nested-path 0 0) (nested-path 2 3)
                                      (list :test t))))
    (document-add-annotation document annotation)
    (is (check-document-invariants document))))

(test invariant-checker-accepts-extension-node-kind
  "NODE-KIND is open to extension packages; the invariant checker must not whitelist it."
  (let ((document (make-simple-document
                   :nodes (list (make-instance 'extension-kind-node)))))
    (is (check-document-invariants document))))

(test invariant-fuzz-smoke
  "A fixed-seed edit/annotation fuzz run must keep the strict checker green."
  (let ((result (run-document-fuzz :operations 200 :seconds nil :seed 20261214)))
    (is (= 200 (getf result :operations)))))
