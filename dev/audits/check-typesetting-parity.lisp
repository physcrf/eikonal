;;; 审计：新 typeset 内核与旧 layout-document 的文本对照。
;;;
;;; 量的是「同一份文本，行数/节点覆盖/显式换行一致」，不是像素宽度：
;;; 旧布局用 CLIM 字体度量，新内核用 fixed-metrics 桩；宽度差异由 T5a 的
;;; CLIM 度量适配器消掉，本审计明确不把两套字体宽度当等值断言。
;;;
;;;   sbcl --non-interactive --load check-typesetting-parity.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t))

(defun make-doc (&rest nodes)
  (eikonal.document:make-simple-document :nodes nodes))

(defun old-line-count (layout)
  (length
   (remove-duplicates
    (loop for box in (eikonal.editor.base:document-layout-boxes layout)
          collect (eikonal.editor.base:document-layout-box-y box))
    :test #'=)))

(defun old-text (layout)
  (with-output-to-string (out)
    (loop for box in (eikonal.editor.base:document-layout-boxes layout)
          when (eq (eikonal.editor.base:document-layout-box-kind box) :text)
            do (write-string
                (eikonal.editor.base:document-layout-box-text box) out))))

(defun new-text (layout)
  (with-output-to-string (out)
    (loop for line across (eikonal.typesetting:layout-lines layout)
          do (loop for box in (eikonal.typesetting:line-box-boxes line)
                   when (eikonal.typesetting:text-box-p box)
                     do (write-string (eikonal.typesetting:text-box-string box)
                                      out)))))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 600 :height 400)
  (let* ((document (make-doc
                    (eikonal.document:make-text-run "alpha")
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run "beta")))
         (old (eikonal.editor.base:layout-document
               document stream :x 0 :y 0 :width 1000))
         (new (eikonal.typesetting:typeset-document
               document (eikonal.typesetting:make-fixed-metrics)
               :width 1000)))
    (check "显式换行：旧布局 2 行"
           (= 2 (old-line-count old))
           (format nil "~a" (old-line-count old)))
    (check "显式换行：新布局 2 行"
           (= 2 (length (eikonal.typesetting:layout-lines new))))
    (check "两套布局的文本节点覆盖一致"
           (string= "alphabeta" (old-text old))
           (format nil "old=~s" (old-text old)))
    (check "新布局文本拼回同一内容"
           (string= "alphabeta" (new-text new))
           (format nil "new=~s" (new-text new)))
    (check "旧布局的 y 递增"
           (let ((ys (mapcar (lambda (box)
                               (eikonal.editor.base:document-layout-box-y box))
                             (eikonal.editor.base:document-layout-boxes old))))
             (or (< (length ys) 2) (apply #'< ys))))
    (check "新布局的 y 递增"
           (let ((lines (eikonal.typesetting:layout-lines new)))
             (or (< (length lines) 2)
                 (loop for i below (1- (length lines))
                       always (< (eikonal.typesetting:line-box-y (aref lines i))
                                 (eikonal.typesetting:line-box-y
                                  (aref lines (1+ i))))))))))

;; 窄宽度：两套都会折行；新布局折行后总文本仍是原文（行尾空白不计）。
(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 600 :height 400)
  (let* ((text "alpha beta gamma delta")
         (document (make-doc (eikonal.document:make-text-run text)))
         (old (eikonal.editor.base:layout-document
               document stream :x 0 :y 0 :width 70))
         (new (eikonal.typesetting:typeset-document
               document (eikonal.typesetting:make-fixed-metrics)
               :width 70)))
    (check "窄宽度旧布局折行" (> (old-line-count old) 1)
           (format nil "~a 行" (old-line-count old)))
    (check "窄宽度新布局折行"
           (> (length (eikonal.typesetting:layout-lines new)) 1))
    (check "新布局折行后文本不丢字"
           (string= "alphabetagammadelta"
                    (remove #\Space (new-text new)))
           (format nil "~s" (new-text new)))))

(unless (report-audit :label "typeset 文本对照") (uiop:quit 1))
(format t "@@@ TYPESETTING-PARITY-OK~%")
(finish-output)
