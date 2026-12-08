;;;; 示例：把一份内存 document 导出成 PNG / SVG。
;;;;
;;;;   sbcl --non-interactive --load examples/export-sample.lisp
;;;;
;;;; 输出在 examples/output/。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.export"))

(defun sample-document ()
  (eikonal.document:make-simple-document
   :nodes
   (list
    (eikonal.document:make-block
     :heading
     (list (eikonal.document:make-text-run "eikonal.export 示例"))
     :attributes '(:level 1))
    (eikonal.document:make-block
     :paragraph
     (list (eikonal.document:make-text-run "这是一个 ")
           (eikonal.document:make-text-run "bold" :attributes '(:bold t))
           (eikonal.document:make-text-run " / ")
           (eikonal.document:make-text-run "italic" :attributes '(:italic t))
           (eikonal.document:make-text-run " / ")
           (eikonal.document:make-text-run "code" :attributes '(:code t))
           (eikonal.document:make-text-run " 的段落。"))))))

(let* ((root (uiop:pathname-directory-pathname *load-truename*))
       (output (merge-pathnames "output/" root))
       (document (sample-document)))
  (ensure-directories-exist output)
  (format t "~&PNG  → ~a~%"
          (eikonal.export:export-page
           document (merge-pathnames "sample.png" output)
           :format :png :scale 2))
  (format t "~&SVG  → ~a~%"
          (eikonal.export:export-page
           document (merge-pathnames "sample.svg" output)
           :format :svg))
  (format t "~&DONE~%"))
