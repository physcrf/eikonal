;;; DD1.3 drawing data export: dependencies, data-aware asset identity,
;;; current-data rendering and missing-data export failure.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(load (merge-pathnames "test-support.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image"))

(defparameter *dir* (merge-pathnames "eikonal-drawing-export-test/"
                                      (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (name text)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (write-string text out))
    path))

(defparameter *source*
  (format nil "(drawing :width 60 :height 40
     (data :id :p :path \"export.csv\" :format :csv
           :options (:header t :types ((\"x\" :number))))
     (for-each (row (rows :p))
       (circle :cx (expr (cell row \"x\")) :cy 20 :r 3 :fill \"#123456\")))"))
(defparameter *csv*
  (write-file "export.csv" (format nil "x~%10~%")))

(defun make-export-object ()
  (let ((*default-pathname-defaults* *dir*))
    (eikonal.image:make-drawing *source*)))

(eikonal.image:clear-drawing-data-cache)
(eikonal.image:clear-drawing-data-watchers)
(let* ((object (make-export-object))
       (hash1 (eikonal.image:image-object-export-hash object))
       (hash1-again (eikonal.image:image-object-export-hash object))
       (dependencies (eikonal.image:image-object-dependencies object)))
  (check "DSL 数据文件进入 image-object-dependencies"
         (member (namestring *csv*)
                 (mapcar #'namestring dependencies)
                 :test #'equal)
         (format nil "deps=~s" dependencies))
  (check "同一数据重复计算导出哈希稳定"
         (equal hash1 hash1-again)
         (format nil "~a/~a" hash1 hash1-again))
  (write-file "export.csv" (format nil "x~%5~%"))
  (let ((hash2 (eikonal.image:image-object-export-hash object)))
    (check "数据内容变化改变导出哈希"
           (not (equal hash1 hash2))
           (format nil "~a -> ~a" hash1 hash2))
    (when (eikonal.image::svg-tool-available-p)
      (let* ((export-dir (merge-pathnames "assets-1/" *dir*))
             (asset1 (eikonal.image:image-object-latex-asset object export-dir))
             (path1 (merge-pathnames (getf asset1 :path) export-dir))
             (hash-before (eikonal.image::%file-content-hash path1)))
        (write-file "export.csv" (format nil "x~%40~%"))
        (let* ((asset2 (eikonal.image:image-object-latex-asset object export-dir))
               (path2 (merge-pathnames (getf asset2 :path) export-dir))
               (hash-after (eikonal.image::%file-content-hash path2)))
          (check "导出使用当前数据：数据变化后资产文件名变化"
                 (and (probe-file path1) (probe-file path2)
                      (not (equal (getf asset1 :path) (getf asset2 :path))))
                 (format nil "~s / ~s" (getf asset1 :path) (getf asset2 :path)))
          (check "导出资产内容随当前数据变化"
                 (not (equal hash-before hash-after))
                 (format nil "~s -> ~s" hash-before hash-after))))))
  (delete-file *csv*)
  (check "数据缺失时导出明确报 image-export-error"
         (handler-case
             (progn
               (eikonal.image:image-object-latex-asset
                object (merge-pathnames "assets-missing/" *dir*))
               nil)
           (eikonal.image:image-export-error () t)
           (error () nil))))

(format t "~&@@@ DRAWING-DATA-EXPORT：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
