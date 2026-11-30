;;; 场景：注解跨插入/删除后按 run 规则平移，撤销回到原位置。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "scenario.lisp" *load-truename*))

(defun ann-key (annotation)
  (flet ((key (position)
           (list (eikonal.document:document-position-index position)
                 (eikonal.document:document-position-offset position))))
    (list (key (eikonal.document:annotation-start annotation))
          (key (eikonal.document:annotation-end annotation)))))

(eikonal.repro:with-editor-scenario (:name "annotation-remap-undo")
  (eikonal.repro:insert "abc")
  (let ((document (eikonal.repro:scenario-document)))
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:document-add-annotation
       document
       (eikonal.document:make-annotation
        (eikonal.document:make-document-position 0 0)
        (eikonal.document:make-document-position 0 2)
        '(:probe t))))
    (eikonal.repro:goto 0 0)
    (eikonal.repro:insert "X")
    (eikonal.repro:check 'annotation-shifted
                         (equal '((0 1) (0 3))
                                (ann-key (first (eikonal.document:document-annotations
                                                 document))))
                         (format nil "~s" (mapcar #'ann-key
                                                  (eikonal.document:document-annotations document))))
    (eikonal.repro:undo)
    (eikonal.repro:check 'annotation-restored
                         (equal '((0 0) (0 2))
                                (ann-key (first (eikonal.document:document-annotations
                                                 document))))
                         (format nil "~s" (mapcar #'ann-key
                                                  (eikonal.document:document-annotations document))))))
