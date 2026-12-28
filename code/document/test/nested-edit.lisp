;;; CM3 T4：任意深度、同容器的 DOCUMENT-REPLACE / INSERT / DELETE。
;;;
;;; 形状包含块内文字、行内对象、换行与嵌套块；每个用例比较 DOCUMENT-SHAPE
;;; （存储无关投影），并且检查撤销回到原形状、注解仍然合法、跨容器显式报错。
(in-package #:eikonal.document.tests)

(in-suite :document)

(defun nested-edit-document ()
  (make-simple-document
   :nodes (list (make-block
                 :quote
                 (list (make-text-run "abc")
                       (make-inline-object :test-object)
                       (make-text-run "def")
                       (make-line-break)
                       (make-block :list-item (list (make-text-run "ghi"))))))))

(defun nested-path (slot &optional (offset 0))
  (make-document-position-path (vector 0 slot) offset))

(defun nested-range (start-slot start-offset end-slot end-offset)
  (make-document-range
   (nested-path start-slot start-offset)
   (nested-path end-slot end-offset)))

(test nested-replace-inside-run
  "Replacing text inside a block's run keeps the block and merges the new text."
  (let* ((document (nested-edit-document))
         (before (document-shape document)))
    (document-replace document (nested-range 0 1 0 2)
                      (list (make-text-run "XY")))
    (is (equal '((:block :quote ((:text "aXYc")
                                 (:inline-object nil)
                                 (:text "def")
                                 :line-break
                                 (:block :list-item ((:text "ghi"))))))
               (document-shape document)))
    (is (document-undo document))
    (is (equal before (document-shape document)))))

(test nested-delete-inline-object
  "Deleting a range between two runs drops just those children."
  (let* ((document (nested-edit-document))
         (before (document-shape document)))
    (document-delete document (nested-range 1 0 2 0))
    (is (equal '((:block :quote ((:text "abcdef")
                                 :line-break
                                 (:block :list-item ((:text "ghi"))))))
               (document-shape document)))
    (is (document-undo document))
    (is (equal before (document-shape document)))))

(test nested-replace-spanning-runs-and-object
  "A range over a run end, an object and another run keeps both prefixes/suffixes."
  (let* ((document (nested-edit-document)))
    (document-replace document (nested-range 0 1 2 1)
                      (list (make-text-run "Z")))
    (is (equal '((:block :quote ((:text "aZef")
                                 :line-break
                                 (:block :list-item ((:text "ghi"))))))
               (document-shape document)))))

(test nested-insert-at-block-tail
  "Inserting at the tail gap appends inside the block, not after the document."
  (let* ((document (nested-edit-document)))
    (document-insert document (nested-path 5)
                     (list (make-text-run "tail")))
    (let ((shape (document-shape document)))
      (is (eq :block (first (first shape))))
      (is (search "tail" (prin1-to-string shape))))))

(test nested-replace-keeps-annotations-valid
  "Annotation endpoints are remapped by the local delete-then-insert rule."
  (let* ((document (nested-edit-document))
         (annotation (make-annotation (nested-path 0 0) (nested-path 2 3)
                                      (list :test t))))
    (document-add-annotation document annotation)
    (document-replace document (nested-range 0 1 1 0)
                      (list (make-text-run "Q")))
    (let ((stored (first (document-annotations document))))
      (is (not (null stored)))
      (is (eikonal.document:document-position-valid-p
           document (annotation-start stored)))
      (is (eikonal.document:document-position-valid-p
           document (annotation-end stored)))
      (is (eikonal.document:position< (annotation-start stored)
                         (annotation-end stored))))))

(test nested-replace-shifts-position-at-end-boundary
  "A position at the first preserved child after a replacement moves past it."
  (let* ((document (nested-edit-document))
         (annotation (make-annotation (nested-path 0 0)
                                      (nested-path 1 0)
                                      '(:test t))))
    (document-add-annotation document annotation)
    (document-replace document (nested-range 0 1 1 0)
                      (list (make-text-run "Q")
                            (make-text-run "R")))
    (let ((stored (first (document-annotations document))))
      (is (equalp (document-position-path
                   (annotation-end stored))
                  #(0 3)))
      (is (zerop (document-position-offset
                  (annotation-end stored)))))))

(test nested-replace-cross-container-is-an-error
  "Different containers are structural commands, not text edits."
  (let ((document (nested-edit-document)))
    (signals document-boundary-error
      (document-replace document
                        (make-document-range (nested-path 0 0)
                                             (make-document-position 1 0))
                        (list (make-text-run "x"))))
    (signals document-boundary-error
      (document-delete document
                       (make-document-range
                        (nested-path 0 0)
                        (make-document-position-path #(0 4 0) 0))))))

(test nested-edit-reversed-range-is-an-error
  (let ((document (nested-edit-document)))
    (signals document-boundary-error
      (document-delete document (nested-range 2 0 1 0)))))

(test text-document-rejects-nested-paths
  "A flat text document has no blocks, so a nested path is a boundary error."
  (let ((document (make-text-document "abc")))
    (signals document-boundary-error
      (document-insert document (make-document-position-path #(0 0) 0)
                       (list (make-text-run "x"))))))

(test structure-epoch-tracks-only-block-and-inline-object-splices
  "Text-run edits keep the numbering epoch; block/inline-object splices and undo advance it."
  (let* ((block (make-block :quote (list (make-text-run "q"))))
         (text (make-text-run "abc"))
         (document (make-simple-document :nodes (list block text)))
         (epoch (document-structure-epoch document)))
    ;; A top-level text run is sliced/replaced, not a block or inline object.
    (document-replace
     document
     (make-document-range (make-document-position 1 1)
                          (make-document-position 1 2))
     (list (make-text-run "X")))
    (is (= epoch (document-structure-epoch document)))
    ;; Replacing a block and inserting an inline object both change structure.
    (document-replace
     document
     (make-document-range (make-document-position 0 0)
                          (make-document-position 1 0))
     (list (make-block :quote (list (make-text-run "r")))))
    (let ((after-block (document-structure-epoch document)))
      (is (> after-block epoch))
      (document-insert document (make-document-position 1 0)
                       (list (make-inline-object :probe)))
      (let ((after-object (document-structure-epoch document)))
        (is (> after-object after-block))
        ;; Undo restores the object by deleting the node: another structure splice.
        (is (document-undo document))
        (is (> (document-structure-epoch document) after-object))))
    ;; Deleting a block is structural too.
    (let ((before-delete (document-structure-epoch document)))
      (document-delete document
                       (make-document-range (make-document-position 0 0)
                                            (make-document-position 1 0)))
      (is (> (document-structure-epoch document) before-delete)))))
