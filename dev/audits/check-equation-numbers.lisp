;;; 审计：display 公式的页面编号（排版层 :EQUATION-NUMBERS）。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-equation-numbers.lisp
;;;
;;; 验的是「号是排版产物」这条：文档里没有编号数据，排版时按文档顺序得到 (1)、(2)……，
;;; 号贴在正文右边缘、不进公式行宽，关掉开关就一个号都不画。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter +number-width+ 500)

(defun make-two-formula-document ()
  "before / 公式一 / 公式二，各占一段；公式是 display 样式。"
  (let ((*package* (find-package :eikonal.math)))
    (eikonal.document:make-simple-document
     :nodes (list (eikonal.document:make-text-run "before ")
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-inline-object
                   (eikonal.math:make-math-formula
                    (eikonal.math:seq (eikonal.math:var "a") #\= 1)))
                  (eikonal.document:make-line-break)
                  (eikonal.document:make-inline-object
                   (eikonal.math:make-math-formula
                    (eikonal.math:seq (eikonal.math:var "b") #\= 2)))
                  (eikonal.document:make-line-break)))))

(defun number-layout (document &key equation-numbers)
  "按页面视图的参数排一次版：display 公式单独一段并居中。"
  (let (layout)
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 700 :height 400 :recording-p t)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (eikonal.editor.base::*document-surface-style-stream* stream))
        (setf layout
              (eikonal.typesetting:typeset-document
               document metrics
               :width +number-width+
               :style-context
               #'eikonal.editor.base::document-surface-style-context
               :equation-numbers equation-numbers
               :paragraph-style
               #'eikonal.editor.base::document-surface-default-paragraph-style))))
    layout))

(defun tag-boxes (layout)
  "版面上所有编号盒，按行顺序。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        append (remove-if-not
                (lambda (box)
                  (eq :equation-number (eikonal.typesetting:box-source box)))
                (eikonal.typesetting:line-box-boxes line))))

(defun tag-strings (layout)
  (mapcar #'eikonal.typesetting:text-box-string (tag-boxes layout)))

(defun tag-right-edges (layout)
  (mapcar (lambda (box)
            (+ (eikonal.typesetting:box-x box)
               (eikonal.typesetting:box-width box)))
          (tag-boxes layout)))

(defun formula-line-boxes (layout)
  "公式行（有编号盒的那一行）里除编号之外的盒。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        when (some (lambda (box)
                     (eq :equation-number (eikonal.typesetting:box-source box)))
                   (eikonal.typesetting:line-box-boxes line))
          collect (remove-if (lambda (box)
                               (eq :equation-number
                                   (eikonal.typesetting:box-source box)))
                             (eikonal.typesetting:line-box-boxes line))))

(let* ((document (make-two-formula-document))
       (numbering (number-layout document :equation-numbers t))
       (plain (number-layout (make-two-formula-document))))
  (check "打开编号后每条 display 公式一个号"
         (= 2 (length (tag-boxes numbering)))
         (format nil "tags=~s" (tag-strings numbering)))
  (check "编号按文档顺序是 (1)、(2)"
         (equal '("(1)" "(2)") (tag-strings numbering))
         (format nil "tags=~s" (tag-strings numbering)))
  (check "编号是排版产物，不在文档里"
         (loop for index below (eikonal.document:document-node-count document)
               never (let ((object (eikonal.document:node-object
                                    (eikonal.document:document-node-at
                                     document index))))
                       (and (typep object 'eikonal.math:formula)
                            (eikonal.math:formula-number object)))))
  (check "编号贴在正文右边缘（右边距减去间隙）"
         (every (lambda (edge)
                  (< (abs (- edge (- +number-width+ 8.0))) 0.5))
                (tag-right-edges numbering))
         (format nil "right-edges=~s" (tag-right-edges numbering)))
  (check "编号不进公式行宽：公式仍按整幅宽度居中"
         (every (lambda (boxes)
                  (let* ((left (reduce #'min boxes
                                       :key #'eikonal.typesetting:box-x))
                         (right (reduce #'max boxes
                                        :key (lambda (box)
                                               (+ (eikonal.typesetting:box-x box)
                                                  (eikonal.typesetting:box-width
                                                   box)))))
                         (natural (- right left))
                         (left-margin (- left (/ (- +number-width+ natural) 2))))
                    (< (abs left-margin) 1.0)))
                (formula-line-boxes numbering)))
  (check "关掉开关就不编号"
         (null (tag-boxes plain))
         (format nil "tags=~s" (tag-strings plain))))

(report-audit)
