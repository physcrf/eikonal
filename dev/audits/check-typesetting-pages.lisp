;;; 审计：typeset 分页与块盒。
;;;
;;; 验页边界、跨页/超高行、空文档、块不拆，以及 block-box 的 kind。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun doc-lines (count)
  (eikonal.document:make-text-document
   (with-output-to-string (out)
     (loop for i below count do (format out "line ~d~%" i)))))

(let* ((layout (eikonal.typesetting:typeset-document
                (doc-lines 10) (eikonal.typesetting:make-fixed-metrics)
                :width 800))
       (pages (eikonal.typesetting:paginate layout 30)))
  (check "10 行 / 页高 30 切成 5 页" (= 5 (length pages))
         (format nil "~a" (length pages)))
  (check "每页 2 行（固定度量 14px 行高）"
         (every (lambda (page)
                  (= 2 (- (eikonal.typesetting:page-end-line page)
                          (eikonal.typesetting:page-start-line page))))
                pages))
  (check "第一页从第 0 行到第 2 行"
         (and (= 0 (eikonal.typesetting:page-start-line (first pages)))
              (= 2 (eikonal.typesetting:page-end-line (first pages)))))
  (check "page-at-line 能按行找到页"
         (eq (eikonal.typesetting:layout-page-at-line pages 5)
             (third pages)))
  (check "page-at-y 能按 y 找到页"
         (eq (eikonal.typesetting:layout-page-at-y pages 60)
             (third pages))))

(let* ((layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-text-document "")
                (eikonal.typesetting:make-fixed-metrics) :width 800))
       (pages (eikonal.typesetting:paginate layout 30)))
  (check "空文档仍有一页空页" (= 1 (length pages)))
  (check "空页行范围是 0..0"
         (and (= 0 (eikonal.typesetting:page-start-line (first pages)))
              (= 0 (eikonal.typesetting:page-end-line (first pages))))))

(let* ((block (eikonal.document:make-block
               :quote
               (list (eikonal.document:make-text-run "quoted"))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list block))
                (eikonal.typesetting:make-fixed-metrics) :width 800))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (first (eikonal.typesetting:line-box-boxes line)))
       (pages (eikonal.typesetting:paginate layout 10)))
  (check "块盒是 block-box 且 kind 为 :quote"
         (and (typep box 'eikonal.typesetting:block-box)
              (eq (eikonal.typesetting:block-box-kind box) :quote)))
  (check "超高块独占一页，不被切开" (= 1 (length pages))))

(unless (report-audit :label "typeset 分页检查") (uiop:quit 1))
(format t "@@@ TYPESETTING-PAGES-OK~%")
(finish-output)
