(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun typeset-block (kind &rest children)
  (let* ((block (eikonal.document:make-block kind children))
         (document (eikonal.document:make-simple-document :nodes (list block)))
         (layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics) :width 100))
         (line (aref (eikonal.typesetting:layout-lines layout) 0)))
    (first (eikonal.typesetting:line-box-boxes line))))

(let* ((box (typeset-block :card
                           (eikonal.document:make-text-run "hello")
                           (eikonal.document:make-line-break)
                           (eikonal.document:make-text-run "world"))))
  (check "`:card` 块产出 card-box"
         (typep box 'eikonal.typesetting:card-box))
  (check "card-box 保留行几何表"
         (let ((rows (eikonal.typesetting:card-box-row-geometry box)))
           (and (= 2 (length rows))
                (every (lambda (row) (and (consp row) (plusp (cdr row)))) rows))))
  (check "card-box 仍带子盒"
         (= 2 (length (eikonal.typesetting:vbox-children box))))
  (check "card-box 的 block-kind 仍是 :card"
         (eq :card (eikonal.typesetting:block-box-kind box))))

(let* ((children (list (eikonal.document:make-text-run "hello")
                        (eikonal.document:make-line-break)
                        (eikonal.document:make-text-run "world")))
       (plain (apply #'typeset-block :card children))
       (block (eikonal.document:make-block :card children
                                           :attributes '(:padding 5)))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 100))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (padded (first (eikonal.typesetting:line-box-boxes line))))
  (check "card-box 记录 padding"
         (= 5 (eikonal.typesetting:block-box-padding padded)))
  (check "card-box 宽高各加两倍 padding"
         (and (= (+ 10 (eikonal.typesetting:box-width plain))
                 (eikonal.typesetting:box-width padded))
              (= (+ 10 (eikonal.typesetting:box-height plain))
                 (eikonal.typesetting:box-height padded))))
  (check "card-box 首行右移/下移 padding"
         (let ((first-line (first (eikonal.typesetting:vbox-children padded))))
           (and (= 5 (eikonal.typesetting:box-x first-line))
                (= 5 (eikonal.typesetting:line-box-y first-line))))))

(let ((box (typeset-block :code
                          (eikonal.document:make-text-run "print(1)")
                          (eikonal.document:make-text-run "  "))))
  ;; :code 块也复用 card-box（语言/边框绘制仍走 block-box 的 frame）。
  (check "`:code` 块复用 card-box"
         (typep box 'eikonal.typesetting:card-box))
  (check "code card 也有行几何"
         (plusp (length (eikonal.typesetting:card-box-row-geometry box)))))

(let ((box (typeset-block :paragraph
                          (eikonal.document:make-text-run "plain"))))
  (check "普通段落仍产出 block-box，不是 card-box"
         (and (typep box 'eikonal.typesetting:block-box)
              (not (typep box 'eikonal.typesetting:card-box)))))

(report-audit :label "卡片盒")
