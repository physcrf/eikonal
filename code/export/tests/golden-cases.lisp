;;;; golden 用例：同一条 document 既是生成器的输入，也是回归审计的输入。
;;;;
;;;; 页面很小（240×160pt），golden 文件只有几 KB；容差比较见 tests/golden.lisp。
(in-package #:eikonal.export.tests)

(defparameter *golden-directory*
  (merge-pathnames "tests/golden/"
                   (asdf:system-source-directory "eikonal.export")))

(defparameter *golden-page-options*
  '(:page-size (240 160) :margins (10 10 10 10) :scale 1))

(defun golden-text-document ()
  (eikonal.document:make-simple-document
   :nodes
   (list
    (eikonal.document:make-block
     :heading
     (list (eikonal.document:make-text-run "Golden text"))
     :attributes '(:level 2))
    (eikonal.document:make-block
     :paragraph
     (list (eikonal.document:make-text-run "plain ")
           (eikonal.document:make-text-run "bold" :attributes '(:bold t))
           (eikonal.document:make-text-run " ")
           (eikonal.document:make-text-run "italic" :attributes '(:italic t))
           (eikonal.document:make-text-run " ")
           (eikonal.document:make-text-run "code" :attributes '(:code t)))))))

(defun golden-shape-document ()
  "代码卡（圆角矩形 + 抬头带）、引用条（矩形）、规则线（线）。"
  (eikonal.document:make-simple-document
   :nodes
   (list
    (eikonal.document:make-block
     :code
     (list (eikonal.document:make-text-run "(print 1)"))
     :attributes '(:language "lisp"))
    (eikonal.document:make-block
     :quote
     (list (eikonal.document:make-text-run "quoted")))
    (eikonal.document:make-block :rule (list)))))

(defun golden-image-pattern ()
  "16×8 的红/绿棋盘，作为图片行内对象。"
  (let* ((width 16)
         (height 8)
         (array (make-array (list height width)
                            :element-type '(unsigned-byte 32)
                            :initial-element #xFFFF0000)))
    (dotimes (y height)
      (dotimes (x width)
        (when (oddp (+ x y))
          (setf (aref array y x) #xFF00FF00))))
    (make-instance 'eikonal.clim.extensions:image-pattern :array array)))

(defun golden-image-document ()
  (eikonal.document:make-simple-document
   :nodes
   (list
    (eikonal.document:make-block
     :paragraph
     (list (eikonal.document:make-text-run "image: ")
           (eikonal.document:make-inline-object (golden-image-pattern)))))))

(defun golden-cases ()
  "((名字 . 生成 document 的函数) ...)。"
  '(("text" . golden-text-document)
    ("shapes" . golden-shape-document)
    ("image" . golden-image-document)))

(defun export-golden (function pathname)
  (apply #'exp:export-page (funcall function) pathname
         :format :png *golden-page-options*))
